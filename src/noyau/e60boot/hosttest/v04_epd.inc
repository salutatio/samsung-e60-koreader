/* ---------- bus Broadsheet (copie bornee de s3c_epd.c:1132-1244) ---------- */
static int epd_wait_rdy(unsigned long us)
{
	while (us--) {
		if (readl(io_gpio + GPF2DAT) & 0x80)
			return 0;
		udelay(1);
	}
	return -ETIMEDOUT;
}

static int epd_cmd(u16 cmd)
{
	writel(0x6f, io_gpio + GPF2DAT);
	writel(0x6d, io_gpio + GPF2DAT);
	writel(0x6c, io_gpio + GPF2DAT);
	writel(0x68, io_gpio + GPF2DAT);
	udelay(1);
	if (epd_wait_rdy(200000)) {
		writel(0x6e, io_gpio + GPF2DAT);
		return -ETIMEDOUT;
	}
	writel((cmd >> 8) & 0xff, io_gpio + GPF1DAT);
	writel(cmd & 0xff, io_gpio + GPF0DAT);
	writel(0x6c, io_gpio + GPF2DAT);
	writel(0x6e, io_gpio + GPF2DAT);
	return 0;
}

static void epd_data(u16 d)
{
	writel(0x6e, io_gpio + GPF2DAT);
	writel(0x6a, io_gpio + GPF2DAT);
	udelay(1);
	writel((d >> 8) & 0xff, io_gpio + GPF1DAT);
	writel(d & 0xff, io_gpio + GPF0DAT);
	writel(0x6e, io_gpio + GPF2DAT);
}

static u16 epd_rd(void)
{
	u16 lo, hi;

	writel(0x6e, io_gpio + GPF2DAT);
	writel(0x66, io_gpio + GPF2DAT);
	udelay(1);
	lo = readl(io_gpio + GPF0DAT) & 0xff;
	hi = readl(io_gpio + GPF1DAT) & 0xff;
	writel(0x6e, io_gpio + GPF2DAT);
	return (hi << 8) | lo;
}

static int epd_read_reg(u16 ra, u16 *v)
{
	if (epd_cmd(ECMD_RD_REG))
		return -ETIMEDOUT;
	epd_data(ra);
	*v = epd_rd();
	return 0;
}

/* Le pilote du 2e noyau (epson_init, s3c_epd.c:1402-1421 et
 * flash_init_2nd_half, s3c_epd.c:1340-1363) suppose que le chargeur a
 * initialise le Broadsheet et l'a laisse en mode RUN ; il attend ensuite
 * des bits du moteur d'affichage SANS jamais ceder le processeur
 * (wait_for_bit, s3c_epd.c:1246).  Le 1er noyau, lui, met le Broadsheet
 * en WEAK_SLEEP 2 s apres chaque mise a jour (epd_pm_timer, s3c_epd.c:
 * 687-700 et 2857-2859).  On le remet donc en RUN, comme le fait le pilote
 * avant chaque mise a jour (pm_from_weak_sleep -> ECMD_RUN_SYS). */
static int epd_prepare(void)
{
	u16 st = 0, busy = 0;
	unsigned int i;

	epd_stat_before = epd_stat_after = 0;
	if (!io_gpio)
		return EPD_NONE;
	if (readl(io_gpio + GPF2CON) != 0x01111111)
		return EPD_BADCFG;
	if (epd_wait_rdy(200000))
		return EPD_RDY;
	/* diagnostic seulement : bits 11:10 = 01 RUN, 10 STANDBY, 11 SLEEP */
	if (epd_read_reg(EREG_SYS_STAT, &st))
		st = 0xdead;
	epd_stat_before = st;
	if (epd_wait_rdy(200000) || epd_cmd(ECMD_RUN_SYS))
		return EPD_RDY;
	/* bit 14 = gestion d'energie occupee, bits 11:10 = 01 (RUN) */
	for (i = 0; i < 500; i++) {
		if (epd_wait_rdy(10000) || epd_read_reg(EREG_SYS_STAT, &st))
			return EPD_RDY;
		if (!(st & (1 << 14)) && ((st >> 10) & 3) == 1)
			break;
		mdelay(1);
	}
	epd_stat_after = st;
	if (i == 500)
		return EPD_NORUN;
	/* bit0 = declenchement en cours, bit3 = trame en cours */
	for (i = 0; i < 2000; i++) {
		if (epd_read_reg(EREG_DSPE_BUSY, &busy))
			return EPD_RDY;
		if (!(busy & 0x9))
			break;
		mdelay(1);
	}
	epd_stat_after = (busy << 16) | st;
	if (i == 2000)
		return EPD_BUSY;
	return EPD_OK;
}
