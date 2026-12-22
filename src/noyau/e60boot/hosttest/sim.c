/*
 * sim.c - simulation sur l'hote du bus Broadsheet (GPF0/1/2) et de l'UART0.
 * Compile src/e60boot_hw.h SANS modification (ou, avec -DV04, le code EPD de
 * la v0.4 : hosttest/v04_epd.inc).  Le temps n'avance que par udelay() et
 * 100 ns par acces registre.  GPL v2.
 * Ce modele traduit le pilote s3c_epd.c ; ce n'est PAS la specification du
 * controleur.
 */
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <errno.h>
typedef uint32_t u32; typedef uint16_t u16; typedef uint8_t u8;
#define NEVER (~0ULL)

static u8 regs[4096], uart[4096];
static u8 *io_gpio = regs, *io_uart = uart;
static int epd_run = 2, uart_unfifo = 1;
static unsigned long long now;		/* ns */

struct sc {
	const char *name; int want;
	u32 con, dat0; u16 stat;
	double rdy_at;			/* ms : HRDY monte a cet instant (-1 jamais) */
	double run_low;			/* ms HRDY bas apres RUN_SYS (-1 = toujours) */
	double run_pm;			/* ms bit 14 a 1 apres RUN_SYS */
	int run_ok;			/* RUN_SYS mene au mode RUN */
	double busy;			/* ms moteur occupe depuis t=0 (-1 toujours) */
	int drop;			/* > 0 : HRDY tombe au n-ieme cycle de commande ;
					 * < 0 : juste apres la n-ieme lecture */
	double drop_ms;			/* ... ou remonte apres drop_ms (0 = jamais) */
	int run;			/* epd_run */
	double pm0;			/* ms bit 14 a 1 depuis t=0 */
};
static struct sc *S;
static unsigned long long low_until, pm_until, busy_until;
static int dat, cmds, garbage, lastcmd, ndata, reg, nrun, writes, reads;
static u16 stat;

static unsigned long long ms(double v) { return v < 0 ? NEVER : (unsigned long long)(v * 1e6); }
static int hrdy(void) { return now >= low_until; }
static u16 regval(void)
{
	if (reg == 0x0a)
		return (stat & ~0x4000) | (now < pm_until ? 0x4000 : 0);
	if (reg == 0x338)
		return now < busy_until ? 9 : 0;
	garbage++; return 0xffff;
}
static void latch(int rs)
{
	u16 v = regs[0x104] << 8 | regs[0xe4];

	if (!rs) {
		lastcmd = v; ndata = 0;
		if (v == 2) {
			nrun++;
			if (S->run_ok) stat = (stat & ~0x0c00) | 0x0400;
			low_until = S->run_low < 0 ? NEVER : now + ms(S->run_low);
			pm_until = S->run_pm < 0 ? NEVER : low_until == NEVER ? NEVER : low_until + ms(S->run_pm);
		} else if (v != 0x10) { garbage++; printf("    COMMANDE PARASITE %04x\n", v); }
	} else {
		if (lastcmd != 0x10 || ndata++) { garbage++; printf("    DONNEE PARASITE %04x\n", v); }
		reg = v;
	}
}
static u32 readl(const u8 *a)
{
	now += 100;
	if (a >= uart && a < uart + 4096) {
		if (a - uart == 0x10) return now >= low_until ? 6 : 2;
		return uart[a - uart];
	}
	switch (a - regs) {
	case 0x120: return S->con;
	case 0x124: return dat | (hrdy() ? 0x80 : 0);
	case 0x0e4: return (dat & 9) == 0 ? regval() & 0xff : regs[0xe4];
	case 0x104: return (dat & 9) == 0 ? regval() >> 8 : regs[0x104];
	}
	return 0;
}
static void writel(u32 v, u8 *a)
{
	now += 100; writes++;
	if (a >= uart && a < uart + 4096) { uart[a - uart] = v; return; }
	if (a - regs != 0x124) { regs[a - regs] = v; return; }
	/* fin de cycle d'ecriture : WE# (ou CS#) remonte */
	if (!(dat & 5) && (v & 5)) {
		if ((v ^ dat) & 2) { garbage++; printf("    RS change en meme temps que WE#\n"); }
		latch(!!(dat & 2));
	}
	/* debut d'un cycle de commande */
	if ((dat & 7) == 4 && (v & 7) == 0) {
		cmds++;
		if (S->drop && cmds == S->drop)
			low_until = S->drop_ms ? now + ms(S->drop_ms) : NEVER;
	}
	/* fin de lecture : HRE# remonte */
	if (!(dat & 8) && (v & 8) && ++reads == -S->drop)
		low_until = NEVER;
	dat = v & 0x7f;
}
#define udelay(us) (now += (us) * 1000ULL)
#define mdelay(m) (now += (m) * 1000000ULL)

#ifdef V04
#define GPF0DAT 0xe4
#define GPF1DAT 0x104
#define GPF2CON 0x120
#define GPF2DAT 0x124
#define EPD_NONE 0
#define EPD_OK 1
#define EPD_BADCFG 2
#define EPD_RDY 3
#define EPD_NORUN 4
#define EPD_BUSY 5
#define ECMD_RUN_SYS 2
#define ECMD_RD_REG 0x10
#define EREG_SYS_STAT 0xa
#define EREG_DSPE_BUSY 0x338
static u32 epd_stat_before, epd_stat_after;
#include "v04_epd.inc"
static u32 epd_pack(void) { return epd_stat_before << 16 | (epd_stat_after & 0xffff); }
#else
static void crumb_set(u32 s) { (void)s; }
#include "../src/e60boot_hw.h"
#include <stdlib.h>
#include "crumb.inc"	/* show_crumb() et tables, extraits de src/e60boot.c */
#endif

#define N 0x01111111, 0x6e
static struct sc T[] = {
 /* nom                                      code con,dat  stat  rdy  low  pm ok busy drop dms run pm0 */
 { "pret, deja RUN, RUN_SYS immediat",         1, N, 0x0403,  0,   0,   0, 1,  0, 0, 0, 2, 0 },
 { "pret, STANDBY -> RUN",                     1, N, 0x0803,  0,  20,   5, 1,  0, 0, 0, 2, 0 },
 { "pret, SLEEP -> RUN",                       1, N, 0x0c00,  0, 200,  50, 1,  0, 0, 0, 2, 0 },
 { "ESSAI K6b : RUN, HRDY bas 15 ms",          1, N, 0x0403,  0,  15,   0, 1,  0, 0, 0, 2, 0 },
 { "lent : HRDY bas 250 ms apres RUN_SYS",     1, N, 0x0403,  0, 250,  50, 1,  0, 0, 0, 2, 0 },
 { "lent : HRDY bas 1500 ms apres RUN_SYS",    1, N, 0x0403,  0,1500, 100, 1,  0, 0, 0, 2, 0 },
 { "lent : HRDY bas 3900 ms apres RUN_SYS",    1, N, 0x0403,  0,3900,   0, 1,  0, 0, 0, 2, 0 },
 { "lent : HRDY bas 900 ms a l'entree",        1, N, 0x0403,900,  30,   0, 1,  0, 0, 0, 2, 0 },
 { "trame en cours 800 ms",                    1, N, 0x0403,  0,  30,   0, 1,800, 0, 0, 2, 0 },
 { "HRDY retombe 50 ms en plein cycle RUN_SYS",1, N, 0x0803,  0,   0,   0, 1,  0, 2,50, 2, 0 },
 { "GPF2CON inattendu",                        2, 0x11111111, 0x6e, 0x0403, 0, 0, 0, 1, 0, 0, 0, 2, 0 },
 { "bus en plein cycle (0x68)",                6, 0x01111111, 0x68, 0x0403, 0, 0, 0, 1, 0, 0, 0, 2, 0 },
 { "RST# bas",                                 6, 0x01111111, 0x2f, 0x0403, 0, 0, 0, 1, 0, 0, 0, 2, 0 },
 { "HRDY jamais pret a l'entree",              7, N, 0x0403, -1,   0,   0, 1,  0, 0, 0, 2, 0 },
 { "HRDY perdu dans la 1re lecture",           8, N, 0x0403,  0,   0,   0, 1,  0, 1, 0, 2, 0 },
 { "HRDY perdu dans le cycle RUN_SYS",        10, N, 0x0803,  0,   0,   0, 1,  0, 2, 0, 2, 0 },
 { "HRDY jamais remonte apres RUN_SYS",       11, N, 0x0403,  0,  -1,   0, 1,  0, 0, 0, 2, 0 },
 { "HRDY perdu a la relecture de SYS_STAT",   12, N, 0x0803,  0,   0,   0, 1,  0, 3, 0, 2, 0 },
 { "HRDY perdu en attendant le moteur",       13, N, 0x0803,  0,   0,   0, 1,  0, 4, 0, 2, 0 },
 { "RUN jamais confirme",                      4, N, 0x0803,  0,   0,   0, 0,  0, 0, 0, 2, 0 },
 { "bit 14 bloque apres RUN_SYS",              4, N, 0x0403,  0,   0,  -1, 1,  0, 0, 0, 2, 0 },
 { "moteur toujours occupe",                   5, N, 0x0403,  0,   0,   0, 1, -1, 0, 0, 2, 0 },
 { "bit 14 bloque avant RUN_SYS",             14, N, 0x0803,  0,   0,   0, 1,  0, 0, 0, 2, -1 },
 { "epd_run=1, deja RUN",                     15, N, 0x0403,  0,   0,   0, 1,  0, 0, 0, 1, 0 },
 { "epd_run=1, STANDBY",                       1, N, 0x0803,  0,  20,   0, 1,  0, 0, 0, 1, 0 },
 { "epd_run=0, STANDBY",                       4, N, 0x0803,  0,   0,   0, 1,  0, 0, 0, 0, 0 },
 { "HRDY perdu entre la lecture et RUN_SYS",    9, N, 0x0803,  0,   0,   0, 1,  0,-1, 0, 2, 0 },
 { "HRDY perdu au repos, relecture SYS_STAT",  11, N, 0x0803,  0,   0,  -1, 1,  0,-2, 0, 2, 0 },
 /* tous les delais cumules : coupe par EPD_T_TOTAL (8 s) */
 { "pire cumul : entree, bit 14, trame, HRDY", 11, N, 0x0403,1900,  -1,   0, 1, -1, 0, 0, 2, 2850 },
};

int main(void)
{
	unsigned int i; int bad = 0, code; double worst = 0;

	for (i = 0; i < sizeof(T) / sizeof(T[0]); i++) {
		int okc;

		S = &T[i]; now = 0; memset(regs, 0, sizeof(regs));
		regs[0xe4] = 0x54; regs[0x104] = 0x01;
		dat = S->dat0; stat = S->stat; epd_run = S->run;
		low_until = ms(S->rdy_at); pm_until = ms(S->pm0); busy_until = ms(S->busy);
		cmds = reads = garbage = nrun = writes = ndata = lastcmd = reg = 0;
		code = epd_prepare();
		okc = code == S->want;
		if (now / 1e9 > worst) worst = now / 1e9;
		if (garbage) okc = 0;
		if ((S->want == 2 || S->want == 6) ? writes != 0 : dat != 0x6e) okc = 0;
		if (now > 9000000000ULL) okc = 0;
		if (!okc) bad++;
		printf("%-6s %-45s code %2d (attendu %2d) INFORM7 %08x  %7.1f ms  RUN_SYS x%d  repos %s  parasites %d\n",
		       okc ? "OK" : "ECHEC", S->name, code, S->want, epd_pack(), now / 1e6, nrun,
		       dat == 0x6e ? "6e" : "intact/autre", garbage);
	}
#ifndef V04
	/* UART0 : FIFO active avec 5,6 ms a vider ; jamais vide ; deja coupee */
	S = &T[0]; memset(uart, 0, sizeof(uart));
	uart[8] = 0x51; now = 0; low_until = ms(5.6); uart_fifo_off();
	printf("UART FIFO active : UFCON %02x apres %.2f ms\n", uart[8], now / 1e6);
	if (uart[8] || now < ms(5.6) || now > ms(6)) bad++;
	uart[8] = 0x51; now = 0; low_until = NEVER; uart_fifo_off();
	printf("UART jamais vide : UFCON %02x apres %.2f ms (borne)\n", uart[8], now / 1e6);
	if (uart[8] || now > ms(60)) bad++;
	uart[8] = 0; now = 0; writes = 0; uart_fifo_off();
	printf("UART sans FIFO   : %d ecriture\n", writes);
	if (writes) bad++;
#endif
#ifndef V04
	{	/* decodage de /proc/e60boot/breadcrumb */
		static const u32 c[][2] = {
			{ 0xe60b038e, 0x04030000 }, { 0xe60b018e, 0x0403300f },
			{ 0xe60b0b8e, 0x04030fa0 }, { 0xe60b078e, 0x000007d0 },
			{ 0xe60b0470, 0x0403b000 }, { 0xe60b0031, 0 }, { 0x12345678, 0 },
		};
		for (i = 0; i < sizeof(c) / sizeof(c[0]); i++)
			show_crumb(NULL, "temoin", c[i][0], c[i][1]);
	}
#endif
	printf("pire duree : %.2f s ; %d echec(s)\n", worst, bad);
	return bad != 0;
}
