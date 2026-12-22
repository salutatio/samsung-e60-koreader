/*
 * epdtest - petit outil de test pour l'ecran e-ink (pilote s3c_epd)
 * Cible : Samsung S5PC100 (Cortex-A8), Linux 2.6.29.4, ARM EABI
 * (CONFIG_AEABI=y, CONFIG_OABI_COMPAT non defini).
 * Aucune libc : appels systeme directs (svc #0, numero dans r7).
 * Appels systeme utilises : open, close, ioctl, mmap2, munmap, write, exit.
 */
typedef unsigned char      u8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef int                s32;
typedef unsigned long      ulong;

/* ---- numeros d'appels systeme ARM EABI ---- */
#define NR_exit    1
#define NR_write   4
#define NR_open    5
#define NR_close   6
#define NR_ioctl   54
#define NR_munmap  91
#define NR_mmap2   192

#define O_RDONLY   0
#define O_RDWR     2
#define PROT_READ  1
#define PROT_WRITE 2
#define MAP_SHARED 1

static long sys1(long n, long a) {
    register long r7 __asm__("r7") = n;
    register long r0 __asm__("r0") = a;
    __asm__ volatile("svc #0" : "+r"(r0) : "r"(r7) : "memory");
    return r0;
}
static long sys3(long n, long a, long b, long c) {
    register long r7 __asm__("r7") = n;
    register long r0 __asm__("r0") = a;
    register long r1 __asm__("r1") = b;
    register long r2 __asm__("r2") = c;
    __asm__ volatile("svc #0" : "+r"(r0) : "r"(r7), "r"(r1), "r"(r2) : "memory");
    return r0;
}
static long sys6(long n, long a, long b, long c, long d, long e, long f) {
    register long r7 __asm__("r7") = n;
    register long r0 __asm__("r0") = a;
    register long r1 __asm__("r1") = b;
    register long r2 __asm__("r2") = c;
    register long r3 __asm__("r3") = d;
    register long r4 __asm__("r4") = e;
    register long r5 __asm__("r5") = f;
    __asm__ volatile("svc #0" : "+r"(r0)
                     : "r"(r7), "r"(r1), "r"(r2), "r"(r3), "r"(r4), "r"(r5)
                     : "memory");
    return r0;
}

static __attribute__((noreturn)) void sys_exit(int code) {
    for (;;) sys1(NR_exit, code);
}
static long sys_write(int fd, const void *b, ulong n) { return sys3(NR_write, fd, (long)b, (long)n); }
static long sys_open(const char *p, int fl)           { return sys3(NR_open, (long)p, fl, 0); }
static long sys_close(int fd)                          { return sys1(NR_close, fd); }
static long sys_ioctl(int fd, ulong req, void *arg)    { return sys3(NR_ioctl, fd, (long)req, (long)arg); }
static long sys_munmap(void *a, ulong len)             { return sys3(NR_munmap, (long)a, (long)len, 0); }
static long sys_mmap2(ulong len, int prot, int flags, int fd)
{ return sys6(NR_mmap2, 0, (long)len, prot, flags, fd, 0); }

static int is_err(long r) { return (ulong)r >= (ulong)-4095; }

/* gcc peut emettre des appels a memset/memcpy meme en freestanding */
void *memset(void *d, int c, ulong n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, ulong n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }

/* ---- sortie texte (pas de division : evite libgcc) ---- */
static ulong slen(const char *s) { ulong n = 0; while (s[n]) n++; return n; }
static void puts1(const char *s) { sys_write(1, s, slen(s)); }
static void putu(u32 v) {
    static const u32 p10[] = {1000000000u,100000000u,10000000u,1000000u,100000u,
                              10000u,1000u,100u,10u,1u};
    char buf[12]; int n = 0, started = 0, i;
    for (i = 0; i < 10; i++) {
        char d = '0';
        while (v >= p10[i]) { v -= p10[i]; d++; }
        if (d != '0' || started || i == 9) { buf[n++] = d; started = 1; }
    }
    sys_write(1, buf, n);
}
static void puti(long v) { if (v < 0) { puts1("-"); putu((u32)(-v)); } else putu((u32)v); }
static void puthex(u32 v) {
    char b[10]; int i; b[0] = '0'; b[1] = 'x';
    for (i = 0; i < 8; i++) { u32 d = (v >> (28 - 4 * i)) & 15; b[2 + i] = (char)(d < 10 ? '0' + d : 'a' + d - 10); }
    sys_write(1, b, 10);
}
static void kv(const char *k, u32 v) { puts1("  "); puts1(k); puts1(" = "); putu(v); puts1("\n"); }

static const char *errname(long e) {
    switch (e) {
    case 1: return "EPERM";  case 2: return "ENOENT"; case 5: return "EIO";
    case 6: return "ENXIO";  case 9: return "EBADF";  case 12: return "ENOMEM";
    case 13: return "EACCES"; case 14: return "EFAULT"; case 16: return "EBUSY";
    case 19: return "ENODEV"; case 22: return "EINVAL"; case 25: return "ENOTTY";
    case 38: return "ENOSYS"; default: return "?";
    }
}
static void report(const char *what, long r) {
    puts1(what); puts1(" -> retour "); puti(r);
    if (is_err(r)) { puts1(" (erreur errno="); puti(-r); puts1(" "); puts1(errname(-r)); puts1(")"); }
    puts1("\n");
}

/* ---- structures framebuffer (linux/fb.h, 32 bits) ---- */
struct fb_bitfield { u32 offset, length, msb_right; };
struct fb_var_screeninfo {
    u32 xres, yres, xres_virtual, yres_virtual, xoffset, yoffset;
    u32 bits_per_pixel, grayscale;
    struct fb_bitfield red, green, blue, transp;
    u32 nonstd, activate, height, width, accel_flags;
    u32 pixclock, left_margin, right_margin, upper_margin, lower_margin;
    u32 hsync_len, vsync_len, sync, vmode, rotate;
    u32 reserved[5];
};
struct fb_fix_screeninfo {
    char id[16];
    ulong smem_start;
    u32 smem_len, type, type_aux, visual;
    u16 xpanstep, ypanstep, ywrapstep;
    u32 line_length;
    ulong mmio_start;
    u32 mmio_len, accel;
    u16 reserved[3];
};
_Static_assert(sizeof(struct fb_var_screeninfo) == 160, "taille fb_var");
_Static_assert(sizeof(struct fb_fix_screeninfo) == 68, "taille fb_fix");
_Static_assert(__builtin_offsetof(struct fb_fix_screeninfo, line_length) == 44, "fix.line_length");

#define FBIOGET_VSCREENINFO 0x4600
#define FBIOGET_FSCREENINFO 0x4602

/* ---- structure EPD (pilote s3c_epd) ---- */
enum upd_type { eFULL, ePART, ePART_SMOOTH, ePART_FASTEST, ePART_CLEAR };
struct epd_control_data {
    u16 x, y, data_x, data_y, dfmt, width, height;
    u8 erase_flag, buf_index, async_mtd, overlap_check, update_only;
    enum upd_type type;
};
#define OFF(m) __builtin_offsetof(struct epd_control_data, m)
_Static_assert(sizeof(enum upd_type) == 4, "enum 4 octets (-fno-short-enums)");
_Static_assert(sizeof(struct epd_control_data) == 24, "taille epd_control_data");
_Static_assert(OFF(dfmt) == 8, "dfmt");
_Static_assert(OFF(width) == 10, "width");
_Static_assert(OFF(height) == 12, "height");
_Static_assert(OFF(erase_flag) == 14, "erase_flag");
_Static_assert(OFF(update_only) == 18, "update_only");
_Static_assert(OFF(type) == 20, "type");

#define FBIO_EPD_LD_UPD_ONE_GO 0x4004405aUL

static const char FB[] = "/dev/fb0";

static void usage(void) {
    puts1("epdtest - test de l'ecran e-ink (/dev/fb0, pilote s3c_epd)\n"
          "Usage :\n"
          "  epdtest aide        affiche cette aide\n"
          "  epdtest info        lecture seule : affiche les infos du framebuffer\n"
          "  epdtest mire        dessine 16 bandes de gris puis rafraichit l'ecran (eFULL)\n"
          "  epdtest rafraichir  rafraichit l'ecran avec le contenu actuel (eFULL)\n");
}

static int streq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }

static int get_info(int fd, struct fb_var_screeninfo *v, struct fb_fix_screeninfo *f) {
    long r;
    memset(v, 0, sizeof *v); memset(f, 0, sizeof *f);
    r = sys_ioctl(fd, FBIOGET_VSCREENINFO, v); report("ioctl FBIOGET_VSCREENINFO", r);
    if (is_err(r)) return -1;
    r = sys_ioctl(fd, FBIOGET_FSCREENINFO, f); report("ioctl FBIOGET_FSCREENINFO", r);
    if (is_err(r)) return -1;
    return 0;
}

static void print_info(const struct fb_var_screeninfo *v, const struct fb_fix_screeninfo *f) {
    char id[17]; int i;
    puts1("vscreeninfo :\n");
    kv("xres", v->xres); kv("yres", v->yres);
    kv("xres_virtual", v->xres_virtual); kv("yres_virtual", v->yres_virtual);
    kv("bits_per_pixel", v->bits_per_pixel); kv("grayscale", v->grayscale);
    for (i = 0; i < 16; i++) id[i] = (f->id[i] >= 32 && f->id[i] < 127) ? f->id[i] : (f->id[i] ? '.' : 0);
    id[16] = 0;
    puts1("fscreeninfo :\n");
    puts1("  id = \""); puts1(id); puts1("\"\n");
    kv("smem_len", f->smem_len); kv("line_length", f->line_length);
    kv("type", f->type); kv("visual", f->visual);
}

static int check_geom(const struct fb_var_screeninfo *v, const struct fb_fix_screeninfo *f) {
    if (!((v->xres == 600 && v->yres == 800) || (v->xres == 800 && v->yres == 600))) {
        puts1("REFUS : resolution inattendue (attendu 600x800 ou 800x600)\n"); return -1;
    }
    if (v->bits_per_pixel != 4) { puts1("REFUS : bits_per_pixel != 4\n"); return -1; }
    if (f->line_length == 0 || (unsigned long long)f->line_length * v->yres > f->smem_len) {
        puts1("REFUS : line_length*yres > smem_len (debordement)\n"); return -1;
    }
    if (f->line_length * 2 < v->xres) { puts1("REFUS : line_length trop petit pour 4 bpp\n"); return -1; }
    return 0;
}

static long epd_update(int fd, const struct fb_var_screeninfo *v) {
    struct epd_control_data d;
    long r;
    memset(&d, 0, sizeof d);
    d.x = 0; d.y = 0; d.data_x = 0; d.data_y = 0; d.dfmt = 2;
    d.width = (u16)v->xres; d.height = (u16)v->yres;
    d.erase_flag = 1; d.buf_index = 0; d.async_mtd = 0; d.overlap_check = 0; d.update_only = 0;
    d.type = eFULL;
    puts1("ioctl FBIO_EPD_LD_UPD_ONE_GO ("); puthex(FBIO_EPD_LD_UPD_ONE_GO);
    puts1(") x=0 y=0 dfmt=2 w="); putu(d.width); puts1(" h="); putu(d.height);
    puts1(" erase=1 type=eFULL\n");
    r = sys_ioctl(fd, FBIO_EPD_LD_UPD_ONE_GO, &d);
    report("ioctl FBIO_EPD_LD_UPD_ONE_GO", r);
    return r;
}

static int cmd_info(void) {
    struct fb_var_screeninfo v; struct fb_fix_screeninfo f;
    long fd; int rc;
    puts1("open "); puts1(FB); puts1(" (lecture seule)\n");
    fd = sys_open(FB, O_RDONLY); report("open", fd);
    if (is_err(fd)) { puts1("ERREUR : impossible d'ouvrir /dev/fb0\n"); return 1; }
    rc = get_info((int)fd, &v, &f);
    if (rc == 0) print_info(&v, &f);
    report("close", sys_close((int)fd));
    return rc ? 1 : 0;
}

static int cmd_draw(int draw) {
    struct fb_var_screeninfo v; struct fb_fix_screeninfo f;
    long fd, m, r; int rc = 1;
    puts1("open "); puts1(FB); puts1(" (lecture/ecriture)\n");
    fd = sys_open(FB, O_RDWR); report("open", fd);
    if (is_err(fd)) { puts1("ERREUR : impossible d'ouvrir /dev/fb0\n"); return 1; }
    if (get_info((int)fd, &v, &f) != 0) goto out_close;
    print_info(&v, &f);
    if (check_geom(&v, &f) != 0) goto out_close;
    if (draw) {
        u32 band, rows_per_band = v.yres / 16, row;
        u8 *fbp;
        puts1("mmap2 smem_len="); putu(f.smem_len); puts1("\n");
        m = sys_mmap2(f.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, (int)fd);
        report("mmap2", m);
        if (is_err(m)) goto out_close;
        fbp = (u8 *)m;
        puts1("dessin de 16 bandes de gris ("); putu(rows_per_band); puts1(" lignes chacune)\n");
        for (row = 0; row < v.yres; row++) {
            u8 *line = fbp + row * f.line_length;
            u32 i;
            band = 0;
            { u32 acc = rows_per_band; while (row >= acc && band < 15) { band++; acc += rows_per_band; } }
            for (i = 0; i < f.line_length; i++) line[i] = (u8)((band << 4) | band);
        }
        puts1("dessin termine\n");
        r = epd_update((int)fd, &v);
        report("munmap", sys_munmap(fbp, f.smem_len));
        rc = is_err(r) ? 1 : 0;
    } else {
        r = epd_update((int)fd, &v);
        rc = is_err(r) ? 1 : 0;
    }
out_close:
    report("close", sys_close((int)fd));
    return rc;
}

int c_main(long *sp) {
    int argc = (int)sp[0];
    char **argv = (char **)(sp + 1);
    if (argc < 2 || streq(argv[1], "aide")) { usage(); return 0; }
    if (streq(argv[1], "info")) return cmd_info();
    if (streq(argv[1], "mire")) return cmd_draw(1);
    if (streq(argv[1], "rafraichir")) return cmd_draw(0);
    puts1("commande inconnue : "); puts1(argv[1]); puts1("\n");
    usage();
    return 2;
}

void c_start(long *sp) __attribute__((noreturn, used));
void c_start(long *sp) { sys_exit(c_main(sp)); }

__asm__(
    ".text\n"
    ".global _start\n"
    ".type _start,%function\n"
    "_start:\n"
    "  mov r0, sp\n"
    "  bic sp, sp, #7\n"
    "  mov fp, #0\n"
    "  mov lr, #0\n"
    "  bl c_start\n"
    "  b .\n"
);
