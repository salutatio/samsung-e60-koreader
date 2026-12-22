/*
 * menu_e60 - menu de demarrage "KOReader, Samsung ou Notes" pour Samsung E60 (pilote s3c_epd)
 * Cible : S5PC100 (Cortex-A8), Linux 2.6.29.4, ARM EABI. Aucune libc (comme epdtest) :
 * appels systeme directs. Police bitmap 4 bits integree (font_data.h, DejaVu Sans Bold).
 *
 * Usage :
 *   menu_e60 menu [secondes]        dessine le menu, rafraichissement complet, puis attend
 *                                   un APPUI (valeur 1) sur /dev/input/event0 :
 *                                     code 11 (Page suivante) -> sortie 10 (KOReader)
 *                                     code 19 (Page precedente) -> sortie 20 (Samsung)
 *                                     delai ecoule (defaut 10 s) -> sortie 30 (Samsung)
 *   menu_e60 menu secondes notes    comme ci-dessus, avec un troisieme choix :
 *                                     code 10 (Entree, centre du pave) -> sortie 40 (Notes)
 *                                   Sans le mot "notes", l'ecran et les touches sont exactement
 *                                   ceux de la version a deux choix (ancien menu_demarrage.sh) ;
 *                                   l'ancien menu_e60 ignore ce mot et n'affiche que deux choix.
 *   menu_e60 message "ligne" [...]  ecran blanc + lignes centrees, rafraichissement complet
 *   menu_e60 effacer                ecran blanc, rafraichissement complet
 *   menu_e60 aide
 * Codes d'erreur : 1 usage, 2 ecran (/dev/fb0) inutilisable, 3 touches (event0) illisibles.
 * Le peripherique d'entree n'est ouvert qu'APRES le rafraichissement : les touches appuyees
 * avant l'affichage du menu sont ignorees (evdev ne livre que les evenements posterieurs a
 * l'ouverture ; on vide quand meme ce qui serait deja en attente).
 *
 * Tests sur PC uniquement (jamais sur la liseuse) : variables d'environnement
 *   MENU_E60_FB_FICHIER=chemin   ecrit l'image (240000 octets, format fb0) dans un fichier
 *                                ordinaire, sans ioctl ;
 *   MENU_E60_EVENT=chemin        lit les evenements dans ce fichier/FIFO au lieu d'event0.
 *
 * REGLE : ne jamais lancer ce programme pendant que MainApp tourne (affichage concurrent
 * = liseuse figee, constate). C'est le script menu_demarrage.sh qui le garantit.
 */
typedef unsigned char  u8;
typedef unsigned short u16;
typedef unsigned int   u32;
typedef int            s32;
typedef unsigned long  ulong;

#define NR_exit          1
#define NR_read          3
#define NR_write         4
#define NR_open          5
#define NR_close         6
#define NR_ioctl         54
#define NR_munmap        91
#define NR_poll          168
#define NR_mmap2         192
#define NR_clock_gettime 263

#define O_RDONLY   0
#define O_WRONLY   1
#define O_RDWR     2
#define O_CREAT    0100
#define O_TRUNC    01000
#define O_NONBLOCK 04000
#define PROT_READ  1
#define PROT_WRITE 2
#define MAP_SHARED 1
#define EAGAIN     11
#define EINTR      4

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
static __attribute__((noreturn)) void sys_exit(int code) { for (;;) sys1(NR_exit, code); }
static long sys_read(int fd, void *b, ulong n)        { return sys3(NR_read, fd, (long)b, (long)n); }
static long sys_write(int fd, const void *b, ulong n) { return sys3(NR_write, fd, (long)b, (long)n); }
static long sys_open(const char *p, int fl, int mode) { return sys3(NR_open, (long)p, fl, mode); }
static long sys_close(int fd)                          { return sys1(NR_close, fd); }
static long sys_ioctl(int fd, ulong req, void *arg)    { return sys3(NR_ioctl, fd, (long)req, (long)arg); }
static long sys_munmap(void *a, ulong len)             { return sys3(NR_munmap, (long)a, (long)len, 0); }
static long sys_mmap2(ulong len, int prot, int flags, int fd)
{ return sys6(NR_mmap2, 0, (long)len, prot, flags, fd, 0); }
struct pollfd { int fd; short events, revents; };
#define POLLIN   1
#define POLLERR  8
#define POLLHUP  16
#define POLLNVAL 32
static long sys_poll(struct pollfd *p, ulong n, int ms) { return sys3(NR_poll, (long)p, (long)n, ms); }
struct timespec { long tv_sec, tv_nsec; };
static long sys_clock_gettime(int clk, struct timespec *t) { return sys3(NR_clock_gettime, clk, (long)t, 0); }
static int is_err(long r) { return (ulong)r >= (ulong)-4095; }

void *memset(void *d, int c, ulong n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, ulong n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }

/* libgcc (__aeabi_idiv0) reference raise() : jamais appele (pas de division par zero) */
int raise(int sig);
int raise(int sig) { (void)sig; return 0; }

static ulong slen(const char *s) { ulong n = 0; while (s[n]) n++; return n; }
static void say(const char *s) { sys_write(2, s, slen(s)); }
static void sayn(long v) {
    char b[12]; int n = 12, neg = v < 0; ulong u = neg ? (ulong)-v : (ulong)v;
    do { b[--n] = (char)('0' + u % 10); u /= 10; } while (u && n > 1);
    if (neg) b[--n] = '-';
    sys_write(2, b + n, (ulong)(12 - n));
}
static int streq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }
static const char *getenv_(char **envp, const char *k) {
    ulong n = slen(k);
    for (; envp && *envp; envp++) {
        const char *e = *envp; ulong i = 0;
        while (i < n && e[i] == k[i]) i++;
        if (i == n && e[n] == '=') return e + n + 1;
    }
    return 0;
}

/* ---- framebuffer ---- */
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
#define FBIOGET_VSCREENINFO 0x4600
#define FBIOGET_FSCREENINFO 0x4602

enum upd_type { eFULL, ePART, ePART_SMOOTH, ePART_FASTEST, ePART_CLEAR };
struct epd_control_data {
    u16 x, y, data_x, data_y, dfmt, width, height;
    u8 erase_flag, buf_index, async_mtd, overlap_check, update_only;
    enum upd_type type;
};
_Static_assert(sizeof(struct epd_control_data) == 24, "taille epd_control_data");
_Static_assert(__builtin_offsetof(struct epd_control_data, type) == 20, "type");
#define FBIO_EPD_LD_UPD_ONE_GO 0x4004405aUL

#define W  600
#define H  800
#define LL 300
#define FBSIZE (LL * H)

/* image construite en memoire (0x0 = noir, 0xF = blanc, x pair = quartet haut) */
static u8 img[FBSIZE];

static void px(int x, int y, int v) {
    u8 *p;
    if (x < 0 || y < 0 || x >= W || y >= H) return;
    p = img + y * LL + (x >> 1);
    if (x & 1) *p = (u8)((*p & 0xF0) | v);
    else       *p = (u8)((*p & 0x0F) | (v << 4));
}
static int getpx(int x, int y) {
    u8 b = img[y * LL + (x >> 1)];
    return (x & 1) ? (b & 15) : (b >> 4);
}
static void rect(int x0, int y0, int x1, int y1, int v) { /* bornes incluses */
    int x, y;
    for (y = y0; y <= y1; y++) for (x = x0; x <= x1; x++) px(x, y, v);
}
static void frame(int x0, int y0, int x1, int y1, int t, int v) {
    rect(x0, y0, x1, y0 + t - 1, v); rect(x0, y1 - t + 1, x1, y1, v);
    rect(x0, y0, x0 + t - 1, y1, v); rect(x1 - t + 1, y0, x1, y1, v);
}

/* ---- texte ---- */
#include "font_data.h"

/* decode UTF-8 -> Latin-1 (caracteres hors Latin-1 remplaces par '?') */
static int next_ch(const u8 **ps) {
    const u8 *s = *ps; int c = *s;
    if (!c) return 0;
    if (c < 0x80) { *ps = s + 1; return c; }
    if ((c & 0xE0) == 0xC0 && (s[1] & 0xC0) == 0x80) {
        int v = ((c & 0x1F) << 6) | (s[1] & 0x3F);
        *ps = s + 2; return v < 256 ? v : '?';
    }
    s++; while ((*s & 0xC0) == 0x80) s++;
    *ps = s; return '?';
}
static int text_w(const struct font *f, const char *t) {
    const u8 *s = (const u8 *)t; int c, w = 0;
    while ((c = next_ch(&s))) w += f->g[c].adv ? f->g[c].adv : f->g['?'].adv;
    return w;
}
/* y = haut de la ligne ; blanc = 1 : texte blanc (sur fond noir), sinon noir */
static void text(const struct font *f, int x, int y, const char *t, int blanc) {
    const u8 *s = (const u8 *)t; int c;
    while ((c = next_ch(&s))) {
        const struct glyph *g = &f->g[c];
        int i, j, k;
        if (!g->adv) g = &f->g['?'];
        k = 0;
        for (j = 0; j < g->h; j++)
            for (i = 0; i < g->w; i++, k++) {
                u8 b = f->bits[g->off + (k >> 1)];
                int a = (k & 1) ? (b & 15) : (b >> 4);
                int X = x + g->bx + i, Y = y + g->by + j, old;
                if (!a || X < 0 || Y < 0 || X >= W || Y >= H) continue;
                old = getpx(X, Y);
                if (blanc) { if (a > old) px(X, Y, a); }
                else       { if (15 - a < old) px(X, Y, 15 - a); }
            }
        x += g->adv;
    }
}
/* centre horizontalement dans [x0,x1] ; reduit la police si trop large */
static const struct font *fit(const char *t, int largeur, const struct font *f) {
    if (f == &font_grand && text_w(f, t) > largeur) f = &font_moyen;
    if (f == &font_moyen && text_w(f, t) > largeur) f = &font_petit;
    return f;
}
static void ctext(const struct font *f, int x0, int x1, int y, const char *t, int blanc) {
    int w;
    f = fit(t, x1 - x0, f);
    w = text_w(f, t);
    text(f, x0 + ((x1 - x0 - w) >> 1), y, t, blanc);
}

/* ---- sortie vers l'ecran (ou fichier de test) ---- */
static char **g_envp;

static int show(void) {
    const char *fichier = getenv_(g_envp, "MENU_E60_FB_FICHIER");
    struct fb_var_screeninfo v; struct fb_fix_screeninfo f;
    struct epd_control_data d;
    long fd, m, r;
    if (fichier && *fichier) {
        fd = sys_open(fichier, O_WRONLY | O_CREAT | O_TRUNC, 0644);
        if (is_err(fd)) { say("menu_e60: fichier de test impossible a ouvrir\n"); return 2; }
        r = sys_write((int)fd, img, FBSIZE);
        sys_close((int)fd);
        if (r != FBSIZE) { say("menu_e60: ecriture du fichier de test incomplete\n"); return 2; }
        say("menu_e60: image ecrite dans le fichier de test\n");
        return 0;
    }
    fd = sys_open("/dev/fb0", O_RDWR, 0);
    if (is_err(fd)) { say("menu_e60: ouverture /dev/fb0 impossible, errno "); sayn(-fd); say("\n"); return 2; }
    memset(&v, 0, sizeof v); memset(&f, 0, sizeof f);
    if (is_err(sys_ioctl((int)fd, FBIOGET_VSCREENINFO, &v)) ||
        is_err(sys_ioctl((int)fd, FBIOGET_FSCREENINFO, &f))) {
        say("menu_e60: ioctl FBIOGET_*SCREENINFO en echec\n"); sys_close((int)fd); return 2;
    }
    if (v.xres != W || v.yres != H || v.bits_per_pixel != 4 || f.line_length != LL || f.smem_len < FBSIZE) {
        say("menu_e60: geometrie inattendue (attendu 600x800 4bpp ligne 300), refus\n");
        sys_close((int)fd); return 2;
    }
    m = sys_mmap2(f.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, (int)fd);
    if (is_err(m)) { say("menu_e60: mmap2 en echec\n"); sys_close((int)fd); return 2; }
    memcpy((void *)m, img, FBSIZE);
    memset(&d, 0, sizeof d);
    d.dfmt = 2; d.width = W; d.height = H; d.erase_flag = 1; d.type = eFULL;
    r = sys_ioctl((int)fd, FBIO_EPD_LD_UPD_ONE_GO, &d);
    sys_munmap((void *)m, f.smem_len);
    sys_close((int)fd);
    if (is_err(r)) { say("menu_e60: ioctl FBIO_EPD_LD_UPD_ONE_GO en echec, errno "); sayn(-r); say("\n"); return 2; }
    say("menu_e60: ecran rafraichi (eFULL)\n");
    return 0;
}

/* ---- dessins ---- */
/* un choix : cadre plein (texte blanc) ou contour (texte noir) ; dy = position des 3 lignes */
static void choix(int y0, int y1, int plein, const int dy[3], const char *nom, const char *bouton, const char *detail) {
    if (plein) rect(40, y0, 559, y1, 0);
    else frame(40, y0, 559, y1, 6, 0);
    ctext(&font_grand, 40, 559, y0 + dy[0], nom, plein);
    ctext(&font_moyen, 50, 549, y0 + dy[1], bouton, plein);
    ctext(&font_petit, 50, 549, y0 + dy[2], detail, plein);
}

static void dessin_menu(int secondes, int notes) {
    static const int dy2[3] = { 26, 96, 138 }, dy3[3] = { 8, 66, 102 };
    char pied[64]; const char *a = "Samsung automatiquement dans "; int n = 0, i;
    memset(img, 0xFF, FBSIZE);
    ctext(&font_grand, 20, 580, 40, "Démarrage", 0);
    ctext(&font_moyen, 20, 580, 104, "Quel logiciel lancer ?", 0);
    rect(40, 160, 559, 163, 0);

    if (notes) {
        choix(178, 320, 1, dy3, "KOReader", "bouton  Page suivante", "(Next)");
        choix(334, 476, 0, dy3, "Samsung", "bouton  Page précédente", "(Prev)");
        choix(490, 632, 0, dy3, "Notes", "bouton  Entrée", "(centre du pavé, clavier ouvert)");
    } else {
        choix(200, 380, 1, dy2, "KOReader", "bouton  Page suivante", "(Next)");
        choix(420, 600, 0, dy2, "Samsung", "bouton  Page précédente", "(Prev)");
    }

    /* pied : delai */
    for (i = 0; a[i]; i++) pied[n++] = a[i];
    if (secondes >= 100) pied[n++] = (char)('0' + secondes / 100);
    if (secondes >= 10) pied[n++] = (char)('0' + (secondes / 10) % 10);
    pied[n++] = (char)('0' + secondes % 10);
    pied[n++] = ' '; pied[n++] = 's'; pied[n] = 0;
    ctext(&font_moyen, 20, 580, 650, pied, 0);
    ctext(&font_petit, 20, 580, 712, "Pour ne plus afficher ce menu :", 0);
    ctext(&font_petit, 20, 580, 748, "créer le fichier E60/MENU_OFF", 0);
}

static void dessin_message(int argc, char **argv) {
    int i, n = argc, y;
    memset(img, 0xFF, FBSIZE);
    if (n > 8) n = 8;
    y = 400 - n * 35;
    for (i = 0; i < n; i++) { ctext(i == 0 ? &font_grand : &font_moyen, 20, 580, y, argv[i], 0); y += (i == 0) ? 80 : 56; }
}

/* ---- attente d'une touche ---- */
struct input_event { long sec, usec; u16 type, code; s32 value; };
_Static_assert(sizeof(struct input_event) == 16, "input_event 16 octets");
#define EV_KEY 1
#define K_NEXT 11
#define K_PREV 19
#define K_ENTREE 10     /* releve sur la liseuse (docs/boutons.md) */

static long now_ms(int *ok) {
    struct timespec t;
    if (is_err(sys_clock_gettime(1 /* CLOCK_MONOTONIC */, &t))) { *ok = 0; return 0; }
    *ok = 1;
    return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

static int attendre(int secondes, int notes) {
    const char *dev = getenv_(g_envp, "MENU_E60_EVENT");
    struct input_event ev[8];
    struct pollfd p;
    long fd, r, debut, reste = (long)secondes * 1000;
    int ok, i, n;
    if (!dev || !*dev) dev = "/dev/input/event0";
    fd = sys_open(dev, O_RDONLY | O_NONBLOCK, 0);
    if (is_err(fd)) { say("menu_e60: ouverture des touches impossible, errno "); sayn(-fd); say("\n"); return 3; }
    /* vider ce qui serait deja en attente (touches anterieures a l'affichage) */
    for (n = 0; n < 64; n++) {
        r = sys_read((int)fd, ev, sizeof ev);
        if (r <= 0) break;
    }
    debut = now_ms(&ok);
    for (;;) {
        long ecoule;
        if (ok) { long t = now_ms(&ok); ecoule = t - debut; if (!ok) ecoule = 0; }
        else ecoule = (long)secondes * 1000 - reste;
        if (ecoule >= (long)secondes * 1000 || ecoule < 0) break;
        p.fd = (int)fd; p.events = POLLIN; p.revents = 0;
        {
            long tranche = (long)secondes * 1000 - ecoule;
            if (tranche > 250) tranche = 250;
            r = sys_poll(&p, 1, (int)tranche);
            if (!ok) reste -= tranche;
        }
        if (r == -EINTR) continue;
        if (is_err(r)) { say("menu_e60: poll en echec\n"); sys_close((int)fd); return 3; }
        if (r == 0) continue;
        if (p.revents & (POLLERR | POLLNVAL)) { say("menu_e60: erreur sur le peripherique de touches\n"); sys_close((int)fd); return 3; }
        if (!(p.revents & POLLIN)) { sys_poll(0, 0, 100); continue; } /* POLLHUP seul (tests FIFO) */
        r = sys_read((int)fd, ev, sizeof ev);
        if (r == -EAGAIN || r == -EINTR) continue;
        if (is_err(r)) { say("menu_e60: lecture des touches en echec\n"); sys_close((int)fd); return 3; }
        if (r == 0) { sys_poll(0, 0, 100); continue; } /* fin de fichier (tests) */
        n = (int)(r / (long)sizeof(struct input_event));
        for (i = 0; i < n; i++) {
            if (ev[i].type != EV_KEY || ev[i].value != 1) continue;
            say("menu_e60: touche "); sayn(ev[i].code); say("\n");
            if (ev[i].code == K_NEXT) { sys_close((int)fd); return 10; }
            if (ev[i].code == K_PREV) { sys_close((int)fd); return 20; }
            if (notes && ev[i].code == K_ENTREE) { sys_close((int)fd); return 40; }
        }
    }
    sys_close((int)fd);
    say("menu_e60: delai ecoule\n");
    return 30;
}

static int atoi_(const char *s) { int v = 0; while (*s >= '0' && *s <= '9') { v = v * 10 + (*s - '0'); if (v > 600) return 600; s++; } return v; }

static void usage(void) {
    say("usage : menu_e60 menu [secondes [notes]] | message \"ligne\" [...] | effacer | aide\n"
        "  menu : sortie 10 = Page suivante (KOReader), 20 = Page precedente (Samsung),\n"
        "         40 = Entree (Notes, seulement avec le mot notes),\n"
        "         30 = delai ecoule ; 2 = ecran inutilisable ; 3 = touches illisibles\n");
}

int c_main(long *sp) {
    int argc = (int)sp[0];
    char **argv = (char **)(sp + 1);
    g_envp = argv + argc + 1;
    if (argc < 2 || streq(argv[1], "aide")) { usage(); return argc < 2 ? 1 : 0; }
    if (streq(argv[1], "menu")) {
        int s = argc > 2 ? atoi_(argv[2]) : 10, rc;
        int notes = argc > 3 && streq(argv[3], "notes");
        if (s < 1) s = 10;
        dessin_menu(s, notes);
        rc = show();
        if (rc) return rc;
        return attendre(s, notes);
    }
    if (streq(argv[1], "message")) { dessin_message(argc - 2, argv + 2); return show(); }
    if (streq(argv[1], "effacer")) { memset(img, 0xFF, FBSIZE); return show(); }
    usage();
    return 1;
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
