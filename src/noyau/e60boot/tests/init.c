/*
 * init.c - /init minimal (sans libc) pour tester e60boot.ko v0.5 dans QEMU.
 * Deux scenarios (cmdline) :
 *   e60mode=chain (defaut) : 4 sauts noyau enchaines (generations 1..5),
 *     verification du temoin (crumb0=e60b0070) et de la LED (SYS_LED)
 *     laisses par le saut precedent, l2_off=1 en generation 3 ;
 *   e60mode=test e60sd=0|1 : saut vers la charge utile de test, qui ecrit
 *     sur la PL011 puis demande un reset (QEMU -no-reboot s'arrete).
 * GPL v2.  Pas de busybox : la glibc statique moderne exige un noyau
 * >= 3.2 ("FATAL: kernel too old"), d'ou ce init autonome a appels
 * systeme directs (EABI : svc 0, numero dans r7).
 *
 * Generation N (lue dans /proc/cmdline : e60gen=N) :
 *   - affiche banniere + /proc/uptime
 *   - si N > MAXGEN : "E60TEST: PASS", puis arret
 *   - sinon : insmod /e60boot.ko (params QEMU), charge /zImage,
 *     fabrique un initrd cpio (init, e60boot.ko, zImage), ecrit la
 *     cmdline "... e60gen=N+1", lit status, "check", puis GO.
 *   N impair : use_shutdown=1 (kernel_restart), N pair : saut direct.
 */
#define MAXGEN 4
#define GO_MAGIC "JE-CONFIRME-BOOT-E60"
#define TEST_MAGIC "JE-CONFIRME-TEST-LED"
#define QP "mach_type=1897 ram_base=0x70000000 ram_size=0x08000000 load_addr=0x70008000 atag_addr=0x70000100 wdt_phys=0 sys_phys=0 gpio_phys=0 epd_prep=0 quiesce=0 led_phys=0x10000008 led_con_phys=0 crumb_phys=0x10000028 rststat_phys=0 rst_phys=0x10000040 rst_val=0x104 rst_unlock_phys=0x10000020 rst_unlock_val=0xa05f uart_phys=0x10009000 uart_type=1 "

typedef unsigned long size_t;

static long sc(long n, long a, long b, long c, long d, long e)
{
	register long r0 asm("r0") = a;
	register long r1 asm("r1") = b;
	register long r2 asm("r2") = c;
	register long r3 asm("r3") = d;
	register long r4 asm("r4") = e;
	register long r7 asm("r7") = n;
	asm volatile("svc 0" : "+r"(r0) : "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r7) : "memory");
	return r0;
}
#define SYS_exit 1
#define SYS_read 3
#define SYS_write 4
#define SYS_open 5
#define SYS_close 6
#define SYS_mkdir 39
#define SYS_mount 21
#define SYS_reboot 88
#define SYS_init_module 128
#define SYS_delete_module 129
#define SYS_nanosleep 162
#define O_RDONLY 0
#define O_WRONLY 1

static size_t slen(const char *s) { size_t n = 0; while (s[n]) n++; return n; }
static void out(const char *s) { sc(SYS_write, 1, (long)s, slen(s), 0, 0); }
static void outn(unsigned long v)
{
	char b[12]; int i = 11; b[i] = 0;
	do { b[--i] = '0' + v % 10; v /= 10; } while (v);
	out(b + i);
}
static int contains(const char *h, const char *n)
{
	const char *a, *b;
	for (; *h; h++) {
		for (a = h, b = n; *a && *b && *a == *b; a++, b++)
			;
		if (!*b)
			return 1;
	}
	return 0;
}
static void hex8(char *p, unsigned long v)
{
	int i;
	for (i = 7; i >= 0; i--) { p[i] = "0123456789ABCDEF"[v & 15]; v >>= 4; }
}

static char kbuf[2 << 20];
static char mbuf[256 << 10];
static char ibuf[256 << 10];
static char tmp[4096];

static long readfile(const char *path, char *buf, long max)
{
	long fd = sc(SYS_open, (long)path, O_RDONLY, 0, 0, 0), n, tot = 0;
	if (fd < 0) return fd;
	while ((n = sc(SYS_read, fd, (long)buf + tot, max - tot, 0, 0)) > 0) tot += n;
	sc(SYS_close, fd, 0, 0, 0, 0);
	return tot;
}

static void catfile(const char *path)
{
	long n = readfile(path, tmp, sizeof(tmp) - 1);
	if (n < 0) { out("  (lecture impossible) "); out(path); out("\n"); return; }
	tmp[n] = 0; out(tmp);
}

static long fd_write_all(long fd, const char *b, long n)
{
	long done = 0, r;
	while (done < n) {
		r = sc(SYS_write, fd, (long)b + done, n - done > 65536 ? 65536 : n - done, 0, 0);
		if (r <= 0) return r;
		done += r;
	}
	return done;
}

static long writestr(const char *path, const char *s)
{
	long fd = sc(SYS_open, (long)path, O_WRONLY, 0, 0, 0), r;
	if (fd < 0) return fd;
	r = sc(SYS_write, fd, (long)s, slen(s), 0, 0);
	sc(SYS_close, fd, 0, 0, 0, 0);
	return r;
}

static void put_blob(const char *path, const char *b, long n)
{
	long fd = sc(SYS_open, (long)path, O_WRONLY, 0, 0, 0);
	if (fd < 0) return;
	fd_write_all(fd, b, n);
	sc(SYS_close, fd, 0, 0, 0, 0);
}

/* cpio "newc" en flux */
static long cpio_ino = 1;
static long cpio_entry(long fd, const char *name, unsigned long mode, const char *data, long size)
{
	char h[112]; static const char zero[4];
	long ns = slen(name) + 1, i;
	unsigned long f[13];
	f[0] = cpio_ino++; f[1] = mode; f[2] = 0; f[3] = 0; f[4] = 1; f[5] = 0;
	f[6] = size; f[7] = 0; f[8] = 0; f[9] = 0; f[10] = 0; f[11] = ns; f[12] = 0;
	h[0]='0';h[1]='7';h[2]='0';h[3]='7';h[4]='0';h[5]='1';
	for (i = 0; i < 13; i++) hex8(h + 6 + 8 * i, f[i]);
	if (fd_write_all(fd, h, 110) != 110) return -1;
	if (fd_write_all(fd, name, ns) != ns) return -1;
	if ((110 + ns) & 3) fd_write_all(fd, zero, 4 - ((110 + ns) & 3));
	if (size && fd_write_all(fd, data, size) != size) return -1;
	if (size & 3) fd_write_all(fd, zero, 4 - (size & 3));
	return 0;
}

static void halt(void)
{
	struct { long s, ns; } t = { 1, 0 };
	sc(SYS_nanosleep, (long)&t, 0, 0, 0, 0);
	/* pas de reboot(HALT) : init sortirait -> panic */
	for (;;) sc(SYS_nanosleep, (long)&t, 0, 0, 0, 0);
}

static void fail(const char *what, long r)
{
	out("E60TEST: ECHEC "); out(what); out(" (");
	if (r < 0) { out("-"); outn(-r); } else outn(r);
	out(")\n");
	halt();
}

void cstart(void)
{
	long gen = 1, r, ks, ms, is, fd;
	char *p, cl[256], *q;
	int use_sd, testmode = 0;

	sc(SYS_mkdir, (long)"/proc", 0555, 0, 0, 0);
	sc(SYS_mount, (long)"proc", (long)"/proc", (long)"proc", 0, 0);

	r = readfile("/proc/cmdline", tmp, sizeof(tmp) - 1);
	if (r > 0) {
		tmp[r] = 0;
		for (p = tmp; *p; p++)
			if (p[0]=='e'&&p[1]=='6'&&p[2]=='0'&&p[3]=='g'&&p[4]=='e'&&p[5]=='n'&&p[6]=='=') {
				gen = 0; p += 7;
				while (*p >= '0' && *p <= '9') gen = gen * 10 + (*p++ - '0');
				break;
			}
	}
	if (r > 0) {
		for (p = tmp; *p; p++) {
			if (p[0]=='e'&&p[1]=='6'&&p[2]=='0'&&p[3]=='m'&&p[4]=='o'&&p[5]=='d'&&p[6]=='e'&&p[7]=='='&&p[8]=='t')
				testmode |= 1;
			if (p[0]=='e'&&p[1]=='6'&&p[2]=='0'&&p[3]=='s'&&p[4]=='d'&&p[5]=='=')
				testmode |= (p[6] == '1') ? 2 : 0;
		}
	}
	out("\n==== E60TEST: generation "); outn(gen); out(" : /init demarre ====\n");
	out("E60TEST: /proc/cmdline = "); catfile("/proc/cmdline");
	out("E60TEST: /proc/uptime  = "); catfile("/proc/uptime");
	out("E60TEST: /proc/version = "); catfile("/proc/version");

	if (gen > MAXGEN) {
		out("E60TEST: PASS - "); outn(MAXGEN); out(" sauts e60boot reussis, generation ");
		outn(gen); out(" atteinte\n");
		halt();
	}
	use_sd = gen & 1;
	if (testmode) {
		use_sd = (testmode & 2) ? 1 : 0;
		testmode = 1;
	}

	ms = readfile("/e60boot.ko", mbuf, sizeof(mbuf));
	if (ms <= 0) fail("lecture /e60boot.ko", ms);
	r = sc(SYS_init_module, (long)mbuf, ms, (long)(testmode ?
		(use_sd ? QP "initrd_addr=0x71000000 use_shutdown=1" : QP "initrd_addr=0x71000000 use_shutdown=0") :
		gen == 3 ? QP "initrd_addr=0x71000000 use_shutdown=1 l2_off=1" :
		use_sd ? QP "initrd_addr=0x71000000 use_shutdown=1" :
		QP "initrd_addr=0x77000000 use_shutdown=0"),
		0, 0);
	if (r < 0) fail("init_module", r);
	out("E60TEST: insmod e60boot.ko OK (use_shutdown="); outn(use_sd); out(")\n");
	out("E60TEST: --- breadcrumb ---\n"); catfile("/proc/e60boot/breadcrumb");
	if (!testmode && gen >= 2) {
		readfile("/proc/e60boot/breadcrumb", tmp, sizeof(tmp) - 1);
		if (!contains(tmp, "chargement : crumb0=e60b0070"))
			fail("temoin du saut precedent absent", 0);
		out("E60TEST: temoin du saut precedent = e60b0070 (saut effectue) OK\n");
		r = readfile("/proc/e60boot/status", tmp, sizeof(tmp) - 1);
		if (r > 0) tmp[r] = 0;
		if (!contains(tmp, "(bit 0 = 1)"))
			fail("LED (SYS_LED bit 0) pas allumee par le saut precedent", 0);
		out("E60TEST: LED allumee par le trampoline (SYS_LED bit 0 = 1) OK\n");
	}
	/* bug v0.3 : le nombre d'octets renvoye doit etre celui ecrit */
	r = writestr("/proc/e60boot/cmdline", "console=ttyAMA0 essai\n");
	if (r != 22) fail("cmdline : ecriture courte", r);
	r = readfile("/proc/e60boot/cmdline", tmp, sizeof(tmp) - 1);
	if (r != 22) fail("cmdline relue", r);
	r = writestr("/proc/e60boot/go", "check-test\n");
	if (r != 11) fail("check-test : ecriture courte ou refus", r);
	out("E60TEST: nombres d'octets ecrits corrects (cmdline 22, check-test 11) OK\n");
	if (testmode) {
		out("E60TEST: --- status ---\n"); catfile("/proc/e60boot/status");
		r = writestr("/proc/e60boot/go", "JE-CONFIRME-TEST-LEX\n");
		if (r != -1) fail("chaine de test incorrecte acceptee", r);
		out("E60TEST: GO TEST (use_shutdown="); outn(use_sd); out(")\n");
		r = writestr("/proc/e60boot/go", TEST_MAGIC "\n");
		fail("go test est revenu", r);
	}

	ks = readfile("/zImage", kbuf, sizeof(kbuf));
	if (ks <= 0) fail("lecture /zImage", ks);
	is = readfile("/init", ibuf, sizeof(ibuf));
	if (is <= 0) fail("lecture /init", is);

	if (gen == 1) {
		/* --- tests de securite (generation 1 seulement) --- */
		writestr("/proc/e60boot/cmdline", "console=ttyAMA0\n");
		put_blob("/proc/e60boot/kernel", ibuf, is);	/* pas un zImage */
		r = writestr("/proc/e60boot/go", "check\n");
		out("E60TEST: SECU image non-zImage : check -> ");
		if (r < 0) { out("refuse (-"); outn(-r); out(") OK\n"); } else fail("non-zImage accepte", r);
		put_blob("/proc/e60boot/kernel", kbuf, 100000);	/* zImage tronque */
		r = writestr("/proc/e60boot/go", "check\n");
		out("E60TEST: SECU zImage tronque : check -> ");
		if (r < 0) { out("refuse (-"); outn(-r); out(") OK\n"); } else fail("zImage tronque accepte", r);
		catfile("/proc/e60boot/status");
		put_blob("/proc/e60boot/kernel", kbuf, ks);
		writestr("/proc/e60boot/cmdline", "\n");		/* cmdline vide */
		r = writestr("/proc/e60boot/go", "check\n");
		out("E60TEST: SECU cmdline vide : check -> ");
		if (r < 0) { out("refuse (-"); outn(-r); out(") OK\n"); } else fail("cmdline vide acceptee", r);
		r = writestr("/proc/e60boot/go", GO_MAGIC "\n");
		out("E60TEST: SECU GO avec cmdline vide -> ");
		if (r < 0) { out("refuse (-"); outn(-r); out(") OK\n"); } else fail("GO sans cmdline", r);
		/* rmmod avec image chargee : tout doit etre libere */
		r = sc(SYS_delete_module, (long)"e60boot", 04000 /* O_NONBLOCK */, 0, 0, 0);
		out("E60TEST: rmmod avec image chargee -> ");
		if (r < 0) fail("rmmod", r);
		out("OK\n");
		r = sc(SYS_init_module, (long)mbuf, ms, (long)
			QP "initrd_addr=0x71000000 use_shutdown=1", 0, 0);
		if (r < 0) fail("re-insmod", r);
		out("E60TEST: re-insmod OK, debut du test reel\n");
	}

	fd = sc(SYS_open, (long)"/proc/e60boot/kernel", O_WRONLY, 0, 0, 0);
	if (fd < 0) fail("open kernel", fd);
	if ((r = fd_write_all(fd, kbuf, ks)) != ks) fail("ecriture kernel", r);
	sc(SYS_close, fd, 0, 0, 0, 0);

	fd = sc(SYS_open, (long)"/proc/e60boot/initrd", O_WRONLY, 0, 0, 0);
	if (fd < 0) fail("open initrd", fd);
	cpio_ino = 1;
	if (cpio_entry(fd, "init", 0100755, ibuf, is) ||
	    cpio_entry(fd, "e60boot.ko", 0100644, mbuf, ms) ||
	    cpio_entry(fd, "zImage", 0100644, kbuf, ks) ||
	    cpio_entry(fd, "TRAILER!!!", 0, 0, 0))
		fail("ecriture initrd", -1);
	sc(SYS_close, fd, 0, 0, 0, 0);

	q = cl;
	for (p = "console=ttyAMA0 mem=128M rdinit=/init e60gen="; *p; ) *q++ = *p++;
	{ char b[12]; int i = 11; long v = gen + 1; b[i] = 0;
	  do { b[--i] = '0' + v % 10; v /= 10; } while (v);
	  for (p = b + i; *p; ) *q++ = *p++; }
	*q++ = '\n'; *q = 0;
	if ((r = writestr("/proc/e60boot/cmdline", cl)) < 0) fail("cmdline", r);

	out("E60TEST: --- status ---\n"); catfile("/proc/e60boot/status");
	r = writestr("/proc/e60boot/go", "check\n");
	out("E60TEST: check -> "); outn(r < 0 ? 0 : r); out(r < 0 ? " ERREUR\n" : " octets acceptes\n");
	if (r != 6) fail("check", r);
	r = writestr("/proc/e60boot/go", "mauvaise-chaine\n");
	out("E60TEST: go avec mauvaise chaine -> ");
	if (r < 0) { out("refuse (-"); outn(-r); out(") OK\n"); } else fail("mauvaise chaine acceptee", r);
	out("E60TEST: --- status apres check ---\n"); catfile("/proc/e60boot/status");
	out("E60TEST: GO !\n");
	r = writestr("/proc/e60boot/go", GO_MAGIC "\n");
	fail("go est revenu", r);
}

asm(".text\n.global _start\n_start:\n\tbl cstart\n1:\tb 1b\n");
