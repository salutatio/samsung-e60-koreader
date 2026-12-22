/*
 * e60boot_hw.h - sequences materielles de e60boot v0.5 (EPD Broadsheet,
 *                UART0), separees pour etre compilees telles quelles par le
 *                module ET par la simulation sur l'hote (hosttest/).
 *
 * Copyright (C) 2026  contributeurs E60_kernel
 * Licence : GPL v2 (comme le noyau Linux).
 *
 * Fournis par l'appelant : io_gpio, io_uart, epd_run, uart_unfifo, readl,
 * writel, udelay, crumb_set.
 */
#ifndef E60BOOT_HW_H
#define E60BOOT_HW_H

/* codes EPD (bits 11..8 du temoin, INFORM6).  Un code par point d'echec. */
#define EPD_NONE	0	/* preparation non faite */
#define EPD_OK		1	/* RUN_SYS envoye, RUN confirme, moteur libre */
#define EPD_BADCFG	2	/* GPF2CON inattendu : rien touche */
#define EPD_V04_RDY	3	/* RESERVE : code ambigu de la v0.4 (HRDY) */
#define EPD_NORUN	4	/* mode RUN non confirme dans le delai */
#define EPD_BUSY	5	/* moteur d'affichage toujours occupe */
#define EPD_BUS		6	/* bus en plein cycle ou RST# bas : rien touche */
#define EPD_RDY_IN	7	/* HRDY bas au repos, avant RUN_SYS */
#define EPD_RDY_IN_CYC	8	/* HRDY bas pendant un cycle, avant RUN_SYS */
#define EPD_RUN_IDLE	9	/* HRDY bas juste avant d'envoyer RUN_SYS */
#define EPD_RUN_CYC	10	/* HRDY bas pendant le cycle RUN_SYS */
#define EPD_RDY_OUT	11	/* HRDY ne remonte pas apres RUN_SYS */
#define EPD_RDY_OUT_CYC	12	/* HRDY bas en cycle, relecture de SYS_STAT */
#define EPD_RDY_DSPE	13	/* HRDY perdu pendant l'attente du moteur */
#define EPD_PMBUSY	14	/* gestion d'energie occupee : RUN_SYS non envoye */
#define EPD_OK_NOCMD	15	/* deja en RUN, RUN_SYS non envoye (epd_run<2) */

/* sous-etapes du temoin */
#define ST_EPD_CMD	0x32	/* RUN_SYS sur le point d'etre envoye */
#define ST_EPD_WAIT	0x33	/* apres RUN_SYS, attente HRDY/RUN/moteur */

/* registres GPIO (decalages) */
#define GPF0DAT		0x0e4
#define GPF1DAT		0x104
#define GPF2CON		0x120
#define GPF2DAT		0x124

/* commandes / registres Broadsheet (drivers/video/samsung/epd_define.h) */
#define ECMD_RUN_SYS	0x02
#define ECMD_RD_REG	0x10
#define EREG_SYS_STAT	0x000a
#define EREG_DSPE_BUSY	0x0338

/* GPF2DAT : 7 HRDY, 6 RST#, 5 CNF1, 4 IRQ, 3 HRE#, 2 WE#, 1 RS, 0 CS#
 * (dessin de s3c_epd.c:1136-1142).  Repos du pilote : 0x6e. */
#define BUS_IDLE	0x6e
#define BUS_QUIET	0x4c	/* RST#, HRE#, WE# tous hauts */

/* delais en us (attente active, IRQ coupees).  EPD_T_TOTAL borne TOUT. */
#define EPD_T_IN	2000000	/* fin d'une commande WAIT_DSPE_* du pilote */
#define EPD_T_CYCLE	1000000	/* HRDY pendant un cycle deja commence */
#define EPD_T_RUN	4000000	/* remise sous tension de la dalle ; <= 4095 ms */
#define EPD_T_PM	1000000
#define EPD_T_CONFIRM	2000000
#define EPD_T_DSPE	2000000	/* une mise a jour complete dure < 1 s */
#define EPD_T_TOTAL	8000000

#define EPD_E_IDLE	(-1)	/* rien n'a ete ecrit sur le bus */
#define EPD_E_CYCLE	(-2)	/* cycle commence, termine proprement */

static u32 epd_us;		/* temps nominal ecoule */
static u32 epd_hrdy_us;		/* attente HRDY : la plus longue, ou celle en echec */
static u32 epd_stat_before, epd_stat_after;
static int epd_after_valid;

static int epd_wait_rdy(u32 limit)
{
	u32 t = 0;

	for (;;) {
		if (readl(io_gpio + GPF2DAT) & 0x80) {
			if (t > epd_hrdy_us)
				epd_hrdy_us = t;
			return 0;
		}
		if (t >= limit || epd_us >= EPD_T_TOTAL) {
			epd_hrdy_us = t;
			return -1;
		}
		udelay(10);
		t += 10;
		epd_us += 10;
	}
}

static void epd_pause_ms(void)
{
	udelay(1000);
	epd_us += 1000;
}

/* Meme cycle que lcd_wrcmd() (s3c_epd.c:1132-1174), avec deux differences :
 *  - HRDY est d'abord attendu bus au repos (WE# haut) : un delai depasse a
 *    ce stade n'a RIEN ecrit ;
 *  - la commande est posee sur GPF0/GPF1 AVANT que WE# descende : si HRDY
 *    retombe en plein cycle, la remontee de WE# (obligatoire) presente la
 *    commande voulue et non le mot precedent (defaut de la v0.4).
 * WE# remonte toujours avant RS. */
static int epd_cmd(u16 cmd, u32 limit)
{
	int ret = 0;

	if (epd_wait_rdy(limit))
		return EPD_E_IDLE;
	writel((cmd >> 8) & 0xff, io_gpio + GPF1DAT);
	writel(cmd & 0xff, io_gpio + GPF0DAT);
	writel(0x6f, io_gpio + GPF2DAT);
	writel(0x6d, io_gpio + GPF2DAT);
	writel(0x6c, io_gpio + GPF2DAT);
	writel(0x68, io_gpio + GPF2DAT);
	udelay(1);
	if (epd_wait_rdy(EPD_T_CYCLE))
		ret = EPD_E_CYCLE;
	writel(0x6c, io_gpio + GPF2DAT);
	writel(BUS_IDLE, io_gpio + GPF2DAT);
	return ret;
}

static void epd_data(u16 d)
{
	writel(BUS_IDLE, io_gpio + GPF2DAT);
	writel(0x6a, io_gpio + GPF2DAT);
	udelay(1);
	writel((d >> 8) & 0xff, io_gpio + GPF1DAT);
	writel(d & 0xff, io_gpio + GPF0DAT);
	writel(BUS_IDLE, io_gpio + GPF2DAT);
}

static u16 epd_rd(void)
{
	u16 lo, hi;

	writel(BUS_IDLE, io_gpio + GPF2DAT);
	writel(0x66, io_gpio + GPF2DAT);
	udelay(1);
	lo = readl(io_gpio + GPF0DAT) & 0xff;
	hi = readl(io_gpio + GPF1DAT) & 0xff;
	writel(BUS_IDLE, io_gpio + GPF2DAT);
	return (hi << 8) | lo;
}

static int epd_read_reg(u16 ra, u32 *v, u32 limit)
{
	int ret = epd_cmd(ECMD_RD_REG, limit);

	if (ret)
		return ret;
	epd_data(ra);
	*v = epd_rd();
	return 0;
}

/* attend que (reg & mask) == val ; 0 = oui, 1 = delai depasse, < 0 = HRDY */
static int epd_poll(u16 reg, u32 mask, u32 val, u32 *v, u32 limit, u32 rdy)
{
	u32 start = epd_us;
	int ret;

	for (;;) {
		ret = epd_read_reg(reg, v, rdy);
		if (ret)
			return ret;
		if ((*v & mask) == val)
			return 0;
		if (epd_us - start >= limit || epd_us >= EPD_T_TOTAL)
			return 1;
		epd_pause_ms();
	}
}

/* Le pilote du 2e noyau (epson_init, s3c_epd.c:1402) suppose le Broadsheet
 * en RUN, comme le laisse le chargeur ; le 1er noyau le met en WEAK_SLEEP
 * 2 s apres une mise a jour (s3c_epd.c:687, 2857). */
static int epd_prepare(void)
{
	u32 st = 0, busy = 0;
	int ret, sent = 0;

	epd_us = epd_hrdy_us = 0;
	epd_stat_before = epd_stat_after = 0;
	epd_after_valid = 0;
	if (!io_gpio)
		return EPD_NONE;
	if (readl(io_gpio + GPF2CON) != 0x01111111)
		return EPD_BADCFG;
	if ((readl(io_gpio + GPF2DAT) & BUS_QUIET) != BUS_QUIET)
		return EPD_BUS;

	ret = epd_read_reg(EREG_SYS_STAT, &st, EPD_T_IN);
	if (ret)
		return ret == EPD_E_IDLE ? EPD_RDY_IN : EPD_RDY_IN_CYC;
	epd_stat_before = st;
	/* bit 14 = gestion d'energie occupee (s3c_epd.c:1522) */
	if (st & (1 << 14)) {
		ret = epd_poll(EREG_SYS_STAT, 1 << 14, 0, &st, EPD_T_PM, EPD_T_IN);
		if (ret < 0)
			return ret == EPD_E_IDLE ? EPD_RDY_IN : EPD_RDY_IN_CYC;
		if (ret)
			return EPD_PMBUSY;
	}
	/* bits 11:10 : 01 RUN, 10 STANDBY, 11 SLEEP (s3c_epd.c:1527-1541).
	 * En RUN une trame peut etre en cours : la laisser finir.  Un delai
	 * depasse n'arrete rien ici, il est rejuge apres RUN_SYS. */
	if (((st >> 10) & 3) == 1) {
		ret = epd_poll(EREG_DSPE_BUSY, 0x9, 0, &busy, EPD_T_DSPE, EPD_T_IN);
		if (ret < 0)
			return ret == EPD_E_IDLE ? EPD_RDY_IN : EPD_RDY_IN_CYC;
	}
	if (epd_run >= 2 || (epd_run == 1 && ((st >> 10) & 3) != 1)) {
		crumb_set(ST_EPD_CMD);
		ret = epd_cmd(ECMD_RUN_SYS, EPD_T_IN);
		if (ret)
			return ret == EPD_E_IDLE ? EPD_RUN_IDLE : EPD_RUN_CYC;
		sent = 1;
	}
	crumb_set(ST_EPD_WAIT);
	/* bit 14 = 0 et bits 11:10 = 01 */
	ret = epd_poll(EREG_SYS_STAT, 0x4c00, 0x0400, &st, EPD_T_CONFIRM, EPD_T_RUN);
	if (ret < 0)
		return ret == EPD_E_IDLE ? EPD_RDY_OUT : EPD_RDY_OUT_CYC;
	epd_stat_after = st;
	epd_after_valid = 1;
	if (ret)
		return EPD_NORUN;
	/* bit 0 = declenchement en cours, bit 3 = trame en cours */
	ret = epd_poll(EREG_DSPE_BUSY, 0x9, 0, &busy, EPD_T_DSPE, EPD_T_RUN);
	if (ret < 0)
		return EPD_RDY_DSPE;
	if (ret)
		return EPD_BUSY;
	return sent ? EPD_OK : EPD_OK_NOCMD;
}

/* INFORM7 (v0.5) :
 *  31:16 SYS_STAT avant (0000 = non lu)
 *  15    SYS_STAT apres, bit 14 (gestion d'energie occupee)
 *  14:13 SYS_STAT apres, bits 11:10 (01 RUN, 10 STANDBY, 11 SLEEP)
 *  12    1 = SYS_STAT apres a ete relu (sinon 15:13 = 0)
 *  11:0  attente HRDY en ms, arrondie au-dessus : celle qui a echoue pour
 *        les codes 7 a 13, la plus longue sinon */
static u32 epd_pack(void)
{
	u32 ms = (epd_hrdy_us + 999) / 1000;
	u32 v = (epd_stat_before & 0xffff) << 16;

	if (ms > 0xfff)
		ms = 0xfff;
	if (epd_after_valid)
		v |= 0x1000 | (((epd_stat_after >> 10) & 3) << 13) |
			(((epd_stat_after >> 14) & 1) << 15);
	return v | ms;
}

/* ---------- UART0 ----------
 * putc() du decompresseur (plat-s3c/include/plat/uncompress.h:64-85) boucle
 * sans fin si UFCON.FIFOMODE = 1 : fifo_max y vaut 0, car arch_detect_cpu()
 * est vide pour le S5PC100 (mach-s5pc100/include/mach/uncompress.h:22).  Le
 * chargeur laisse la FIFO coupee ; le 1er noyau l'active (s5pc100.c:95).  On
 * rend donc l'etat du chargeur, une fois les derniers octets partis. */
#define UTRSTAT		0x10
#define UFCON		0x08
static int uart_fifo_off(void)
{
	unsigned int t;

	if (!io_uart || !uart_unfifo)
		return 0;
	if (!(readl(io_uart + UFCON) & 1))
		return 0;
	/* bit 2 = emetteur vide ; 64 octets a 115200 bauds = 5,6 ms */
	for (t = 0; t < 5000 && !(readl(io_uart + UTRSTAT) & 4); t++)
		udelay(10);
	writel(0, io_uart + UFCON);
	return 1;
}
#endif
