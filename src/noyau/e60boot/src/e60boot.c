/*
 * e60boot.c - "second boot" (facon kexec / 2ndboot) en module externe
 *             pour le Samsung E60 (Linux 2.6.29.4, S5PC100, Cortex-A8).
 *
 * Copyright (C) 2026  contributeurs E60_kernel
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License version 2 as
 * published by the Free Software Foundation.
 *
 * Ecrit de zero (2ndboot-ng est sous GPL v3 : incompatible avec un
 * module lie au noyau GPL v2 seulement ; il n'en est rien repris).
 * Principe inspire de kexec ARM (machine_kexec.c / relocate_kernel.S,
 * noyaux >= 2.6.30, GPL v2) et de arm_machine_restart()/
 * setup_mm_for_reboot() de 2.6.29.
 *
 * v0.5 :
 *  - UART0 rendue sans FIFO avant le saut : avec la FIFO active, le putc()
 *    du decompresseur boucle sans fin sur S5PC100 (voir e60boot_hw.h) ;
 *  - preparation EPD refaite : delais plus longs et bornes au total, un code
 *    par point d'echec, INFORM7 toujours renseigne, bus jamais laisse en
 *    plein cycle ;
 *  - watchdog arme AVANT la preparation EPD et la mise au repos, puis
 *    recharge juste avant le trampoline ;
 *  - refus si la cmdline transmise depasse COMMAND_LINE_SIZE.
 *
 * v0.4 :
 *  - les ecritures dans cmdline/go renvoient le nombre d'octets RECU
 *    (v0.3 renvoyait la longueur sans le '\n' final : ecriture courte,
 *    le shell reecrivait "\n" -> cmdline effacee / chaine refusee) ;
 *  - filet de securite watchdog (WTCON 0xEA200000, PCLK lu dans les
 *    registres d'horloge) arme juste avant le trampoline ;
 *  - temoins : LED bleue GPJ1(0) (clignotements par etape) et mot
 *    "temoin" dans INFORM6/INFORM7 (0xE0108418/1C), lisibles apres un
 *    reset a chaud (devmem ou /proc/e60boot/breadcrumb) ;
 *  - preparation de l'EPD (Broadsheet remis en mode RUN : le pilote du
 *    second noyau suppose que le chargeur d'amorcage l'a laisse ainsi) ;
 *  - mise au repos : VIC, SDHCI (attente + reset), USB OTG ;
 *  - charge utile de test ("JE-CONFIRME-TEST-LED") ;
 *  - verification de la frequence CPU (666 MHz, comme U-Boot).
 *
 * Interface : /proc/e60boot/
 *   kernel     (w)  cat zImage > kernel          (ouverture = remise a zero)
 *   initrd     (w)  cat initrd.cpio.gz > initrd  (facultatif)
 *   cmdline    (rw) echo "console=..." > cmdline
 *   status     (r)  etat complet : NE SAUTE PAS
 *   breadcrumb (rw) temoins (lus au chargement et maintenant) ; "clear"
 *   go         (w)  "check"      : prepare le saut noyau puis libere
 *                   "check-test" : prepare le saut de test puis libere
 *                   TEST_MAGIC   : saut vers la charge utile de test
 *                   GO_MAGIC     : saut vers le nouveau noyau
 *
 * Ce module n'ecrit sur AUCUN peripherique bloc.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/mm.h>
#include <linux/gfp.h>
#include <linux/list.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>
#include <linux/vmalloc.h>
#include <linux/slab.h>
#include <linux/mutex.h>
#include <linux/crc32.h>
#include <linux/reboot.h>
#include <linux/kallsyms.h>
#include <linux/sched.h>
#include <linux/delay.h>
#include <linux/io.h>
#include <asm/uaccess.h>
#include <asm/cacheflush.h>
#include <asm/tlbflush.h>
#include <asm/pgtable.h>
#include <asm/pgtable-hwdef.h>
#include <asm/setup.h>
#include <asm/system.h>
#include <asm/mach-types.h>

#define E60_VERSION	"0.5"
#define GO_MAGIC	"JE-CONFIRME-BOOT-E60"
#define TEST_MAGIC	"JE-CONFIRME-TEST-LED"

#define ZIMAGE_MAGIC	0x016f2818
#define MAX_KERNEL	(8UL << 20)
#define MAX_INITRD	(16UL << 20)
#define MAX_CMDLINE	1024

#define ENT_COPY	1
#define ENT_NEXT	2
#define ENT_END		4
#define LIST_MAGIC	0x42303645	/* "E60B" */

/* en-tete de liste (voir e60boot_tramp.S) */
#define H_ENTRY		0
#define H_MACH		1
#define H_ATAG		2
#define H_MAGIC		3
#define H_FLAGS		4
#define H_LEDVA		5
#define H_LEDPA		6
#define H_LEDMASK	7
#define H_CRUMBVA	8
#define H_CRUMBPA	9
#define H_WDTVA		10
#define H_WDTPA		11
#define H_TICKS		12
#define H_RELOAD	13
#define H_CBASE		14
#define H_WORDS		16
#define F_L2OFF		1
#define F_WDTRELOAD	2

/* bloc de parametres de la charge utile (mots) */
#define P_CBASE		0
#define P_LED		1
#define P_LEDMASK	2
#define P_CRUMB		3
#define P_WDT		4
#define P_RELOAD	5
#define P_TICKS		6
#define P_NBLINK	7
#define P_MODE		8
#define P_UNLK		9
#define P_UNLKV		10
#define P_RST		11
#define P_RSTV		12
#define P_UART		13
#define P_UTYPE		14

/* etapes du temoin (mot 0 = 0xE60B0000 | code EPD << 8 | etape) */
#define CRUMB_MAGIC	0xE60B0000
#define ST_GO		0x10	/* go accepte (contexte processus) */
#define ST_RESTART	0x18	/* appel de kernel_restart() */
#define ST_HOOK		0x20	/* crochet atteint (apres device_shutdown) ou saut direct */
#define ST_IRQOFF	0x30
#define ST_WDT0		0x31	/* watchdog arme une premiere fois */
/* 0x32, 0x33 : sous-etapes EPD, voir e60boot_hw.h */
#define ST_EPD		0x34
#define ST_QUIESCED	0x38
#define ST_UART		0x3a	/* FIFO de l'UART0 coupee */
#define ST_WDT		0x3c	/* watchdog recharge */
#define ST_TRAMP	0x3f	/* appel du trampoline */

/* registres S5PC100 (decalages) */
#define WTCON		0x00
#define WTDAT		0x04
#define WTCNT		0x08
#define APLL_CON	0x100
#define MPLL_CON	0x104
#define CLK_DIV0	0x300
#define CLK_DIV1	0x304
#define CLKGATE_D10	0x520

/* ---------- parametres (valeurs par defaut = E60) ---------- */
static unsigned int mach_type = 1826;		/* SNE-60K / SMDKC100 */
static ulong ram_base = 0x20000000;
static ulong ram_size = 0x10000000;		/* 256 Mo */
static ulong load_addr = 0x20008000;		/* zImage */
static ulong atag_addr = 0x20000100;
static ulong initrd_addr = 0x21000000;		/* base + 16 Mo */
static int use_shutdown = 1;
static int pass_rev_serial = 1;
static ulong expect_kernel_restart;
static ulong expect_mach;
/* watchdog */
static ulong wdt_phys = 0xEA200000;
static int wdt_rescue = 1;
static int wdt_timeout = 30;
static ulong wdt_pclk;			/* 0 = calcule depuis les registres */
static int wdt_cmdline = 1;
static int wdt_kmargin = 30;
/* horloges */
static ulong sys_phys = 0xE0100000;
static uint need_clk_khz = 666000;
/* temoins */
static ulong led_phys = 0xE0300224;	/* GPJ1DAT */
static ulong led_con_phys = 0xE0300220;	/* GPJ1CON (verification), 0 = non */
static int led_bit;			/* GPJ1(0) = LED bleue */
static int blink_ms = 150;
static ulong crumb_phys = 0xE0108418;	/* INFORM6 (+4 = INFORM7) */
static ulong rststat_phys = 0xE0108300;	/* RST_STAT (lecture seule) */
/* preparation materielle */
static ulong gpio_phys = 0xE0300000;
static int epd_prep = 1;
static int epd_run = 2;			/* RUN_SYS : 2 toujours, 1 si pas en RUN, 0 jamais */
static int uart_unfifo = 1;		/* couper la FIFO UART0 avant le saut */
static int quiesce = 7;			/* bit0 VIC, bit1 SDHCI, bit2 USB OTG */
static int l2_off;
/* charge utile de test */
static int test_end;			/* 0 watchdog, 1 reset logiciel, 2 clignote */
static int test_blinks = 5;
static ulong rst_phys = 0xE0200000;	/* SW_RESET : 0xC100 (comme MainApp) */
static ulong rst_val = 0xC100;
static ulong rst_unlock_phys;
static ulong rst_unlock_val;
static ulong uart_phys = 0xEC000000;	/* UART0 (ttySAC0) */
static int uart_type = 2;		/* 1 PL011, 2 Samsung */

module_param(mach_type, uint, 0444);
MODULE_PARM_DESC(mach_type, "numero de machine passe en r1 (E60: 1826)");
module_param(ram_base, ulong, 0444);
MODULE_PARM_DESC(ram_base, "base physique de la RAM (E60: 0x20000000)");
module_param(ram_size, ulong, 0444);
MODULE_PARM_DESC(ram_size, "taille RAM pour ATAG_MEM (E60: 0x10000000)");
module_param(load_addr, ulong, 0444);
MODULE_PARM_DESC(load_addr, "adresse physique du zImage et point d'entree (E60: 0x20008000)");
module_param(atag_addr, ulong, 0444);
MODULE_PARM_DESC(atag_addr, "adresse physique des ATAG, passee en r2 (E60: 0x20000100)");
module_param(initrd_addr, ulong, 0444);
MODULE_PARM_DESC(initrd_addr, "adresse physique de l'initrd (E60: 0x21000000)");
module_param(use_shutdown, int, 0644);
MODULE_PARM_DESC(use_shutdown, "1: passer par kernel_restart() (device_shutdown), 0: saut direct");
module_param(pass_rev_serial, int, 0644);
MODULE_PARM_DESC(pass_rev_serial, "1: recopier system_rev/system_serial dans les ATAG");
module_param(expect_kernel_restart, ulong, 0444);
MODULE_PARM_DESC(expect_kernel_restart, "adresse de kernel_restart lue dans /proc/kallsyms (verification)");
module_param(expect_mach, ulong, 0444);
MODULE_PARM_DESC(expect_mach, "si non nul, refuse de charger si machine_arch_type differe");
module_param(wdt_phys, ulong, 0444);
MODULE_PARM_DESC(wdt_phys, "adresse physique WTCON (0 = pas de watchdog ni de base de temps)");
module_param(wdt_rescue, int, 0644);
MODULE_PARM_DESC(wdt_rescue, "1: watchdog arme avec reset juste avant le saut (filet de securite)");
module_param(wdt_timeout, int, 0644);
MODULE_PARM_DESC(wdt_timeout, "delai du watchdog en secondes (max ~32 s a PCLK 66,75 MHz)");
module_param(wdt_pclk, ulong, 0644);
MODULE_PARM_DESC(wdt_pclk, "PCLK en Hz (0 = calcule depuis MPLL_CON/CLK_DIV1)");
module_param(wdt_cmdline, int, 0644);
MODULE_PARM_DESC(wdt_cmdline, "1: ajoute s3c2410_wdt.tmr_atboot=1 tmr_margin=N a la cmdline du 2e noyau");
module_param(wdt_kmargin, int, 0644);
MODULE_PARM_DESC(wdt_kmargin, "tmr_margin passe au 2e noyau (s), max 32");
module_param(sys_phys, ulong, 0444);
MODULE_PARM_DESC(sys_phys, "base SYSCON/horloges (0xE0100000), 0 = ne pas lire");
module_param(need_clk_khz, uint, 0644);
MODULE_PARM_DESC(need_clk_khz, "ARMCLK exige pour go (kHz, 0 = pas de verification)");
module_param(led_phys, ulong, 0444);
MODULE_PARM_DESC(led_phys, "registre de donnees de la LED (GPJ1DAT 0xE0300224), 0 = aucune");
module_param(led_con_phys, ulong, 0444);
MODULE_PARM_DESC(led_con_phys, "registre de config de la LED (GPJ1CON) pour verifier la sortie, 0 = non");
module_param(led_bit, int, 0444);
MODULE_PARM_DESC(led_bit, "numero de bit de la LED (GPJ1(0) = 0)");
module_param(blink_ms, int, 0644);
MODULE_PARM_DESC(blink_ms, "demi-periode des clignotements (ms)");
module_param(crumb_phys, ulong, 0444);
MODULE_PARM_DESC(crumb_phys, "temoin : 2 mots (INFORM6/INFORM7 = 0xE0108418), 0 = aucun");
module_param(rststat_phys, ulong, 0444);
MODULE_PARM_DESC(rststat_phys, "RST_STAT (0xE0108300), lu seulement");
module_param(gpio_phys, ulong, 0444);
MODULE_PARM_DESC(gpio_phys, "base GPIO (0xE0300000) pour le bus EPD");
module_param(epd_prep, int, 0644);
MODULE_PARM_DESC(epd_prep, "1: remettre le Broadsheet en mode RUN avant le saut");
module_param(epd_run, int, 0644);
MODULE_PARM_DESC(epd_run, "RUN_SYS : 2 toujours, 1 seulement si SYS_STAT n'indique pas RUN, 0 jamais");
module_param(uart_unfifo, int, 0644);
MODULE_PARM_DESC(uart_unfifo, "1: couper la FIFO de l'UART (uart_phys, type 2) avant le saut");
module_param(quiesce, int, 0644);
MODULE_PARM_DESC(quiesce, "masque : 1 VIC, 2 SDHCI (attente+reset), 4 USB OTG");
module_param(l2_off, int, 0644);
MODULE_PARM_DESC(l2_off, "1: couper le L2 (ACTLR.L2EN) dans le trampoline");
module_param(test_end, int, 0644);
MODULE_PARM_DESC(test_end, "charge de test : 0 attendre le watchdog, 1 reset logiciel, 2 clignoter");
module_param(test_blinks, int, 0644);
MODULE_PARM_DESC(test_blinks, "charge de test : nombre de clignotements");
module_param(rst_phys, ulong, 0444);
MODULE_PARM_DESC(rst_phys, "registre de reset logiciel (E60 0xE0200000), 0 = aucun");
module_param(rst_val, ulong, 0444);
MODULE_PARM_DESC(rst_val, "valeur ecrite pour le reset logiciel (E60 0xC100)");
module_param(rst_unlock_phys, ulong, 0444);
MODULE_PARM_DESC(rst_unlock_phys, "registre de deverrouillage ecrit avant le reset (QEMU)");
module_param(rst_unlock_val, ulong, 0444);
MODULE_PARM_DESC(rst_unlock_val, "valeur de deverrouillage");
module_param(uart_phys, ulong, 0444);
MODULE_PARM_DESC(uart_phys, "UART pour les messages de la charge de test, 0 = aucune");
module_param(uart_type, int, 0444);
MODULE_PARM_DESC(uart_type, "1 PL011, 2 UART Samsung");

/* ---------- tampons d'image ---------- */
struct e60_blob {
	const char *name;
	unsigned long max;
	unsigned long size;
	unsigned int npages;
	unsigned int maxpages;
	struct page **pages;
	int writer;
};

static struct e60_blob kblob = { .name = "kernel", .max = MAX_KERNEL };
static struct e60_blob iblob = { .name = "initrd", .max = MAX_INITRD };
static char cmdline[MAX_CMDLINE];
static char final_cmdline[MAX_CMDLINE + 128];
static DEFINE_MUTEX(e60_lock);
static LIST_HEAD(reject_list);
static unsigned int nreject, nreject_total;

/* objets de preparation */
static struct page *list_head_page;
static LIST_HEAD(list_pages);
static unsigned int nlist_pages;
static struct page *atag_page;
static struct page *tramp_page;
static struct page *payload_page;
static int prepared;
static int prepared_test;
static int going;
static char last_check[512];

/* projections permanentes (faites au chargement) */
static void __iomem *io_crumb, *io_led, *io_ledcon, *io_wdt, *io_sys;
static void __iomem *io_gpio, *io_rststat, *io_uart;
static void __iomem *io_vic[3], *io_sdhci[3], *io_otg;
static const unsigned long vic_phys[3] = { 0xE4000000, 0xE4100000, 0xE4200000 };
static const unsigned long sdhci_phys[3] = { 0xED800000, 0xED900000, 0xEDA00000 };
#define OTG_PHYS 0xED200000

/* temoins lus au chargement */
static u32 boot_crumb0, boot_crumb1, boot_rststat;
static int boot_crumb_valid, boot_rst_valid;

/* resultats de la derniere preparation materielle */
static u32 crumb_base = CRUMB_MAGIC;
static u32 wdt_count_cfg, wdt_ticks_per_s, blink_ticks_cfg;

extern char e60_tramp_start[], e60_tramp_hdr[], e60_tramp_end[];
extern char e60_payload_start[], e60_payload_params[], e60_payload_end[];

static struct proc_dir_entry *e60_dir;

/* ---------- utilitaires MMIO ---------- */
static void __iomem *map_reg(unsigned long phys)
{
	void __iomem *p;

	if (!phys)
		return NULL;
	p = ioremap(phys & PAGE_MASK, PAGE_SIZE);
	if (!p)
		return NULL;
	return p + (phys & ~PAGE_MASK);
}

static void unmap_reg(void __iomem *p)
{
	if (p)
		iounmap((void __iomem *)((unsigned long)p & PAGE_MASK));
}

static void crumb_set(u32 stage)
{
	if (io_crumb) {
		writel(crumb_base | stage, io_crumb);
		dsb();
	}
}

static void crumb_set2(u32 v)
{
	if (io_crumb)
		writel(v, io_crumb + 4);
}

static int led_usable(void)
{
	u32 con;

	if (!io_led)
		return 0;
	if (!io_ledcon)
		return 1;
	con = (readl(io_ledcon) >> (4 * led_bit)) & 0xf;
	return con == 1;	/* broche configuree en sortie */
}

static void led_set(int on)
{
	u32 v;

	if (!led_usable())
		return;
	v = readl(io_led);
	if (on)
		v |= 1u << led_bit;
	else
		v &= ~(1u << led_bit);
	writel(v, io_led);
}

/* frequences calculees depuis les registres (formules de
 * plat-s5pc1xx/s5pc100-clock.c:1223-1236 et pll.h:29-44) */
static unsigned long pll_khz(u32 con)
{
	u32 m = (con >> 16) & 0x3ff, p = (con >> 8) & 0x3f, s = con & 7;

	if (!p)
		return 0;
	return 12000UL * m / (p << s);
}

static unsigned long armclk_khz(void)
{
	u32 div0;

	if (!io_sys)
		return 0;
	div0 = readl(io_sys + CLK_DIV0);
	return pll_khz(readl(io_sys + APLL_CON)) / ((div0 & 1) + 1) /
		(((div0 >> 4) & 7) + 1);
}

static unsigned long pclk_hz(void)
{
	u32 div1;
	unsigned long khz;

	if (wdt_pclk)
		return wdt_pclk;
	if (io_sys) {
		div1 = readl(io_sys + CLK_DIV1);
		khz = pll_khz(readl(io_sys + MPLL_CON)) /
			(((div1 >> 12) & 7) + 1) / (((div1 >> 16) & 7) + 1);
		if (khz >= 20000 && khz <= 150000)
			return khz * 1000;
	}
	return 66750000;	/* valeur du dmesg d'origine (PCLK=66750000) */
}

/* watchdog : prescaler 255 (/256) et diviseur /128 => tic = PCLK/32768 */
static void wdt_compute(void)
{
	unsigned long tps = pclk_hz() / 32768;
	unsigned long cnt;
	int t = wdt_timeout < 1 ? 1 : wdt_timeout;

	cnt = (unsigned long)t * tps;
	if (cnt > 0xffff)
		cnt = 0xffff;
	if (cnt < 16)
		cnt = 16;
	wdt_ticks_per_s = tps;
	wdt_count_cfg = cnt;
	blink_ticks_cfg = (unsigned long)(blink_ms > 0 ? blink_ms : 0) * tps / 1000;
}

/* min_s : delai minimal en secondes, quel que soit wdt_timeout (0 = aucun) */
static void wdt_arm(unsigned int min_s)
{
	u32 con, cnt;

	if (!io_wdt)
		return;
	wdt_compute();
	cnt = wdt_count_cfg;
	if (cnt < min_s * wdt_ticks_per_s)
		cnt = min(min_s * wdt_ticks_per_s, (u32)0xffff);
	writel(0, io_wdt + WTCON);
	writel(cnt, io_wdt + WTDAT);
	writel(cnt, io_wdt + WTCNT);
	/* prescaler 255, /128, enable ; reset seulement si wdt_rescue */
	con = (255 << 8) | (3 << 3) | (1 << 5) | (wdt_rescue ? 1 : 0);
	writel(con, io_wdt + WTCON);
}

/* ---------- EPD et UART (code partage avec hosttest/) ---------- */
#include "e60boot_hw.h"

/* ---------- mise au repos des maitres DMA / interruptions ---------- */
static u32 quiesce_hw(void)
{
	u32 done = 0, gate = 0;
	unsigned int i, t;

	if (io_sys)
		gate = readl(io_sys + CLKGATE_D10);
	if (quiesce & 1) {
		for (i = 0; i < 3; i++) {
			if (!io_vic[i])
				continue;
			writel(0xffffffff, io_vic[i] + 0x14);	/* VICINTENCLEAR */
			writel(0xffffffff, io_vic[i] + 0x1c);	/* VICSOFTINTCLEAR */
			writel(0, io_vic[i] + 0xf00);		/* VICADDRESS */
		}
		done |= 1;
	}
	if ((quiesce & 2) && io_sys) {
		for (i = 0; i < 3; i++) {
			/* horloge HCLK du bloc coupee : ne pas y toucher */
			if (!io_sdhci[i] || !(gate & (1 << (5 + i))))
				continue;
			for (t = 0; t < 100000 && (readl(io_sdhci[i] + 0x24) & 3); t++)
				udelay(1);	/* CMD/DAT inhibit : transfert en cours */
			writeb(0x01, io_sdhci[i] + 0x2f);	/* SOFTWARE_RESET_ALL */
			for (t = 0; t < 100000 && (readb(io_sdhci[i] + 0x2f) & 1); t++)
				udelay(1);
			done |= 0x10 << i;
		}
	}
	if ((quiesce & 4) && io_sys && io_otg && (gate & (1 << 3))) {
		writel(readl(io_otg + 0x804) | 2, io_otg + 0x804);	/* DCTL.SftDiscon */
		for (t = 0; t < 100000 && !(readl(io_otg + 0x10) & (1u << 31)); t++)
			udelay(1);					/* AHBIdle */
		writel(1, io_otg + 0x10);				/* GRSTCTL.CSftRst */
		for (t = 0; t < 100000 && (readl(io_otg + 0x10) & 1); t++)
			udelay(1);
		done |= 0x100;
	}
	return done;
}

/* ---------- zones interdites aux pages sources ---------- */
static int in_range(unsigned long p, unsigned long s, unsigned long len)
{
	return p >= s && p < s + len;
}

static int phys_is_reserved(unsigned long phys)
{
	if (in_range(phys, atag_addr & PAGE_MASK, PAGE_SIZE))
		return 1;
	if (in_range(phys, load_addr, MAX_KERNEL))
		return 1;
	if (in_range(phys, initrd_addr, MAX_INITRD))
		return 1;
	/* le trampoline doit etre mappable 1:1 dans l'espace utilisateur */
	if (phys >= TASK_SIZE - SZ_2M)
		return 1;
	return 0;
}

static void free_rejects(void)
{
	struct page *p, *n;

	list_for_each_entry_safe(p, n, &reject_list, lru) {
		list_del(&p->lru);
		__free_page(p);
	}
	nreject = 0;
}

static struct page *alloc_safe_page(void)
{
	unsigned int tries;

	for (tries = 0; tries < 8192; tries++) {
		struct page *p = alloc_page(GFP_KERNEL);

		if (!p)
			return NULL;
		if (!PageHighMem(p) && !phys_is_reserved(page_to_phys(p)))
			return p;
		list_add(&p->lru, &reject_list);
		nreject++;
		nreject_total++;
	}
	return NULL;
}

static void blob_free(struct e60_blob *b)
{
	unsigned int i;

	for (i = 0; i < b->npages; i++)
		if (b->pages[i])
			__free_page(b->pages[i]);
	b->npages = 0;
	b->size = 0;
}

static int blob_init(struct e60_blob *b)
{
	b->maxpages = b->max >> PAGE_SHIFT;
	b->pages = vmalloc(b->maxpages * sizeof(struct page *));
	if (!b->pages)
		return -ENOMEM;
	memset(b->pages, 0, b->maxpages * sizeof(struct page *));
	return 0;
}

static u32 blob_crc32(struct e60_blob *b)
{
	u32 crc = ~0U;
	unsigned long left = b->size;
	unsigned int i;

	for (i = 0; i < b->npages && left; i++) {
		unsigned long n = min(left, (unsigned long)PAGE_SIZE);

		crc = crc32_le(crc, page_address(b->pages[i]), n);
		left -= n;
	}
	return ~crc;
}

static u32 blob_word(struct e60_blob *b, unsigned long off)
{
	if (off + 4 > b->size || (off >> PAGE_SHIFT) >= b->npages)
		return 0;
	return *(u32 *)((char *)page_address(b->pages[off >> PAGE_SHIFT]) +
			(off & ~PAGE_MASK));
}

static void blob_phys_span(struct e60_blob *b, unsigned long *lo, unsigned long *hi)
{
	unsigned int i;

	*lo = ~0UL;
	*hi = 0;
	for (i = 0; i < b->npages; i++) {
		unsigned long p = page_to_phys(b->pages[i]);

		if (p < *lo)
			*lo = p;
		if (p > *hi)
			*hi = p;
	}
}

/* ---------- ecriture kernel / initrd ---------- */
static int blob_open(struct inode *inode, struct file *f)
{
	struct e60_blob *b = PDE(inode)->data;

	if (!(f->f_mode & FMODE_WRITE))
		return -EINVAL;
	mutex_lock(&e60_lock);
	if (b->writer || going) {
		mutex_unlock(&e60_lock);
		return -EBUSY;
	}
	b->writer = 1;
	blob_free(b);
	mutex_unlock(&e60_lock);
	f->private_data = b;
	return 0;
}

static ssize_t blob_write(struct file *f, const char __user *buf,
			  size_t count, loff_t *ppos)
{
	struct e60_blob *b = f->private_data;
	size_t done = 0;
	ssize_t ret = 0;

	mutex_lock(&e60_lock);
	if (*ppos != b->size) {
		ret = -EINVAL;
		goto out;
	}
	if (b->size + count > b->max) {
		ret = -EFBIG;
		goto out;
	}
	while (done < count) {
		unsigned long off = b->size & ~PAGE_MASK;
		unsigned int idx = b->size >> PAGE_SHIFT;
		size_t n = min(count - done, (size_t)(PAGE_SIZE - off));

		if (idx >= b->npages) {
			struct page *p = alloc_safe_page();

			if (!p) {
				ret = -ENOMEM;
				goto out;
			}
			b->pages[b->npages++] = p;
		}
		if (copy_from_user((char *)page_address(b->pages[idx]) + off,
				   buf + done, n)) {
			ret = -EFAULT;
			goto out;
		}
		b->size += n;
		done += n;
	}
out:
	if (done) {
		*ppos += done;
		ret = done;	/* deja correct en v0.3 : octets reellement pris */
	}
	mutex_unlock(&e60_lock);
	return ret;
}

static int blob_release(struct inode *inode, struct file *f)
{
	struct e60_blob *b = f->private_data;

	mutex_lock(&e60_lock);
	b->writer = 0;
	free_rejects();
	mutex_unlock(&e60_lock);
	printk(KERN_INFO "e60boot: %s charge : %lu octets, %u pages, crc32 %08x\n",
	       b->name, b->size, b->npages, blob_crc32(b));
	return 0;
}

static const struct file_operations blob_fops = {
	.owner   = THIS_MODULE,
	.open    = blob_open,
	.write   = blob_write,
	.release = blob_release,
};

/* ---------- cmdline ---------- */
static int cmdline_show(struct seq_file *m, void *v)
{
	seq_printf(m, "%s\n", cmdline);
	return 0;
}

static int cmdline_open(struct inode *inode, struct file *f)
{
	return single_open(f, cmdline_show, NULL);
}

static ssize_t cmdline_write(struct file *f, const char __user *buf,
			     size_t count, loff_t *ppos)
{
	char tmp[MAX_CMDLINE];
	size_t len = count;

	if (count >= MAX_CMDLINE)
		return -EINVAL;
	if (copy_from_user(tmp, buf, count))
		return -EFAULT;
	tmp[len] = 0;
	while (len && (tmp[len - 1] == '\n' || tmp[len - 1] == '\r'))
		tmp[--len] = 0;
	mutex_lock(&e60_lock);
	if (going) {
		mutex_unlock(&e60_lock);
		return -EBUSY;
	}
	memcpy(cmdline, tmp, len + 1);
	mutex_unlock(&e60_lock);
	return count;	/* depuis v0.4 : TOUT ce qui a ete recu, '\n' compris */
}

static const struct file_operations cmdline_fops = {
	.owner   = THIS_MODULE,
	.open    = cmdline_open,
	.read    = seq_read,
	.llseek  = seq_lseek,
	.release = single_release,
	.write   = cmdline_write,
};

/* ---------- verifications ---------- */
static int check_clock(char *why, size_t len)
{
	unsigned long a;

	if (!need_clk_khz || !io_sys)
		return 0;
	a = armclk_khz();
	if (a * 50 < need_clk_khz * 49UL || a * 50 > need_clk_khz * 51UL) {
		snprintf(why, len, "ARMCLK %lu kHz != %u kHz : faire "
			 "echo %u > /sys/devices/system/cpu/cpu0/cpufreq/scaling_setspeed",
			 a, need_clk_khz, need_clk_khz);
		return -EAGAIN;
	}
	return 0;
}

static int check_addrs(char *why, size_t len)
{
	if (!in_range(load_addr, ram_base, ram_size) ||
	    !in_range(atag_addr, ram_base, ram_size) ||
	    (load_addr & ~PAGE_MASK) || (initrd_addr & ~PAGE_MASK) ||
	    (atag_addr & 3)) {
		snprintf(why, len, "adresses hors RAM ou mal alignees");
		return -EINVAL;
	}
	return 0;
}

static int wdt_cmdline_active(void)
{
	return io_wdt && wdt_rescue && wdt_cmdline;
}

static void build_final_cmdline(void)
{
	int m = wdt_kmargin;

	if (m < 1)
		m = 1;
	if (m > 32)
		m = 32;
	if (wdt_cmdline_active())
		snprintf(final_cmdline, sizeof(final_cmdline),
			 "%s s3c2410_wdt.tmr_atboot=1 s3c2410_wdt.tmr_margin=%d",
			 cmdline, m);
	else
		snprintf(final_cmdline, sizeof(final_cmdline), "%s", cmdline);
}

static int check_image(char *why, size_t len)
{
	u32 magic, zs, ze;

	if (!kblob.size) {
		snprintf(why, len, "aucun noyau charge");
		return -ENOENT;
	}
	magic = blob_word(&kblob, 0x24);
	zs = blob_word(&kblob, 0x28);
	ze = blob_word(&kblob, 0x2c);
	if (magic != ZIMAGE_MAGIC) {
		snprintf(why, len, "magique zImage absent (0x%08x a 0x24)", magic);
		return -EINVAL;
	}
	if (kblob.size < 0x30 || kblob.size > MAX_KERNEL) {
		snprintf(why, len, "taille noyau anormale (%lu)", kblob.size);
		return -EINVAL;
	}
	if (ze <= zs || ze - zs > kblob.size) {
		snprintf(why, len, "zImage tronque : en-tete dit %u octets, recu %lu",
			 ze - zs, kblob.size);
		return -EINVAL;
	}
	if (!cmdline[0]) {
		snprintf(why, len, "cmdline vide");
		return -EINVAL;
	}
	/* le noyau tronque a COMMAND_LINE_SIZE : les options du watchdog,
	 * ajoutees a la fin, seraient perdues en silence */
	build_final_cmdline();
	if (strlen(final_cmdline) >= COMMAND_LINE_SIZE) {
		snprintf(why, len, "cmdline transmise trop longue (max %d)",
			 COMMAND_LINE_SIZE - 1);
		return -EINVAL;
	}
	if (check_addrs(why, len))
		return -EINVAL;
	if (!in_range(load_addr + kblob.size - 1, ram_base, ram_size)) {
		snprintf(why, len, "zImage hors RAM");
		return -EINVAL;
	}
	if (in_range(atag_addr & PAGE_MASK, load_addr, kblob.size) ||
	    in_range(load_addr, atag_addr & PAGE_MASK, PAGE_SIZE)) {
		snprintf(why, len, "ATAG et zImage se chevauchent");
		return -EINVAL;
	}
	if (iblob.size) {
		if (!in_range(initrd_addr + iblob.size - 1, ram_base, ram_size) ||
		    !in_range(initrd_addr, ram_base, ram_size) ||
		    initrd_addr < load_addr + MAX_KERNEL) {
			snprintf(why, len, "initrd_addr invalide");
			return -EINVAL;
		}
	}
	snprintf(why, len, "OK");
	return 0;
}

/* ---------- preparation (liste + ATAG + trampoline) ---------- */
struct list_writer {
	u32 *va;
	unsigned int idx;
};

#define WORDS_PER_PAGE	(PAGE_SIZE / 4)

static void free_prepared(void)
{
	struct page *p, *n;

	list_for_each_entry_safe(p, n, &list_pages, lru) {
		list_del(&p->lru);
		__free_page(p);
	}
	list_head_page = NULL;
	nlist_pages = 0;
	if (atag_page)
		__free_page(atag_page);
	atag_page = NULL;
	if (tramp_page)
		__free_page(tramp_page);
	tramp_page = NULL;
	if (payload_page)
		__free_page(payload_page);
	payload_page = NULL;
	prepared = 0;
	prepared_test = 0;
}

static struct page *new_list_page(void)
{
	struct page *p = alloc_safe_page();

	if (!p)
		return NULL;
	memset(page_address(p), 0, PAGE_SIZE);
	list_add_tail(&p->lru, &list_pages);
	nlist_pages++;
	return p;
}

static int lw_add(struct list_writer *w, u32 dst, u32 src)
{
	if (w->idx + 2 >= WORDS_PER_PAGE - 2) {
		struct page *np = new_list_page();

		if (!np)
			return -ENOMEM;
		w->va[w->idx++] = ENT_NEXT;
		w->va[w->idx++] = page_to_phys(np);
		w->va = page_address(np);
		w->idx = 0;
	}
	w->va[w->idx++] = dst;
	w->va[w->idx++] = src;
	return 0;
}

static u32 *atag_put(u32 *t, u32 size, u32 tag)
{
	t[0] = size;
	t[1] = tag;
	return t + 2;
}

static int build_atags(char *why, size_t len)
{
	u32 *base, *t;
	size_t cl = strlen(final_cmdline);
	unsigned long off = atag_addr & ~PAGE_MASK;

	atag_page = alloc_safe_page();
	if (!atag_page)
		return -ENOMEM;
	memset(page_address(atag_page), 0, PAGE_SIZE);
	base = t = (u32 *)((char *)page_address(atag_page) + off);

	if (off + 4 * (5 + 4 + 4 + 3 + 4 + 2 + 2) + cl + 4 > PAGE_SIZE) {
		snprintf(why, len, "ATAG ne tiennent pas dans la page");
		return -EINVAL;
	}
	t = atag_put(t, 5, ATAG_CORE);
	t[0] = 1; t[1] = PAGE_SIZE; t[2] = 0; t += 3;
	t = atag_put(t, 4, ATAG_MEM);
	t[0] = ram_size; t[1] = ram_base; t += 2;
	if (iblob.size) {
		t = atag_put(t, 4, ATAG_INITRD2);
		t[0] = initrd_addr; t[1] = iblob.size; t += 2;
	}
	if (pass_rev_serial) {
		t = atag_put(t, 3, ATAG_REVISION);
		t[0] = system_rev; t += 1;
		t = atag_put(t, 4, ATAG_SERIAL);
		t[0] = system_serial_low; t[1] = system_serial_high; t += 2;
	}
	t = atag_put(t, 2 + (cl + 1 + 3) / 4, ATAG_CMDLINE);
	memcpy(t, final_cmdline, cl + 1);
	t += (cl + 1 + 3) / 4;
	t = atag_put(t, 0, ATAG_NONE);
	return (int)((char *)t - (char *)base);
}

static void fill_payload_params(u32 *p)
{
	p[P_CBASE] = CRUMB_MAGIC;	/* complete dans e60_final_jump */
	p[P_LED] = led_usable() ? led_phys : 0;
	p[P_LEDMASK] = 1u << led_bit;
	p[P_CRUMB] = io_crumb ? crumb_phys : 0;
	p[P_WDT] = io_wdt ? wdt_phys : 0;	/* base de temps (toujours armee) */
	p[P_RELOAD] = wdt_count_cfg;
	p[P_TICKS] = blink_ticks_cfg;
	p[P_NBLINK] = test_blinks < 0 ? 0 : test_blinks;
	p[P_MODE] = test_end;
	/* "attendre le watchdog" sans reset arme bloquerait : reset logiciel */
	if (test_end == 0 && !(io_wdt && wdt_rescue))
		p[P_MODE] = 1;
	p[P_UNLK] = rst_unlock_phys;
	p[P_UNLKV] = rst_unlock_val;
	p[P_RST] = rst_phys;
	p[P_RSTV] = rst_val;
	p[P_UART] = uart_phys;
	p[P_UTYPE] = uart_type;
}

static int e60_prepare(int test, char *why, size_t len)
{
	struct list_writer w;
	unsigned int i;
	int ret, atag_bytes = 0;
	size_t tsz = e60_tramp_end - e60_tramp_start;
	size_t psz = e60_payload_end - e60_payload_start;
	u32 *hdr, *lhdr;

	free_prepared();
	if (test)
		ret = check_addrs(why, len);
	else
		ret = check_image(why, len);
	if (ret)
		return ret;
	ret = check_clock(why, len);
	if (ret)
		return ret;
	if (tsz > PAGE_SIZE || psz > PAGE_SIZE) {
		snprintf(why, len, "trampoline ou charge trop gros");
		return -EINVAL;
	}
	wdt_compute();
	build_final_cmdline();

	if (!test) {
		atag_bytes = build_atags(why, len);
		if (atag_bytes < 0) {
			ret = atag_bytes;
			goto fail;
		}
	} else {
		payload_page = alloc_safe_page();
		if (!payload_page) {
			ret = -ENOMEM;
			goto fail;
		}
		memset(page_address(payload_page), 0, PAGE_SIZE);
		memcpy(page_address(payload_page), e60_payload_start, psz);
		fill_payload_params((u32 *)((char *)page_address(payload_page) +
				   (e60_payload_params - e60_payload_start)));
	}

	tramp_page = alloc_safe_page();
	if (!tramp_page) {
		ret = -ENOMEM;
		goto fail;
	}
	memset(page_address(tramp_page), 0, PAGE_SIZE);
	memcpy(page_address(tramp_page), e60_tramp_start, tsz);

	list_head_page = new_list_page();
	if (!list_head_page) {
		ret = -ENOMEM;
		goto fail;
	}
	lhdr = w.va = page_address(list_head_page);
	hdr = (u32 *)((char *)page_address(tramp_page) +
		      (e60_tramp_hdr - e60_tramp_start));
	hdr[H_ENTRY] = load_addr;
	hdr[H_MACH] = mach_type;
	hdr[H_ATAG] = atag_addr;
	hdr[H_MAGIC] = LIST_MAGIC;
	hdr[H_FLAGS] = (l2_off ? F_L2OFF : 0) | (io_wdt ? F_WDTRELOAD : 0);
	if (led_usable()) {
		hdr[H_LEDVA] = (u32)io_led;
		hdr[H_LEDPA] = led_phys;
	}
	hdr[H_LEDMASK] = 1u << led_bit;
	if (io_crumb) {
		hdr[H_CRUMBVA] = (u32)io_crumb;
		hdr[H_CRUMBPA] = crumb_phys;
	}
	if (io_wdt) {
		hdr[H_WDTVA] = (u32)io_wdt;
		hdr[H_WDTPA] = wdt_phys;
	}
	hdr[H_TICKS] = blink_ticks_cfg;
	hdr[H_RELOAD] = wdt_count_cfg;
	hdr[H_CBASE] = CRUMB_MAGIC;
	memcpy(lhdr, hdr, H_WORDS * 4);	/* copie informative */
	w.idx = H_WORDS;

	if (test) {
		ret = lw_add(&w, load_addr | ENT_COPY, page_to_phys(payload_page));
	} else {
		ret = lw_add(&w, (atag_addr & PAGE_MASK) | ENT_COPY,
			     page_to_phys(atag_page));
		for (i = 0; !ret && i < kblob.npages; i++)
			ret = lw_add(&w, (load_addr + (i << PAGE_SHIFT)) | ENT_COPY,
				     page_to_phys(kblob.pages[i]));
		for (i = 0; !ret && i < iblob.npages; i++)
			ret = lw_add(&w, (initrd_addr + (i << PAGE_SHIFT)) | ENT_COPY,
				     page_to_phys(iblob.pages[i]));
	}
	if (ret)
		goto fail;
	w.va[w.idx++] = ENT_END;
	w.va[w.idx++] = 0;

	free_rejects();
	prepared = 1;
	prepared_test = test;
	if (test)
		snprintf(why, len,
			 "OK TEST: charge %u o -> 0x%08lx, fin=%d, %d eclairs, "
			 "liste @%08lx, trampoline %u o @%08lx, wdt %s %u tics (%u/s)",
			 (unsigned)psz, load_addr, test_end, test_blinks,
			 (unsigned long)page_to_phys(list_head_page), (unsigned)tsz,
			 (unsigned long)page_to_phys(tramp_page),
			 io_wdt ? (wdt_rescue ? "reset" : "minuterie") : "absent",
			 wdt_count_cfg, wdt_ticks_per_s);
	else
		snprintf(why, len,
			 "OK: %u pages noyau + %u pages initrd + 1 page ATAG (%d o), "
			 "%u page(s) de liste @%08lx, trampoline %u o @%08lx, wdt %s",
			 kblob.npages, iblob.npages, atag_bytes, nlist_pages,
			 (unsigned long)page_to_phys(list_head_page), (unsigned)tsz,
			 (unsigned long)page_to_phys(tramp_page),
			 io_wdt ? (wdt_rescue ? "reset" : "minuterie") : "absent");
	return 0;
fail:
	free_rejects();
	free_prepared();
	if (ret == -ENOMEM)
		snprintf(why, len, "plus de memoire");
	return ret;
}

/* ---------- le saut ---------- */
typedef void (*tramp_fn_t)(unsigned long list_phys);

static void __attribute__((noreturn)) e60_final_jump(void)
{
	unsigned long tphys = page_to_phys(tramp_page);
	unsigned long lphys = page_to_phys(list_head_page);
	unsigned long base = tphys & ~(SZ_2M - 1);
	unsigned long secbits = PMD_TYPE_SECT | PMD_SECT_AP_WRITE | PMD_SECT_AP_READ;
	struct mm_struct *mm = current->active_mm ? current->active_mm : &init_mm;
	u32 *hdr = (u32 *)((char *)page_address(tramp_page) +
			   (e60_tramp_hdr - e60_tramp_start));
	int epd = EPD_NONE;
	u32 q = 0;
	pmd_t *pmd;

	local_irq_disable();
	local_fiq_disable();
	crumb_set(ST_IRQOFF);
	/* filet de securite des maintenant : le .shutdown du pilote watchdog est
	 * deja passe (crochet), plus rien ne l'arretera.  Au moins 20 s : EPD
	 * (8 s) + repos (< 1 s) tiennent meme avec un petit wdt_timeout. */
	wdt_arm(20);
	crumb_set(ST_WDT0);

	if (epd_prep && io_gpio) {
		epd = epd_prepare();
		crumb_base = CRUMB_MAGIC | (epd << 8);
		crumb_set2(epd_pack());
	}
	crumb_set(ST_EPD);
	if (quiesce)
		q = quiesce_hw();
	crumb_set(ST_QUIESCED);
	printk(KERN_EMERG "e60boot: EPD code %d (SYS_STAT %04x -> %04x, HRDY %u us, "
	       "total %u us), repos 0x%x, saut %s\n", epd, epd_stat_before,
	       epd_stat_after, epd_hrdy_us, epd_us,
	       q, prepared_test ? "TEST" : "noyau");

	/* plus aucun printk apres ce point */
	uart_fifo_off();
	crumb_set(ST_UART);

	led_set(0);
	wdt_arm(0);			/* delai complet pour la suite */
	crumb_set(ST_WDT);

	/* base du temoin (code EPD) pour le trampoline et la charge */
	hdr[H_CBASE] = crumb_base;
	hdr[H_TICKS] = blink_ticks_cfg;
	hdr[H_RELOAD] = wdt_count_cfg;
	if (prepared_test && payload_page) {
		u32 *p = (u32 *)((char *)page_address(payload_page) +
				 (e60_payload_params - e60_payload_start));
		p[P_CBASE] = crumb_base;
		p[P_TICKS] = blink_ticks_cfg;
		p[P_RELOAD] = wdt_count_cfg;
	}

	/* mapping 1:1 (section 2 Mo) du trampoline, comme
	 * setup_mm_for_reboot() : VA == PA, non cache, domaine 0 */
	pmd = pmd_offset(pgd_offset(mm, base), base);
	pmd[0] = __pmd(base | secbits);
	pmd[1] = __pmd((base + SZ_1M) | secbits);
	flush_pmd_entry(pmd);

	/* toucher une fois les VA utilisees par le trampoline (les entrees
	 * pgd de la zone ioremap sont recopiees paresseusement) */
	crumb_set(ST_TRAMP);
	led_set(0);
	if (io_wdt)
		(void)readl(io_wdt + WTCNT);

	flush_cache_all();
	local_flush_tlb_all();

	((tramp_fn_t)tphys)(lphys);
	for (;;)
		;
}

static void e60_restart_hook(char mode)
{
	crumb_set(ST_HOOK);
	printk(KERN_EMERG "e60boot: saut vers %s (entree %08lx, machine %u, ATAG %08lx)\n",
	       prepared_test ? "la charge de test" : "le second noyau",
	       load_addr, mach_type, atag_addr);
	e60_final_jump();
}

/* ---------- go ---------- */
static ssize_t go_write(struct file *f, const char __user *buf,
			size_t count, loff_t *ppos)
{
	char tmp[64];
	char why[320];
	size_t len = count;
	int ret, test;

	if (count >= sizeof(tmp))
		return -EINVAL;
	if (copy_from_user(tmp, buf, count))
		return -EFAULT;
	tmp[len] = 0;
	while (len && (tmp[len - 1] == '\n' || tmp[len - 1] == '\r'))
		tmp[--len] = 0;

	mutex_lock(&e60_lock);
	if (going || kblob.writer || iblob.writer) {
		mutex_unlock(&e60_lock);
		return -EBUSY;
	}
	if (!strcmp(tmp, "check") || !strcmp(tmp, "check-test")) {
		test = tmp[5] == '-';
		ret = e60_prepare(test, why, sizeof(why));
		free_prepared();
		snprintf(last_check, sizeof(last_check), "%s%s (%d)",
			 test ? "[test] " : "", why, ret);
		mutex_unlock(&e60_lock);
		printk(KERN_INFO "e60boot: check: %s\n", last_check);
		return ret ? ret : (ssize_t)count;	/* depuis v0.4 : count recu */
	}
	if (!strcmp(tmp, GO_MAGIC))
		test = 0;
	else if (!strcmp(tmp, TEST_MAGIC))
		test = 1;
	else {
		mutex_unlock(&e60_lock);
		printk(KERN_WARNING "e60boot: chaine de confirmation incorrecte\n");
		return -EPERM;
	}
	ret = e60_prepare(test, why, sizeof(why));
	snprintf(last_check, sizeof(last_check), "%s%s (%d)",
		 test ? "[test] " : "", why, ret);
	printk(KERN_INFO "e60boot: go: %s\n", last_check);
	if (ret) {
		mutex_unlock(&e60_lock);
		return ret;
	}
	going = 1;
	crumb_base = CRUMB_MAGIC;
	crumb_set2(0);
	crumb_set(ST_GO);
	mutex_unlock(&e60_lock);

	printk(KERN_EMERG "e60boot: demarrage %s (%s), cmdline \"%s\"\n",
	       test ? "de la charge de test" : "du second noyau",
	       use_shutdown ? "kernel_restart/device_shutdown" : "saut direct",
	       test ? "-" : final_cmdline);
	if (use_shutdown) {
		arm_pm_restart = e60_restart_hook;
		crumb_set(ST_RESTART);
		kernel_restart(NULL);		/* ne revient pas */
	}
	crumb_set(ST_HOOK);
	e60_final_jump();
	return count;
}

static const struct file_operations go_fops = {
	.owner = THIS_MODULE,
	.write = go_write,
};

/* ---------- temoins ---------- */
static const char *stage_name(u32 v)
{
	if ((v & 0xffff0000) != CRUMB_MAGIC)
		return "aucun temoin e60boot";
	switch (v & 0xff) {
	case ST_GO: return "go accepte (avant kernel_restart)";
	case ST_RESTART: return "dans kernel_restart (notificateurs/device_shutdown)";
	case ST_HOOK: return "crochet atteint (device_shutdown termine)";
	case ST_IRQOFF: return "IRQ coupees, armement du watchdog";
	case ST_WDT0: return "watchdog arme, lecture de l'etat EPD";
	case ST_EPD_CMD: return "EPD : envoi de RUN_SYS";
	case ST_EPD_WAIT: return "EPD : attente apres RUN_SYS";
	case ST_EPD: return "EPD prepare, mise au repos en cours";
	case ST_QUIESCED: return "repos fait, FIFO UART a couper";
	case ST_UART: return "FIFO UART coupee, recharge du watchdog";
	case ST_WDT: return "watchdog recharge";
	case ST_TRAMP: return "appel du trampoline (MMU active)";
	case 0x40: return "trampoline : entree (MMU active)";
	case 0x50: return "trampoline : MMU/caches coupes";
	case 0x60: return "trampoline : copie terminee";
	case 0x70: return "trampoline : saut effectue (noyau ou charge)";
	case 0x80: return "charge de test : demarree (MMU coupee)";
	case 0x81: return "charge de test : clignotements termines";
	case 0x8d: return "charge de test : clignote sans fin";
	case 0x8e: return "charge de test : attend le watchdog";
	case 0x8f: return "charge de test : reset logiciel demande";
	}
	return "etape inconnue";
}

static const char *epd_name(unsigned int code)
{
	static const char * const n[16] = {
		"non faite",
		"OK, RUN confirme",
		"GPF2CON inattendu, rien touche",
		"ancien code v0.4 : HRDY, point inconnu",
		"RUN non confirme",
		"moteur d'affichage toujours occupe",
		"bus en plein cycle ou RST# bas, rien touche",
		"HRDY bas au repos, avant RUN_SYS",
		"HRDY bas en plein cycle, avant RUN_SYS",
		"HRDY bas juste avant RUN_SYS, non envoye",
		"HRDY bas pendant le cycle RUN_SYS",
		"HRDY ne remonte pas apres RUN_SYS",
		"HRDY bas en plein cycle, apres RUN_SYS",
		"HRDY perdu pendant l'attente du moteur",
		"gestion d'energie occupee, RUN_SYS non envoye",
		"OK, deja en RUN, RUN_SYS non envoye",
	};
	return n[code & 15];
}

static const char *epd_mode(unsigned int m)
{
	static const char * const n[4] = { "non init.", "RUN", "STANDBY", "SLEEP" };

	return n[m & 3];
}

static void show_crumb(struct seq_file *m, const char *what, u32 c0, u32 c1)
{
	unsigned int code = (c0 >> 8) & 0xf;

	seq_printf(m, "%s crumb0=%08x crumb1=%08x : %s\n", what, c0, c1, stage_name(c0));
	if ((c0 & 0xffff0000) != CRUMB_MAGIC || !code)
		return;
	seq_printf(m, "  EPD code %u : %s\n", code, epd_name(code));
	if (code == EPD_V04_RDY) {	/* ancien format : avant | apres */
		seq_printf(m, "  format v0.4 : SYS_STAT %04x -> %04x\n",
			   c1 >> 16, c1 & 0xffff);
		return;
	}
	if (c1 >> 16)
		seq_printf(m, "  SYS_STAT avant %04x (%s%s)", c1 >> 16,
			   epd_mode(c1 >> 26), c1 & (1 << 30) ? ", occupe" : "");
	else
		seq_printf(m, "  SYS_STAT avant non lu");
	if (c1 & 0x1000)
		seq_printf(m, ", apres %s%s", epd_mode(c1 >> 13),
			   c1 & 0x8000 ? ", occupe" : "");
	else
		seq_printf(m, ", apres non relu");
	seq_printf(m, ", attente HRDY %u ms%s\n", c1 & 0xfff,
		   code >= EPD_RDY_IN && code <= EPD_RDY_DSPE ?
		   " (delai depasse)" : " (la plus longue)");
}

static int crumb_show(struct seq_file *m, void *v)
{
	if (boot_crumb_valid)
		show_crumb(m, "chargement :", boot_crumb0, boot_crumb1);
	else
		seq_printf(m, "chargement : temoin non lu (crumb_phys=0)\n");
	if (io_crumb)
		show_crumb(m, "maintenant :", readl(io_crumb), readl(io_crumb + 4));
	if (boot_rst_valid)
		seq_printf(m, "RST_STAT au chargement : %08x\n", boot_rststat);
	return 0;
}

static int crumb_open(struct inode *inode, struct file *f)
{
	return single_open(f, crumb_show, NULL);
}

static ssize_t crumb_write(struct file *f, const char __user *buf,
			   size_t count, loff_t *ppos)
{
	char tmp[16];
	size_t len = min(count, sizeof(tmp) - 1);

	if (copy_from_user(tmp, buf, len))
		return -EFAULT;
	tmp[len] = 0;
	if (strncmp(tmp, "clear", 5))
		return -EINVAL;
	if (io_crumb) {
		writel(0, io_crumb);
		writel(0, io_crumb + 4);
	}
	return count;
}

static const struct file_operations crumb_fops = {
	.owner   = THIS_MODULE,
	.open    = crumb_open,
	.read    = seq_read,
	.llseek  = seq_lseek,
	.release = single_release,
	.write   = crumb_write,
};

/* ---------- status (aucun saut, aucun acces au bus EPD) ---------- */
static int status_show(struct seq_file *m, void *v)
{
	char why[320], sym[KSYM_SYMBOL_LEN];
	unsigned long lo, hi;
	int ok;

	mutex_lock(&e60_lock);
	ok = check_image(why, sizeof(why));
	if (!ok)
		ok = check_clock(why, sizeof(why));
	wdt_compute();
	build_final_cmdline();
	seq_printf(m, "e60boot %s (aucun saut n'est fait par cette lecture)\n", E60_VERSION);
	seq_printf(m, "machine_arch_type courant : %u   mach_type passe : %u\n",
		   __machine_arch_type, mach_type);
	seq_printf(m, "ram_base 0x%08lx ram_size 0x%08lx\n", ram_base, ram_size);
	seq_printf(m, "load_addr 0x%08lx  atag_addr 0x%08lx  initrd_addr 0x%08lx\n",
		   load_addr, atag_addr, initrd_addr);
	seq_printf(m, "kernel : %lu octets, %u pages, crc32 %08x\n",
		   kblob.size, kblob.npages, blob_crc32(&kblob));
	if (kblob.size >= 0x30)
		seq_printf(m, "  zImage magic 0x%08x debut 0x%08x fin 0x%08x\n",
			   blob_word(&kblob, 0x24), blob_word(&kblob, 0x28),
			   blob_word(&kblob, 0x2c));
	if (kblob.npages) {
		blob_phys_span(&kblob, &lo, &hi);
		seq_printf(m, "  pages sources phys 0x%08lx..0x%08lx\n", lo, hi);
	}
	seq_printf(m, "initrd : %lu octets, %u pages, crc32 %08x\n",
		   iblob.size, iblob.npages, blob_crc32(&iblob));
	seq_printf(m, "cmdline : \"%s\"\n", cmdline);
	seq_printf(m, "cmdline transmise : \"%s\"\n", final_cmdline);
	seq_printf(m, "use_shutdown %d  pass_rev_serial %d (system_rev 0x%x serial %08x%08x)\n",
		   use_shutdown, pass_rev_serial, system_rev,
		   system_serial_high, system_serial_low);
	seq_printf(m, "pages rejetees (zone destination) au total : %u\n", nreject_total);
	sprint_symbol(sym, (unsigned long)arm_pm_restart);
	seq_printf(m, "arm_pm_restart -> %s\n", sym);
	seq_printf(m, "&kernel_restart = %p\n", kernel_restart);
	if (io_sys)
		seq_printf(m, "horloges : ARMCLK %lu kHz (exige %u), PCLK %lu Hz, "
			   "CLKGATE_D10 %08x\n", armclk_khz(), need_clk_khz,
			   pclk_hz(), readl(io_sys + CLKGATE_D10));
	else
		seq_printf(m, "horloges : non lues, PCLK suppose %lu Hz\n", pclk_hz());
	if (io_wdt)
		seq_printf(m, "watchdog : WTCON=%08x WTDAT=%08x ; au saut : %s, "
			   "%u tics/s, compte %u = %u.%02u s ; cmdline 2e noyau : %s\n",
			   readl(io_wdt + WTCON), readl(io_wdt + WTDAT),
			   wdt_rescue ? "RESET arme" : "minuterie seule",
			   wdt_ticks_per_s, wdt_count_cfg,
			   wdt_ticks_per_s ? wdt_count_cfg / wdt_ticks_per_s : 0,
			   wdt_ticks_per_s ? (wdt_count_cfg % wdt_ticks_per_s) * 100 / wdt_ticks_per_s : 0,
			   wdt_cmdline_active() ? "tmr_atboot=1" : "non");
	else
		seq_printf(m, "watchdog : aucun (wdt_phys=0)\n");
	if (io_led)
		seq_printf(m, "LED : reg 0x%08lx = %08x (bit %d = %u)%s, %u tics par demi-periode\n",
			   led_phys, readl(io_led), led_bit,
			   (readl(io_led) >> led_bit) & 1,
			   led_usable() ? "" : " BROCHE PAS EN SORTIE : LED desactivee",
			   blink_ticks_cfg);
	if (io_gpio)
		seq_printf(m, "EPD : GPF2CON %08x (attendu 01111111) GPF2DAT %02x (HRDY=%u), epd_prep %d epd_run %d\n",
			   readl(io_gpio + GPF2CON), readl(io_gpio + GPF2DAT) & 0xff,
			   (readl(io_gpio + GPF2DAT) >> 7) & 1, epd_prep, epd_run);
	if (io_uart)
		seq_printf(m, "UART : UFCON %08x (FIFO %s), coupure avant le saut : %s\n",
			   readl(io_uart + UFCON),
			   readl(io_uart + UFCON) & 1 ? "active" : "coupee",
			   uart_unfifo ? "oui" : "NON");
	seq_printf(m, "quiesce 0x%x  l2_off %d  test_end %d test_blinks %d\n",
		   quiesce, l2_off, test_end, test_blinks);
	if (boot_crumb_valid)
		show_crumb(m, "temoin au chargement :", boot_crumb0, boot_crumb1);
	if (io_crumb)
		show_crumb(m, "temoin maintenant :", readl(io_crumb), readl(io_crumb + 4));
	if (boot_rst_valid)
		seq_printf(m, "RST_STAT au chargement : %08x\n", boot_rststat);
	seq_printf(m, "trampoline : %u octets, charge de test : %u octets\n",
		   (unsigned)(e60_tramp_end - e60_tramp_start),
		   (unsigned)(e60_payload_end - e60_payload_start));
	seq_printf(m, "dernier check : %s\n", last_check[0] ? last_check : "(aucun)");
	seq_printf(m, "verdict : %s%s\n", ok ? "REFUSE - " : "PRET - ", why);
	mutex_unlock(&e60_lock);
	return 0;
}

static int status_open(struct inode *inode, struct file *f)
{
	return single_open(f, status_show, NULL);
}

static const struct file_operations status_fops = {
	.owner   = THIS_MODULE,
	.open    = status_open,
	.read    = seq_read,
	.llseek  = seq_lseek,
	.release = single_release,
};

/* ---------- init / exit ---------- */
static void unmap_all(void)
{
	int i;

	unmap_reg(io_crumb); unmap_reg(io_led); unmap_reg(io_ledcon);
	unmap_reg(io_wdt); unmap_reg(io_sys); unmap_reg(io_gpio);
	unmap_reg(io_rststat); unmap_reg(io_otg); unmap_reg(io_uart);
	for (i = 0; i < 3; i++) {
		unmap_reg(io_vic[i]);
		unmap_reg(io_sdhci[i]);
	}
}

static void map_all(void)
{
	int i;

	io_crumb = map_reg(crumb_phys);
	io_led = map_reg(led_phys);
	io_ledcon = map_reg(led_con_phys);
	io_wdt = map_reg(wdt_phys);
	io_sys = map_reg(sys_phys);
	io_rststat = map_reg(rststat_phys);
	if (uart_type == 2)		/* UART Samsung seulement */
		io_uart = map_reg(uart_phys);
	if (epd_prep >= 0)
		io_gpio = map_reg(gpio_phys);
	if (sys_phys) {		/* blocs propres au S5PC100 */
		for (i = 0; i < 3; i++) {
			io_vic[i] = map_reg(vic_phys[i]);
			io_sdhci[i] = map_reg(sdhci_phys[i]);
		}
		io_otg = map_reg(OTG_PHYS);
	}
}

static void remove_entries(void)
{
	remove_proc_entry("kernel", e60_dir);
	remove_proc_entry("initrd", e60_dir);
	remove_proc_entry("cmdline", e60_dir);
	remove_proc_entry("status", e60_dir);
	remove_proc_entry("breadcrumb", e60_dir);
	remove_proc_entry("go", e60_dir);
	remove_proc_entry("e60boot", NULL);
}

static int __init e60boot_init(void)
{
	int ret;

	if (expect_kernel_restart &&
	    expect_kernel_restart != (unsigned long)kernel_restart) {
		printk(KERN_ERR "e60boot: kernel_restart est a %p, pas a 0x%08lx : "
		       "mauvais noyau ? refus\n", kernel_restart, expect_kernel_restart);
		return -EINVAL;
	}
	if (expect_mach && expect_mach != __machine_arch_type) {
		printk(KERN_ERR "e60boot: machine %u != attendu %lu : refus\n",
		       __machine_arch_type, expect_mach);
		return -EINVAL;
	}
	if (led_bit < 0 || led_bit > 31)
		return -EINVAL;
	ret = blob_init(&kblob);
	if (!ret)
		ret = blob_init(&iblob);
	if (ret)
		goto fail;

	map_all();
	if (io_crumb) {
		boot_crumb0 = readl(io_crumb);
		boot_crumb1 = readl(io_crumb + 4);
		boot_crumb_valid = 1;
	}
	if (io_rststat) {
		boot_rststat = readl(io_rststat);
		boot_rst_valid = 1;
	}
	wdt_compute();

	ret = -ENOMEM;
	e60_dir = proc_mkdir("e60boot", NULL);
	if (!e60_dir)
		goto fail_map;
	if (!proc_create_data("kernel", 0200, e60_dir, &blob_fops, &kblob) ||
	    !proc_create_data("initrd", 0200, e60_dir, &blob_fops, &iblob) ||
	    !proc_create("cmdline", 0600, e60_dir, &cmdline_fops) ||
	    !proc_create("status", 0400, e60_dir, &status_fops) ||
	    !proc_create("breadcrumb", 0600, e60_dir, &crumb_fops) ||
	    !proc_create("go", 0200, e60_dir, &go_fops))
		goto fail_proc;

	printk(KERN_INFO "e60boot %s: pret. machine %u, RAM 0x%08lx+0x%08lx, "
	       "zImage@0x%08lx ATAG@0x%08lx, shutdown=%d, wdt %s %ds\n",
	       E60_VERSION, mach_type, ram_base, ram_size, load_addr, atag_addr,
	       use_shutdown, io_wdt ? (wdt_rescue ? "reset" : "minuterie") : "absent",
	       wdt_timeout);
	if (boot_crumb_valid)
		printk(KERN_INFO "e60boot: temoin au chargement %08x %08x (%s), RST_STAT %08x\n",
		       boot_crumb0, boot_crumb1, stage_name(boot_crumb0), boot_rststat);
	return 0;

fail_proc:
	remove_entries();
fail_map:
	unmap_all();
fail:
	if (kblob.pages)
		vfree(kblob.pages);
	if (iblob.pages)
		vfree(iblob.pages);
	return ret;
}

static void __exit e60boot_exit(void)
{
	remove_entries();
	mutex_lock(&e60_lock);
	free_prepared();
	free_rejects();
	blob_free(&kblob);
	blob_free(&iblob);
	mutex_unlock(&e60_lock);
	unmap_all();
	vfree(kblob.pages);
	vfree(iblob.pages);
	printk(KERN_INFO "e60boot: decharge, memoire liberee\n");
}

module_init(e60boot_init);
module_exit(e60boot_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("E60_kernel");
MODULE_DESCRIPTION("Second boot (facon kexec) pour Samsung E60, Linux 2.6.29");
MODULE_VERSION(E60_VERSION);
