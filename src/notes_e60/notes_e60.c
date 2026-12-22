/*
 * notes_e60 - ecriture manuscrite et dessin au stylet pour Samsung E60 (pilote s3c_epd)
 * Cible : S5PC100 (Cortex-A8), Linux 2.6.29.4, ARM EABI. Aucune libc : appels systeme directs
 * (comme menu_e60 et tsp2ev). Lance par lancer_notes.sh, jamais directement.
 *
 * Entrees : FIFO de tsp2ev (evenements ABS_X/ABS_Y/ABS_PRESSURE/SYN, et BTN_TOOL_RUBBER si
 *           tsp2ev --gomme), boutons /dev/input/event0.
 * Sortie  : /dev/fb0 (600x800, 4 bits/pixel, 0 = noir, F = blanc, x pair = quartet haut).
 * Pages   : DOSSIER/page-NNNN.traits (vectoriel, texte) et DOSSIER/page-NNNN.png (gris 4 bits).
 *
 * AFFICHAGE (references : drivers/video/samsung/s3c_epd.c, noyau GPL de Samsung)
 *  - L'ioctl FBIO_EPD_LD_UPD_ONE_GO charge le rectangle dans le controleur puis lance la mise a
 *    jour. Synchrone, il dort 250 ms (ePART_SMOOTH) ou 750 ms (ePART, eFULL) puis attend la
 *    fin de l'onde. Avec ePART_FASTEST + async_mtd = 1, il rend la main des que la commande est
 *    acceptee ; plusieurs mises a jour se recouvrent alors dans le controleur.
 *  - ePART_SMOOTH et ePART_FASTEST utilisent l'onde DU, qui ne sait aller que vers le noir ou
 *    le blanc : tout est donc dessine en noir et blanc purs (pas de gris d'anticrenelage).
 *    Consequence utile : pendant l'ecriture un pixel ne va que du blanc vers le noir, une mise
 *    a jour ne contredit donc jamais celle encore en cours.
 *  - Gomme et annulation peuvent contredire une mise a jour en cours. Comme la commande
 *    compare TOUTE l'image, un pixel manque est corrige par la suivante : une passe de
 *    rattrapage est faite apres un court repos du stylet.
 *  - eFULL synchrone vide les files du stylet (reset_tsp_buffers) : reserve aux changements de
 *    page et a la demande. tsp2ev continue de remplir la FIFO pendant l'attente.
 *  - Le pilote lit l'image a l'adresse du DERNIER mmap de /dev/fb0, tous processus confondus :
 *    un seul mmap ici, et aucun autre programme d'affichage en meme temps.
 *
 * REGLE : ne jamais dessiner pendant que MainApp tourne (liseuse figee, constate). Le lanceur
 * le garantit ; le programme le reverifie au demarrage et refuse (code 5).
 *
 * Codes de sortie : 0 quitter (ou SIGTERM), 1 usage, 2 ecran, 3 stylet (FIFO), 4 derniere page
 * non enregistree, 5 MainApp tourne.
 *
 * Tests sur PC uniquement (jamais sur la liseuse), variables d'environnement :
 *   NOTES_E60_FB=f       fichier de 240000 octets au lieu de /dev/fb0, ioctl simules
 *   NOTES_E60_PANNEAU=f  ce que montrerait l'ecran : seules les zones rafraichies y sont copiees
 *   NOTES_E60_IOCTLS=f   journal des ioctl simules (t_ms type async x y w h)
 *   NOTES_E60_SIM_LENT=1 simule aussi les durees de blocage
 *   NOTES_E60_EVENT=f    boutons
 */
typedef unsigned char      u8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef int                s32;
typedef unsigned long      ulong;
typedef unsigned long long u64;

#define NR_exit          1
#define NR_fork          2
#define NR_read          3
#define NR_write         4
#define NR_open          5
#define NR_close         6
#define NR_unlink        10
#define NR_rename        38
#define NR_mkdir         39
#define NR_ioctl         54
#define NR_gettimeofday  78
#define NR_wait4         114
#define NR_fsync         118
#define NR_poll          168
#define NR_rt_sigaction  174
#define NR_rt_sigprocmask 175
#define NR_rt_sigpending 176
#define NR_mmap2         192
#define NR_getdents64    217
#define NR_clock_gettime 263
#define NR_statfs64      266

#define O_RDONLY    0
#define O_WRONLY    1
#define O_RDWR      2
#define O_CREAT     0100
#define O_TRUNC     01000
#define O_APPEND    02000
#define O_NONBLOCK  04000
#define O_DIRECTORY 040000      /* valeur ARM */
#define EINTR   4
#define EAGAIN  11
#define EEXIST  17
#define ENOSPC  28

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
static long sys_unlink(const char *p)                  { return sys1(NR_unlink, (long)p); }
static long sys_rename(const char *a, const char *b)   { return sys3(NR_rename, (long)a, (long)b, 0); }
static long sys_ioctl(int fd, ulong req, void *arg)    { return sys3(NR_ioctl, fd, (long)req, (long)arg); }
struct pollfd { int fd; short events, revents; };
#define POLLIN   1
#define POLLERR  8
#define POLLNVAL 32
static long sys_poll(struct pollfd *p, ulong n, int ms) { return sys3(NR_poll, (long)p, (long)n, ms); }
static int is_err(long r) { return (ulong)r >= (ulong)-4095; }

void *memset(void *d, int c, ulong n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, ulong n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }
/* libgcc (__aeabi_idiv0) reference raise() : jamais appele (pas de division par zero) */
int raise(int sig);
int raise(int sig) { (void)sig; return 0; }

static ulong slen(const char *s) { ulong n = 0; while (s[n]) n++; return n; }
static int streq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }
static int scat(char *d, int n, const char *s) { while (*s) d[n++] = *s++; d[n] = 0; return n; }
static int snum(char *d, int n, u32 v, int zeros) {     /* v en decimal, au moins "zeros" chiffres */
    char b[12]; int k = 0;
    do { b[k++] = (char)('0' + v % 10); v /= 10; } while (v || k < zeros);
    while (k) d[n++] = b[--k];
    d[n] = 0;
    return n;
}
static s32 mini(s32 a, s32 b) { return a < b ? a : b; }
static s32 maxi(s32 a, s32 b) { return a > b ? a : b; }

/* ---- journal (stderr, redirige par le lanceur), une ligne par ecriture ---- */
static char lbuf[400];
static int ln;
static void l_s(const char *s) { while (*s && ln < (int)sizeof lbuf - 2) lbuf[ln++] = *s++; }
static void l_n(s32 v) { char b[14]; int n = 0; if (v < 0) { b[n++] = '-'; v = -v; } snum(b, n, (u32)v, 1); l_s(b); }
static void l_fin(void) { lbuf[ln++] = '\n'; sys_write(2, lbuf, (ulong)ln); ln = 0; }
static void dire(const char *s) { l_s("notes_e60: "); l_s(s); l_fin(); }
static void dire_err(const char *s, long r) { l_s("notes_e60: "); l_s(s); l_s(", errno "); l_n((s32)-r); l_fin(); }

static char **g_envp;
static const char *getenv_(const char *k) {
    ulong n = slen(k); char **p;
    for (p = g_envp; p && *p; p++) {
        const char *e = *p; ulong i = 0;
        while (i < n && e[i] == k[i]) i++;
        if (i == n && e[n] == '=' && e[n + 1]) return e + n + 1;
    }
    return 0;
}

/* ---- temps ---- */
struct duree { long sec, frac; };
static u32 now_ms(void) {
    struct duree t = {0, 0};
    sys3(NR_clock_gettime, 1 /* CLOCK_MONOTONIC */, (long)&t, 0);
    return (u32)t.sec * 1000u + (u32)t.frac / 1000000u;
}
static u32 date_s(void) {
    struct duree t = {0, 0};
    sys3(NR_gettimeofday, (long)&t, 0, 0);
    return (u32)t.sec;
}

/* ---- signaux : bloques, sondes par rt_sigpending (comme tsp2ev) ---- */
#define SIGBIT(s) (1u << ((s) - 1))
#define SIGNAUX_ARRET (SIGBIT(2) | SIGBIT(3) | SIGBIT(15))      /* INT QUIT TERM */
static void signaux_bloquer(void) {
    u32 set[2], dfl[5] = {0, 0, 0, 0, 0};
    sys6(NR_rt_sigaction, 2, (long)dfl, 0, 8, 0, 0);
    sys6(NR_rt_sigaction, 3, (long)dfl, 0, 8, 0, 0);
    sys6(NR_rt_sigaction, 15, (long)dfl, 0, 8, 0, 0);
    sys6(NR_rt_sigaction, 17, (long)dfl, 0, 8, 0, 0);           /* SIGCHLD par defaut : wait4 */
    set[0] = SIGNAUX_ARRET | SIGBIT(1) | SIGBIT(13);            /* + HUP, PIPE */
    set[1] = 0;
    sys6(NR_rt_sigprocmask, 0, (long)set, 0, 8, 0, 0);
}
static int arret_demande(void) {
    u32 set[2] = {0, 0};
    if (is_err(sys3(NR_rt_sigpending, (long)set, 8, 0))) return 0;
    return (set[0] & SIGNAUX_ARRET) != 0;
}

/* ================================ ecran ===================================== */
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

#define W       600
#define H       800
#define LL      300
#define FBSIZE  (LL * H)
#define BARRE   56              /* hauteur de la barre d'outils ; la page est dessous */
#define PAGE_H  (H - BARRE)

/* Deux couches en memoire (cachee) ; /dev/fb0 est mappe SANS cache (s3c_epd_mmap), donc lent
 * en lecture-modification : on n'y copie que les rectangles a afficher. */
static u8 page[FBSIZE] __attribute__((aligned(4)));   /* traits seuls (lignes >= BARRE) */
static u8 ui[FBSIZE] __attribute__((aligned(4)));     /* barre d'outils et fenetres */
struct zone { s32 x0, y0, x1, y1; };                  /* x1, y1 exclus ; vide si x1 <= x0 */
static const struct zone VIDE = {0, 0, 0, 0};
static struct zone fenetre;                           /* partie de ui visible par-dessus la page */

static struct zone unir(struct zone a, struct zone b) {
    if (a.x1 <= a.x0) return b;
    if (b.x1 <= b.x0) return a;
    a.x0 = mini(a.x0, b.x0); a.y0 = mini(a.y0, b.y0);
    a.x1 = maxi(a.x1, b.x1); a.y1 = maxi(a.y1, b.y1);
    return a;
}

/* strategies d'affichage pendant l'ecriture */
struct strategie { const char *nom; enum upd_type type; u8 async; };
static const struct strategie STRATEGIES[] = {
    {"rapide", ePART_FASTEST, 1},   /* DU sans attente */
    {"direct", ePART_FASTEST, 0},   /* DU, attend la fin de l'onde */
    {"doux",   ePART_SMOOTH,  0},   /* DU, dort 250 ms puis attend (mode rapide de KOReader) */
    {"gris",   ePART,         0},   /* GU, dort 750 ms puis attend */
};
static const struct strategie *strat = &STRATEGIES[0];
static u32 opt_intervalle = 30;     /* ms entre deux rafraichissements (nombre de LUT limite) */
static u32 opt_rattrapage = 400;    /* ms de repos avant la passe de rattrapage ; 0 = aucune */

static u8 *fb;
static int fb_fd = -1, sim, sim_lent, sim_ioctls = -1;
static u8 *panneau;

static struct zone sale;            /* a rafraichir */
static struct zone a_rattraper;     /* rafraichi sans attente depuis la derniere passe */
#define FIN_DU 300                  /* ms : duree supposee d'une onde DU (le pilote dort 250 ms) */
static u32 t_async;                 /* fin du dernier ioctl sans attente, 0 = rien en cours */
static u32 t_rafr, d_rafr;          /* fin et duree du dernier rafraichissement */

struct stat { u32 n, somme, min, max; };
static struct stat st_rapide, st_plein, st_latence;
static void st_ajout(struct stat *s, u32 v) {
    if (!s->n || v < s->min) s->min = v;
    if (v > s->max) s->max = v;
    s->n++; s->somme += v;
}
static void st_dire(const char *nom, const struct stat *s) {
    l_s("notes_e60: "); l_s(nom); l_s(" : n="); l_n((s32)s->n);
    if (s->n) { l_s(" min/moy/max = "); l_n((s32)s->min); l_s("/"); l_n((s32)(s->somme / s->n)); l_s("/"); l_n((s32)s->max); l_s(" ms"); }
    l_fin();
}
static void stats_dire(void) {
    st_dire("ioctl ecriture", &st_rapide);
    st_dire("ioctl eFULL", &st_plein);
    st_dire("dernier point recu (tsp2ev) -> fin de l'ioctl", &st_latence);
}

static void ajout_ligne(int fd, const char *s) { sys_write(fd, s, slen(s)); }

static long epd_ioctl(struct epd_control_data *d) {
    if (!sim) return sys_ioctl(fb_fd, FBIO_EPD_LD_UPD_ONE_GO, d);
    if (sim_ioctls >= 0) {
        char b[96]; int n = snum(b, 0, now_ms(), 1);
        u32 v[6]; int i;
        v[0] = d->type; v[1] = d->async_mtd; v[2] = d->x; v[3] = d->y; v[4] = d->width; v[5] = d->height;
        for (i = 0; i < 6; i++) { b[n++] = ' '; n = snum(b, n, v[i], 1); }
        scat(b, n, "\n");
        ajout_ligne(sim_ioctls, b);
    }
    if (panneau) {
        int y;
        for (y = d->y; y < d->y + d->height; y++)
            memcpy(panneau + y * LL + d->x / 2, fb + y * LL + d->x / 2, d->width / 2);
    }
    if (sim_lent) sys_poll(0, 0, d->type == eFULL ? 1250 : d->async_mtd ? 15 : d->type == ePART ? 800 : 270);
    return 0;
}

/* copie la zone (page + ui) vers le framebuffer puis lance la mise a jour */
static void afficher(struct zone z, enum upd_type type, int async) {
    struct epd_control_data d;
    int y; u32 t0; long r;
    /* pilote : x et largeur multiples de 4 pixels en 4 bits (s3c_epd.c, commentaire de
     * custom_write_part_area) ; 8 comme le portage KOReader */
    z.x0 = maxi(z.x0, 0) & ~7; z.x1 = mini((z.x1 + 7) & ~7, W);
    z.y0 = maxi(z.y0, 0);      z.y1 = mini(z.y1, H);
    if (z.x1 <= z.x0 || z.y1 <= z.y0) return;
    for (y = z.y0; y < z.y1; y++) {
        const u32 *s = (const u32 *)(void *)((y < BARRE ? ui : page) + y * LL + z.x0 / 2);
        u32 *q = (u32 *)(void *)(fb + y * LL + z.x0 / 2);
        int k = (z.x1 - z.x0) / 8;
        while (k--) *q++ = *s++;
        if (y >= fenetre.y0 && y < fenetre.y1) {
            int a = maxi(z.x0, fenetre.x0), b = mini(z.x1, fenetre.x1);
            if (b > a) memcpy(fb + y * LL + a / 2, ui + y * LL + a / 2, (ulong)(b - a) / 2);
        }
    }
    memset(&d, 0, sizeof d);
    d.x = d.data_x = (u16)z.x0; d.y = d.data_y = (u16)z.y0;
    d.width = (u16)(z.x1 - z.x0); d.height = (u16)(z.y1 - z.y0);
    d.dfmt = 2; d.type = type; d.async_mtd = (u8)async;
    d.erase_flag = type == eFULL;
    /* eFULL pendant une mise a jour DU encore en cours : pixels en conflit ; la laisser finir */
    if (type == eFULL && t_async) {
        u32 e = now_ms() - t_async;
        if (e < FIN_DU) sys_poll(0, 0, (int)(FIN_DU - e));
        t_async = 0;
    }
    t0 = now_ms();
    r = epd_ioctl(&d);
    t_rafr = now_ms(); d_rafr = t_rafr - t0;
    if (is_err(r)) dire_err("ioctl FBIO_EPD_LD_UPD_ONE_GO en echec", r);
    st_ajout(type == eFULL ? &st_plein : &st_rapide, d_rafr);
    if (async) t_async = t_rafr;
    if (type == eFULL) d_rafr = 0;      /* ne doit pas retarder le premier trait qui suit */
}
static void afficher_plein(void) {
    struct zone t = {0, 0, W, H};
    afficher(t, eFULL, 0);
    sale = VIDE; a_rattraper = VIDE;
}
static void afficher_sale(void) {
    if (sale.x1 <= sale.x0) return;
    afficher(sale, strat->type, strat->async);
    if (strat->async) a_rattraper = unir(a_rattraper, sale);
    sale = VIDE;
}

static int ecran_ouvrir(void) {
    struct fb_var_screeninfo v; struct fb_fix_screeninfo f; long r, m;
    const char *t = getenv_("NOTES_E60_FB"), *p;
    sim = t != 0;
    r = sys_open(sim ? t : "/dev/fb0", O_RDWR, 0);
    if (is_err(r)) { dire_err("ouverture de l'ecran impossible", r); return 2; }
    fb_fd = (int)r;
    if (!sim) {
        memset(&v, 0, sizeof v); memset(&f, 0, sizeof f);
        if (is_err(sys_ioctl(fb_fd, FBIOGET_VSCREENINFO, &v)) || is_err(sys_ioctl(fb_fd, FBIOGET_FSCREENINFO, &f))) {
            dire("ioctl FBIOGET_*SCREENINFO en echec"); return 2;
        }
        if (v.xres != W || v.yres != H || v.bits_per_pixel != 4 || f.line_length != LL || f.smem_len < FBSIZE) {
            dire("geometrie inattendue (attendu 600x800 4bpp ligne 300), refus"); return 2;
        }
    }
    m = sys6(NR_mmap2, 0, FBSIZE, 3 /* RW */, 1 /* SHARED */, fb_fd, 0);
    if (is_err(m)) { dire_err("mmap de l'ecran en echec", m); return 2; }
    fb = (u8 *)m;
    if (sim) {
        dire("MODE TEST (NOTES_E60_FB) : ecran simule");
        sim_lent = getenv_("NOTES_E60_SIM_LENT") != 0;
        if ((p = getenv_("NOTES_E60_IOCTLS"))) sim_ioctls = (int)sys_open(p, O_WRONLY | O_CREAT | O_APPEND, 0644);
        if ((p = getenv_("NOTES_E60_PANNEAU"))) {
            r = sys_open(p, O_RDWR, 0);
            m = is_err(r) ? r : sys6(NR_mmap2, 0, FBSIZE, 3, 1, r, 0);
            if (!is_err(m)) panneau = (u8 *)m;
        }
    }
    return 0;
}

/* ================================ dessin ==================================== */
static inline void px(u8 *c, int x, int y, int noir) {
    u8 *p = c + y * LL + (x >> 1), m = (x & 1) ? 0x0F : 0xF0;
    if (noir) *p &= (u8)~m; else *p |= m;
}
static void rect(int x0, int y0, int x1, int y1, int noir) {    /* dans ui, bornes exclues */
    int x, y;
    for (y = maxi(y0, 0); y < y1 && y < H; y++) for (x = maxi(x0, 0); x < x1 && x < W; x++) px(ui, x, y, noir);
}
static void cadre(int x0, int y0, int x1, int y1, int e, int noir) {
    rect(x0, y0, x1, y0 + e, noir); rect(x0, y1 - e, x1, y1, noir);
    rect(x0, y0, x0 + e, y1, noir); rect(x1 - e, y0, x1, y1, noir);
}
#include "police.h"
static int car(const u8 **ps) {         /* UTF-8 -> Latin-1 */
    const u8 *s = *ps; int c = *s;
    if (!c) return 0;
    if (c >= 0xC0 && (s[1] & 0xC0) == 0x80) { *ps = s + 2; return (((c & 0x1F) << 6) | (s[1] & 0x3F)) & 255; }
    *ps = s + 1; return c;
}
static int texte_l(const struct police *f, const char *t) {
    const u8 *s = (const u8 *)t; int c, w = 0;
    while ((c = car(&s))) w += f->g[c].adv;
    return w;
}
static void texte(const struct police *f, int x0, int x1, int y, const char *t, int noir) { /* centre */
    const u8 *s = (const u8 *)t; int c, x = x0 + (x1 - x0 - texte_l(f, t)) / 2, i, j;
    while ((c = car(&s))) {
        const struct glyphe *g = &f->g[c];
        const u8 *b = f->bits + g->off;
        for (j = 0; j < g->h; j++, b += (g->w + 7) / 8)
            for (i = 0; i < g->w; i++) {
                int X = x + g->bx + i, Y = y + g->by + j;
                if ((b[i >> 3] >> (7 - (i & 7)) & 1) && X >= 0 && X < W && Y >= 0 && Y < H) px(ui, X, Y, noir);
            }
        x += g->adv;
    }
}

/* ---- traits : coordonnees en 1/16 de pixel ---- */
struct pt { s32 x, y, r; };
static struct zone trace_zone;      /* zone touchee par le trace en cours */

static void tampon(struct pt c, int noir) {
    /* disque : pixels dont le centre est a moins de r ; au moins le pixel qui contient c */
    int x0 = (c.x - c.r) >> 4, x1 = (c.x + c.r) >> 4, y0 = (c.y - c.r) >> 4, y1 = (c.y + c.r) >> 4, x, y;
    int cx = c.x >> 4, cy = c.y >> 4;
    s32 r2 = c.r * c.r;
    struct zone z;
    x0 = maxi(x0, 0); y0 = maxi(y0, BARRE); x1 = mini(x1, W - 1); y1 = mini(y1, H - 1);
    if (x1 < x0 || y1 < y0) return;
    for (y = y0; y <= y1; y++) {
        s32 dy = y * 16 + 8 - c.y;
        for (x = x0; x <= x1; x++) {
            s32 dx = x * 16 + 8 - c.x;
            if (dx * dx + dy * dy <= r2) px(page, x, y, noir);
        }
    }
    if (cx >= x0 && cx <= x1 && cy >= y0 && cy <= y1) px(page, cx, cy, noir);
    z.x0 = x0; z.y0 = y0; z.x1 = x1 + 1; z.y1 = y1 + 1;
    trace_zone = unir(trace_zone, z);
}
static s32 absd(s32 a) { return a < 0 ? -a : a; }
static s32 mel(s32 a, s32 b, s32 u) { return a + (((b - a) * u) >> 15); }   /* |b-a| < 65536, u <= 32768 */
/* courbe de Bezier quadratique a -> b, controle c, tamponnee tous les demi-pixels environ */
static void courbe(struct pt a, struct pt c, struct pt b, int noir) {
    s32 lon = maxi(absd(c.x - a.x), absd(c.y - a.y)) + maxi(absd(b.x - c.x), absd(b.y - c.y));
    s32 pas = maxi(8, mini(a.r, b.r) / 4), n = lon / pas + 1, i;
    for (i = 1; i <= n; i++) {
        s32 u = (i << 15) / n;
        struct pt p;
        p.x = mel(mel(a.x, c.x, u), mel(c.x, b.x, u), u);
        p.y = mel(mel(a.y, c.y, u), mel(c.y, b.y, u), u);
        p.r = mel(mel(a.r, c.r, u), mel(c.r, b.r, u), u);
        tampon(p, noir);
    }
}

/* Lissage : filtre (1 2 1)/4 sur les points bruts (le pilote du stylet arrondit au pixel), puis
 * courbes quadratiques de milieu en milieu. Retard : environ 1,5 echantillon (7 ms a 200/s).
 * Le meme code sert en direct et pour redessiner : resultat identique. tools/ l'imite. */
struct trace { int n, gomme, taille; struct pt b1, b2, f1, pos; };  /* bruts n-1 et n-2, filtre, plume */

static struct pt brut(const struct trace *t, s32 x, s32 y, s32 p) {
    struct pt q; s32 d;
    q.x = x * 16 + 8; q.y = (y + BARRE) * 16 + 8;
    /* diametre = taille x (0,6 a 1,4 selon la pression), au moins 1 pixel ; gomme : fixe */
    d = t->gomme ? t->taille * 16 : (t->taille * 16 * (614 + p * 4 / 5)) >> 10;
    q.r = maxi(d, 16) / 2;
    return q;
}
static struct pt milieu(struct pt a, struct pt b) {
    a.x = (a.x + b.x) / 2; a.y = (a.y + b.y) / 2; a.r = (a.r + b.r) / 2; return a;
}
static void trace_debut(struct trace *t, int gomme, int taille) { memset(t, 0, sizeof *t); t->gomme = gomme; t->taille = taille; }
static void trace_point(struct trace *t, s32 x, s32 y, s32 p) {
    struct pt q = brut(t, x, y, p), f, m;
    if (t->n == 0) { t->f1 = t->pos = q; tampon(q, !t->gomme); }
    else if (t->n >= 2) {
        f.x = (t->b2.x + 2 * t->b1.x + q.x) / 4;
        f.y = (t->b2.y + 2 * t->b1.y + q.y) / 4;
        f.r = (t->b2.r + 2 * t->b1.r + q.r) / 4;
        m = milieu(t->f1, f);
        courbe(t->pos, t->f1, m, !t->gomme);
        t->pos = m; t->f1 = f;
    }
    t->b2 = t->b1; t->b1 = q; t->n++;
}
static void trace_fin(struct trace *t) {
    struct pt m;
    if (t->n < 2) return;
    m = milieu(t->f1, t->b1);
    courbe(t->pos, t->f1, m, !t->gomme);
    courbe(m, m, t->b1, !t->gomme);
}

/* ================================ page ====================================== */
#define MAX_PTS    150000
#define MAX_TRAITS 10000
struct point { u16 x, y, p, t; };                    /* t : ms depuis le debut du trait */
struct trait { u32 debut; u32 n; u8 gomme, taille; };
static struct point pts[MAX_PTS];
static struct trait traits[MAX_TRAITS];
static u32 npts, ntraits;
static u32 efface_n;            /* traits effaces par "Effacer", encore recuperables (Annuler) */
static int page_neuve;          /* pas encore de fichier : retiree de la liste si on la quitte vide */
static u32 page_cree;           /* date de creation (horloge de la liseuse) */
static u32 rev, rev_sauve;      /* la page est a enregistrer si rev != rev_sauve */
static u32 t_modif, t_premiere; /* derniere / premiere modification non enregistree */

static void page_modifiee(void) {
    u32 t = now_ms();
    if (rev == rev_sauve) t_premiere = t;
    rev++; t_modif = t;
}
static void page_redessiner(void) {
    u32 i, j; struct trace t;
    memset(page, 0xFF, sizeof page);
    for (i = 0; i < ntraits; i++) {
        const struct point *p = pts + traits[i].debut;
        trace_debut(&t, traits[i].gomme, traits[i].taille);
        for (j = 0; j < traits[i].n; j++) trace_point(&t, p[j].x, p[j].y, p[j].p);
        trace_fin(&t);
    }
    trace_zone = VIDE;
}
static struct zone trait_zone(const struct trait *t) {
    struct zone z = VIDE; u32 j;
    for (j = 0; j < t->n; j++) {
        const struct point *p = pts + t->debut + j;
        struct zone q; int m = t->taille + 2;
        q.x0 = p->x - m; q.x1 = p->x + m; q.y0 = maxi(p->y - m, 0) + BARRE; q.y1 = p->y + m + BARRE;
        z = unir(z, q);
    }
    return z;
}

/* ================================ fichiers ================================== */
static const char *dossier = "/home/Notes_E60";
#define MAX_PAGES 4000
static u16 pages[MAX_PAGES];    /* numeros existants, tries ; la page courante y figure toujours */
static int npages, ipage;

static const char *chemin(char *b, int num, const char *suffixe) {
    int n = scat(b, 0, dossier);
    if (num) { n = scat(b, n, "/page-"); n = snum(b, n, (u32)num, 4); }
    scat(b, n, suffixe);
    return b;
}

/* ecriture tamponnee avec memoire de la premiere erreur */
static u8 ebuf[16384];
static int efd; static ulong en; static long eerr;
static void e_vider(void) {
    ulong o = 0;
    while (!eerr && o < en) {
        long r = sys_write(efd, ebuf + o, en - o);
        if (r == -EINTR) continue;
        if (is_err(r)) eerr = r; else if (r == 0) eerr = -ENOSPC; else o += (ulong)r;
    }
    en = 0;
}
static void e_oct(const void *d, ulong n) {
    const u8 *p = d;
    while (n--) { if (en == sizeof ebuf) e_vider(); ebuf[en++] = *p++; }
}
static void e_s(const char *s) { e_oct(s, slen(s)); }
static void e_num(u32 v, const char *suite) { char b[14]; snum(b, 0, v, 1); e_s(b); e_s(suite); }

static long e_ouvrir(const char *p) {
    long r = sys_open(p, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    en = 0; eerr = 0;
    if (!is_err(r)) efd = (int)r;
    return r;
}
/* fsync, close, rename ; en cas d'erreur le fichier temporaire (le notre) est supprime et
 * l'ancienne version reste intacte */
static long e_valider(const char *tmp, const char *final) {
    long r;
    e_vider();
    if (!eerr) { r = sys1(NR_fsync, efd); if (is_err(r)) eerr = r; }
    r = sys_close(efd);
    if (!eerr && is_err(r)) eerr = r;
    if (!eerr) { r = sys_rename(tmp, final); if (is_err(r)) eerr = r; }
    if (eerr) sys_unlink(tmp);
    return eerr;
}

static long ecrire_traits(int num) {
    char tmp[256], fin[256]; u32 i, j; long r;
    chemin(tmp, num, ".traits.tmp"); chemin(fin, num, ".traits");
    if (is_err(r = e_ouvrir(tmp))) return r;
    e_s("E60-TRAITS 1\nPAGE "); e_num(W, " "); e_num(PAGE_H, " DPI 167 CREE ");
    e_num(page_cree, " MODIFIE "); e_num(date_s(), "\n");
    e_s("# T gomme(0/1) taille_px nb_points ; puis par point : x y pression(0-1023) ms\n");
    for (i = 0; i < ntraits && !eerr; i++) {
        const struct trait *t = &traits[i];
        e_s("T "); e_num(t->gomme, " "); e_num(t->taille, " "); e_num(t->n, "\n");
        for (j = 0; j < t->n; j++) {
            const struct point *p = &pts[t->debut + j];
            e_num(p->x, " "); e_num(p->y, " "); e_num(p->p, " "); e_num(p->t, "\n");
        }
    }
    e_s("FIN "); e_num(ntraits, "\n");
    return e_valider(tmp, fin);
}

/* ---- PNG : gris 4 bits, deflate a codes fixes avec repetitions (distance 1 ou une ligne) ---- */
#define RAWL (LL + 1)
#define RAWN ((u32)RAWL * PAGE_H)
static u8 raw[RAWN];
static u8 zbuf[RAWN + RAWN / 8 + 64];   /* pire cas : 9 bits par octet */
static u32 zn, zacc; static int zbits;
static u32 crct[256];
static void crc_init(void) {
    u32 i, k, c;
    for (i = 0; i < 256; i++) { c = i; for (k = 0; k < 8; k++) c = (c & 1) ? 0xEDB88320u ^ (c >> 1) : c >> 1; crct[i] = c; }
}
static u32 crc(u32 c, const u8 *p, u32 n) { while (n--) c = crct[(c ^ *p++) & 255] ^ (c >> 8); return c; }
static void z_bits(u32 v, int n) {      /* poids faible d'abord */
    zacc |= v << zbits; zbits += n;
    while (zbits >= 8) { zbuf[zn++] = (u8)zacc; zacc >>= 8; zbits -= 8; }
}
static void z_code(u32 v, int n) { u32 r = 0; int i; for (i = 0; i < n; i++) r |= ((v >> i) & 1) << (n - 1 - i); z_bits(r, n); }
static void z_sym(u32 s) {
    if (s < 144) z_code(0x30 + s, 8);
    else if (s < 256) z_code(0x190 + s - 144, 9);
    else if (s < 280) z_code(s - 256, 7);
    else z_code(0xC0 + s - 280, 8);
}
static void z_rep(u32 len, int ligne) {
    static const u16 base[29] = {3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258};
    static const u8 extra[29] = {0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0};
    int k = 28;
    while (base[k] > len) k--;
    z_sym(257u + (u32)k); if (extra[k]) z_bits(len - base[k], extra[k]);
    if (ligne) { z_code(16, 5); z_bits(RAWL - 257, 7); }    /* code 16 : distances 257 a 384 */
    else z_code(0, 5);                                       /* distance 1 */
}
static void z_compresser(void) {
    u32 i, a = 1, b = 0;
    zn = 0; zacc = 0; zbits = 0;
    zbuf[zn++] = 0x78; zbuf[zn++] = 0x01;
    z_bits(1, 1); z_bits(1, 2);
    for (i = 0; i < RAWN;) {
        u32 l1 = 0, l2 = 0, max = RAWN - i;
        if (max > 258) max = 258;
        if (i >= 1)    while (l1 < max && raw[i + l1] == raw[i + l1 - 1]) l1++;
        if (i >= RAWL) while (l2 < max && raw[i + l2] == raw[i + l2 - RAWL]) l2++;
        if (l1 >= 3 && l1 >= l2) { z_rep(l1, 0); i += l1; }
        else if (l2 >= 3) { z_rep(l2, 1); i += l2; }
        else z_sym(raw[i++]);
    }
    z_sym(256);
    if (zbits) z_bits(0, 8 - zbits);
    for (i = 0; i < RAWN; i++) { a += raw[i]; b += a; if ((i & 2047) == 2047) { a %= 65521; b %= 65521; } }
    a %= 65521; b %= 65521;
    zbuf[zn++] = (u8)(b >> 8); zbuf[zn++] = (u8)b; zbuf[zn++] = (u8)(a >> 8); zbuf[zn++] = (u8)a;
}
static void be32(u8 *p, u32 v) { p[0] = (u8)(v >> 24); p[1] = (u8)(v >> 16); p[2] = (u8)(v >> 8); p[3] = (u8)v; }
static void png_bloc(const char *type, const u8 *d, u32 n) {
    u8 b[4]; u32 c;
    be32(b, n); e_oct(b, 4); e_oct(type, 4); e_oct(d, n);
    c = crc(0xFFFFFFFFu, (const u8 *)type, 4); c = ~crc(c, d, n);
    be32(b, c); e_oct(b, 4);
}
static long ecrire_png(int num) {
    char tmp[256], fin[256]; u8 h[13]; int y; long r;
    static const u8 sig[8] = {0x89, 'P', 'N', 'G', 13, 10, 26, 10};
    for (y = 0; y < PAGE_H; y++) { raw[y * RAWL] = 0; memcpy(raw + y * RAWL + 1, page + (y + BARRE) * LL, LL); }
    z_compresser();
    chemin(tmp, num, ".png.tmp"); chemin(fin, num, ".png");
    if (is_err(r = e_ouvrir(tmp))) return r;
    e_oct(sig, 8);
    be32(h, W); be32(h + 4, PAGE_H); h[8] = 4; h[9] = 0; h[10] = 0; h[11] = 0; h[12] = 0;
    png_bloc("IHDR", h, 13);
    be32(h, 6575); be32(h + 4, 6575); h[8] = 1;             /* 167 points par pouce */
    png_bloc("pHYs", h, 9);
    png_bloc("IDAT", zbuf, zn);
    png_bloc("IEND", h, 0);
    return e_valider(tmp, fin);
}

/* enregistre la page courante ; rend 0 ou -errno */
static long page_ecrire(void) {
    u32 s[24]; long r; int num = pages[ipage]; char b[256];
    u32 t0 = now_ms();
    memset(s, 0, sizeof s);
    /* struct statfs64 ARM : 84 octets ; f_bsize en 4, f_bavail (64 bits) en 24 */
    r = sys3(NR_statfs64, (long)dossier, 84, (long)s);
    if (!is_err(r) && !s[7]) {
        u64 libre = (u64)s[6] * s[1];
        if (libre < (u64)npts * 20 + 512 * 1024) { l_s("notes_e60: espace libre insuffisant (Ko) : "); l_n((s32)(libre >> 10)); l_fin(); return -ENOSPC; }
    }
    r = ecrire_traits(num);
    if (r) { dire_err("ecriture des traits en echec", r); return r; }
    r = ecrire_png(num);
    if (r) { dire_err("ecriture du PNG en echec (traits enregistres)", r); return r; }
    r = sys_open(chemin(b, 0, ""), O_RDONLY | O_DIRECTORY, 0);
    if (!is_err(r)) { sys1(NR_fsync, r); sys_close((int)r); }
    l_s("notes_e60: page "); l_n(num); l_s(" enregistree ("); l_n((s32)ntraits); l_s(" traits, ");
    l_n((s32)npts); l_s(" points) en "); l_n((s32)(now_ms() - t0)); l_s(" ms"); l_fin();
    return 0;
}

/* ---- lecture ---- */
static u8 rbuf[8192];
static int rfd; static long rn, rp;
static int r_car(void) {
    if (rp >= rn) {
        do rn = sys_read(rfd, rbuf, sizeof rbuf); while (rn == -EINTR);
        rp = 0;
        if (is_err(rn) || rn == 0) { rn = 0; return -1; }
    }
    return rbuf[rp++];
}
/* entier decimal suivi du separateur attendu ; -1 si autre chose */
static s32 r_num(int sep) {
    s32 v = 0; int c, k = 0;
    while ((c = r_car()) >= '0' && c <= '9' && k < 10) { if (v > 200000000) return -1; v = v * 10 + c - '0'; k++; }
    return (k && c == sep) ? v : -1;
}
static int r_mot(const char *m) { while (*m) if (r_car() != *m++) return 0; return 1; }

/* Lit un fichier de traits. Rend 1 si complet (FIN present et juste), 0 si seule une partie a pu
 * etre lue (les traits entiers sont gardes), -1 si illisible. garder = 0 : simple controle. */
static int traits_lire(const char *p, int garder) {
    long fd = sys_open(p, O_RDONLY, 0); int c, ok = 0; u32 np = 0, nt = 0, cree = 0;
    if (is_err(fd)) return -1;
    rfd = (int)fd; rn = rp = 0;
    if (!r_mot("E60-TRAITS 1\nPAGE 600 744 DPI 167 CREE ")) { sys_close(rfd); return -1; }
    /* la date peut depasser r_num : lue a part */
    while ((c = r_car()) >= '0' && c <= '9') cree = cree * 10 + (u32)(c - '0');
    while (c >= 0 && c != '\n') c = r_car();
    while ((c = r_car()) >= 0) {
        if (c == '#') { while (c >= 0 && c != '\n') c = r_car(); continue; }
        if (c == 'F') { ok = r_mot("IN ") && r_num('\n') == (s32)nt; break; }
        if (c == 'T' && r_mot(" ")) {
            s32 g = r_num(' '), ta = r_num(' '), n = r_num('\n'), j;
            if (g < 0 || g > 1 || ta < 1 || ta > 200 || n < 1 || (u32)n > MAX_PTS - np || nt >= MAX_TRAITS) break;
            for (j = 0; j < n; j++) {
                s32 x = r_num(' '), y = r_num(' '), pr = r_num(' '), t = r_num('\n');
                if (x < 0 || x >= W || y < 0 || y >= H || pr < 0 || pr > 1023 || t < 0 || t > 65535) break;
                if (garder) { struct point *q = &pts[np + (u32)j]; q->x = (u16)x; q->y = (u16)y; q->p = (u16)pr; q->t = (u16)t; }
            }
            if (j < n) break;
            if (garder) { traits[nt].debut = np; traits[nt].n = (u32)n; traits[nt].gomme = (u8)g; traits[nt].taille = (u8)ta; }
            np += (u32)n; nt++;
            continue;
        }
        break;
    }
    sys_close(rfd);
    if (garder) { npts = np; ntraits = nt; page_cree = cree; }
    return ok;
}

/* charge pages[ipage] (page vide si le fichier n'existe pas) et la dessine en memoire */
static void page_charger(void) {
    char a[256], b[256]; int num = pages[ipage], ok; long s, d, r;
    npts = ntraits = 0; efface_n = 0; page_cree = date_s();
    ok = traits_lire(chemin(a, num, ".traits"), 1);
    if (ok < 0) npts = ntraits = 0;
    s = sys_open(a, O_RDONLY, 0);
    page_neuve = is_err(s);
    if (ok < 1 && !is_err(s)) {
        /* fichier abime : copie gardee a cote (sans jamais ecraser une copie precedente) */
        l_s("notes_e60: page "); l_n(num); l_s(" incomplete, traits recuperes : "); l_n((s32)ntraits); l_fin();
        d = sys_open(chemin(b, num, ".traits.abime"), O_WRONLY | O_CREAT | 0200 /* EXCL */, 0644);
        if (!is_err(d)) {
            efd = (int)d; en = 0; eerr = 0;
            while ((r = sys_read((int)s, rbuf, sizeof rbuf)) > 0) e_oct(rbuf, (ulong)r);
            e_vider(); sys1(NR_fsync, d); sys_close((int)d);
            rn = rp = 0;
        }
    }
    if (!is_err(s)) sys_close((int)s);
    page_redessiner();
    rev_sauve = rev;
    l_s("notes_e60: page "); l_n(num); l_s(" ouverte ("); l_n((s32)ntraits); l_s(" traits)"); l_fin();
}

static int num_page(const char *n, const char *suffixe) {   /* "page-NNNN<suffixe>" -> NNNN, sinon 0 */
    const char *p = "page-"; int v = 0, i;
    while (*p) if (*n++ != *p++) return 0;
    for (i = 0; i < 4; i++, n++) { if (*n < '0' || *n > '9') return 0; v = v * 10 + *n - '0'; }
    return streq(n, suffixe) ? v : 0;
}
static void page_inserer(int num) {
    int i = npages;
    if (npages >= MAX_PAGES) return;
    while (i > 0 && pages[i - 1] > num) i--;
    if (i > 0 && pages[i - 1] == num) return;
    { int k; for (k = npages; k > i; k--) pages[k] = pages[k - 1]; }
    pages[i] = (u16)num; npages++;
}
struct dirent64 { u64 ino; long long off; u16 reclen; u8 type; char name[]; };
static int pages_lister(void) {
    static u64 dbuf[512]; char a[256], b[256]; long fd, n; int passe;
    long r = sys3(NR_mkdir, (long)dossier, 0755, 0);
    if (is_err(r) && r != -EEXIST) dire_err("creation du dossier des pages impossible", r);
    /* passe 0 : temporaires d'un arret brutal ; passe 1 : pages */
    for (passe = 0; passe < 2; passe++) {
        fd = sys_open(dossier, O_RDONLY | O_DIRECTORY, 0);
        if (is_err(fd)) { dire_err("dossier des pages illisible", fd); break; }
        while ((n = sys3(NR_getdents64, fd, (long)dbuf, sizeof dbuf)) > 0) {
            long o = 0;
            while (o < n) {
                struct dirent64 *e = (struct dirent64 *)((char *)dbuf + o); int k;
                o += e->reclen;
                if (passe == 1) { if ((k = num_page(e->name, ".traits"))) page_inserer(k); continue; }
                if ((k = num_page(e->name, ".traits.tmp"))) {
                    int ok = traits_lire(chemin(a, k, ".traits.tmp"), 0);
                    long f = sys_open(chemin(b, k, ".traits"), O_RDONLY, 0);
                    if (!is_err(f)) sys_close((int)f);
                    /* temporaire complet = plus recent que la page ; partiel : seulement si la page manque */
                    if (ok == 1 || (ok == 0 && is_err(f))) {
                        sys_rename(a, b);
                        l_s("notes_e60: page "); l_n(k); l_s(" reprise du fichier temporaire"); l_fin();
                    }
                }
            }
        }
        sys_close((int)fd);
    }
    return npages;
}

/* ================================ interface ================================= */
#define NB_CASES 12
#define CASE_L   50
enum { C_FIN, C_MOYEN, C_EPAIS, C_LARGE, C_GOMME, C_ANNULER, C_PREC, C_PAGE, C_SUIV, C_NOUV, C_EFFACER, C_QUITTER,
       Z_OUI = 20, Z_NON, Z_DESSIN = 30, Z_RIEN };
static const u8 TAILLES[4] = {1, 3, 5, 9};
static const u8 GOMMES[2] = {24, 48};
static int outil = C_MOYEN;             /* C_FIN..C_LARGE ou C_GOMME */
static int gomme_i;

static void triangle(int cx, int cy, int sens, int noir) {
    int i; for (i = 0; i < 12; i++) rect(cx + sens * (i - 6), cy - i, cx + sens * (i - 6) + 1, cy + i + 1, noir);
}
static void barre_dessiner(void) {
    static const char *const NOMS[NB_CASES] = {"Fin", "Moyen", "Épais", "Large", "Gomme", "Annuler",
                                               "Préc.", "Page", "Suiv.", "Nouv.", "Effacer", "Quitter"};
    int i, k; char b[24]; struct zone z = {0, 0, W, BARRE};
    rect(0, 0, W, BARRE, 0);
    for (i = 0; i < NB_CASES; i++) {
        int x = i * CASE_L, cx = x + CASE_L / 2, sel = i == outil, n = !sel;
        const char *nom = NOMS[i];
        if (sel) rect(x + 2, 2, x + CASE_L - 2, BARRE - 4, 1);
        if (i) rect(x, 6, x + 1, BARRE - 8, 1);
        if (i <= C_LARGE) { k = TAILLES[i]; rect(cx - 14, 21 - k / 2, cx + 14, 21 - k / 2 + k, n); }
        switch (i) {
        case C_GOMME:
            k = gomme_i ? 9 : 6;
            cadre(cx - k * 2, 20 - k, cx + k * 2, 20 + k, 2, n); rect(cx - k * 2, 20 - k, cx - k / 2, 20 + k, n);
            if (gomme_i) nom = "Grande";
            break;
        case C_ANNULER:                 /* fleche vers la gauche, repliee */
            for (k = 0; k < 8; k++) rect(cx - 14 + k, 15 - k, cx - 13 + k, 16 + k, 1);
            rect(cx - 8, 14, cx + 11, 17, 1); rect(cx + 10, 15, cx + 13, 29, 1); rect(cx - 4, 27, cx + 12, 30, 1);
            break;
        case C_PREC: triangle(cx, 20, 1, 1); break;
        case C_SUIV: triangle(cx, 20, -1, 1); break;
        case C_PAGE:
            k = snum(b, 0, (u32)ipage + 1, 1); b[k++] = '/'; snum(b, k, (u32)npages, 1);
            texte(&police_petit, x, x + CASE_L, 14, b, 1);
            break;
        case C_NOUV: case C_EFFACER:
            cadre(cx - 10, 7, cx + 11, 34, 2, 1);
            if (i == C_NOUV) { rect(cx - 5, 19, cx + 6, 22, 1); rect(cx - 1, 15, cx + 2, 26, 1); }
            else for (k = -5; k <= 5; k++) { rect(cx + k - 1, 20 + k, cx + k + 2, 21 + k, 1); rect(cx + k - 1, 20 - k, cx + k + 2, 21 - k, 1); }
            break;
        case C_QUITTER:
            for (k = -9; k <= 9; k++) { rect(cx + k - 2, 20 + k, cx + k + 3, 21 + k, 1); rect(cx + k - 2, 20 - k, cx + k + 3, 21 - k, 1); }
            break;
        }
        texte(&police_petit, x, x + CASE_L, 38, nom, n);
    }
    rect(0, BARRE - 2, W, BARRE, 1);
    sale = unir(sale, z);
}

enum { F_AUCUNE, F_MESSAGE, F_EFFACER, F_QUITTER };     /* fenetre ouverte */
static int fen; static u32 fen_t, fen_duree;
static const struct zone Z_BOITE = {64, 280, 536, 480};
static const struct zone BT_OUI = {96, 400, 280, 456}, BT_NON = {320, 400, 504, 456};

static void fenetre_fermer(void) {
    if (fen == F_AUCUNE) return;
    fen = F_AUCUNE; sale = unir(sale, fenetre); fenetre = VIDE;
}
static void message(const char *t, u32 duree) {
    struct zone z = {24, 736, 576, 784};
    fenetre_fermer();
    fenetre = z; fen = F_MESSAGE; fen_t = now_ms(); fen_duree = duree;
    rect(z.x0, z.y0, z.x1, z.y1, 1);
    texte(&police_moyen, z.x0, z.x1, 746, t, 0);
    sale = unir(sale, z);
    l_s("notes_e60: message : "); l_s(t); l_fin();
}
static void question(int laquelle, const char *l1, const char *l2, const char *oui, const char *non) {
    fenetre_fermer();
    fenetre = Z_BOITE; fen = laquelle;
    rect(Z_BOITE.x0, Z_BOITE.y0, Z_BOITE.x1, Z_BOITE.y1, 0);
    cadre(Z_BOITE.x0, Z_BOITE.y0, Z_BOITE.x1, Z_BOITE.y1, 4, 1);
    texte(&police_moyen, Z_BOITE.x0, Z_BOITE.x1, 306, l1, 1);
    texte(&police_moyen, Z_BOITE.x0, Z_BOITE.x1, 344, l2, 1);
    cadre(BT_OUI.x0, BT_OUI.y0, BT_OUI.x1, BT_OUI.y1, 3, 1);
    texte(&police_moyen, BT_OUI.x0, BT_OUI.x1, 415, oui, 1);
    rect(BT_NON.x0, BT_NON.y0, BT_NON.x1, BT_NON.y1, 1);
    texte(&police_moyen, BT_NON.x0, BT_NON.x1, 415, non, 0);
    sale = unir(sale, Z_BOITE);
}

/* ---- enregistrement : automatique dans un processus fils (l'ecriture ne bloque pas le
 * stylet), direct au changement de page et a la sortie ---- */
static long fils; static u32 fils_rev, t_essai; static int essai_rate;
static u32 opt_repos = 2000;        /* ms sans modification avant l'enregistrement */
#define MAX_NON_SAUVE 10000         /* ms d'ecriture continue avant un enregistrement force */
#define NOUVEL_ESSAI  15000

static void signaler_echec(void) {
    essai_rate = 1; t_essai = now_ms();
    if (fen != F_EFFACER && fen != F_QUITTER) message("ERREUR : page non enregistrée !", 8000);
}
static void fils_attendre(int bloquant) {
    int st = 0; long r;
    if (!fils) return;
    do r = sys6(NR_wait4, fils, (long)&st, bloquant ? 0 : 1 /* WNOHANG */, 0, 0, 0); while (r == -EINTR);
    if (r == 0) return;
    fils = 0;
    if (r > 0 && st == 0) { rev_sauve = fils_rev; page_neuve = 0; if (rev != rev_sauve) t_premiere = t_modif; essai_rate = 0; }
    else signaler_echec();
}
static int sauver_direct(void) {        /* 1 si la page est en securite */
    fils_attendre(1);
    if (rev == rev_sauve) return 1;
    if (page_ecrire()) { signaler_echec(); return 0; }
    rev_sauve = rev; page_neuve = 0; essai_rate = 0;
    return 1;
}
static void sauver_auto(int stylet_pose) {
    u32 t = now_ms();
    if (fils) { fils_attendre(0); return; }
    if (rev == rev_sauve || stylet_pose) return;
    if (essai_rate && t - t_essai < NOUVEL_ESSAI) return;
    if (t - t_modif < opt_repos && t - t_premiere < MAX_NON_SAUVE) return;
    fils = sys1(NR_fork, 0);
    if (fils == 0) sys_exit(page_ecrire() ? 1 : 0);
    if (is_err(fils)) { dire_err("fork impossible, enregistrement direct", fils); fils = 0; sauver_direct(); return; }
    fils_rev = rev;
}

/* ---- actions ---- */
static int quitter;

static void aller_page(int i) {
    if (!sauver_direct()) return;       /* page gardee en memoire et a l'ecran */
    fenetre_fermer();
    if (page_neuve && !ntraits && i != ipage) {     /* page neuve restee vide : oubliee */
        int k; for (k = ipage; k < npages - 1; k++) pages[k] = pages[k + 1];
        npages--; if (i > ipage) i--;
    }
    ipage = i;
    page_charger(); barre_dessiner();
    afficher_plein();
    stats_dire();
}
static void nouvelle_page(void) {
    int num = pages[npages - 1] + 1;
    if (!ntraits && ipage == npages - 1) { message("Cette page est déjà vide", 3000); return; }
    if (num > 9999 || npages >= MAX_PAGES) { message("Trop de pages", 4000); return; }
    if (!sauver_direct()) return;
    page_inserer(num);
    aller_page(npages - 1);
}
static void annuler(void) {
    struct zone z = {0, BARRE, W, H};
    if (!ntraits && efface_n) { ntraits = efface_n; npts = traits[ntraits - 1].debut + traits[ntraits - 1].n; efface_n = 0; }
    else if (ntraits) { ntraits--; z = trait_zone(&traits[ntraits]); npts = traits[ntraits].debut; efface_n = 0; }
    else { message("Rien à annuler", 2000); return; }
    page_redessiner(); page_modifiee();
    sale = unir(sale, z);
}
static void effacer_page(void) {
    struct zone z = {0, BARRE, W, H};
    efface_n = ntraits; ntraits = 0; npts = 0;
    page_redessiner(); page_modifiee();
    sale = unir(sale, z);
}
static void demander_sortie(void) {
    if (sauver_direct()) quitter = 1;
    else question(F_QUITTER, "Enregistrement impossible.", "Quitter et perdre la page ?", "Quitter", "Rester");
}
static void action(int z) {
    if (fen == F_EFFACER || fen == F_QUITTER) {
        int f = fen;
        if (z != Z_OUI && z != Z_NON) return;
        fenetre_fermer();
        if (z == Z_OUI) { if (f == F_EFFACER) effacer_page(); else quitter = 2; }
        return;
    }
    if (z < NB_CASES && fen == F_MESSAGE) fenetre_fermer();
    switch (z) {
    case C_FIN: case C_MOYEN: case C_EPAIS: case C_LARGE: outil = z; barre_dessiner(); break;
    case C_GOMME: if (outil == C_GOMME) gomme_i ^= 1; outil = C_GOMME; barre_dessiner(); break;
    case C_ANNULER: annuler(); break;
    case C_PREC: if (ipage > 0) aller_page(ipage - 1); else message("Première page", 2000); break;
    case C_SUIV: if (ipage < npages - 1) aller_page(ipage + 1); else message("Dernière page (Nouv. pour ajouter)", 3000); break;
    case C_PAGE: afficher_plein(); break;
    case C_NOUV: nouvelle_page(); break;
    case C_EFFACER:
        if (ntraits) question(F_EFFACER, "Effacer toute la page ?", "", "Effacer", "Garder");
        else message("La page est déjà vide", 2000);
        break;
    case C_QUITTER: demander_sortie(); break;
    }
}
static int dans(const struct zone *z, int x, int y) { return x >= z->x0 && x < z->x1 && y >= z->y0 && y < z->y1; }
static int zone_de(int x, int y) {
    if (fen == F_EFFACER || fen == F_QUITTER) return dans(&BT_OUI, x, y) ? Z_OUI : dans(&BT_NON, x, y) ? Z_NON : Z_RIEN;
    return y < BARRE ? mini(x / CASE_L, NB_CASES - 1) : Z_DESSIN;
}

/* ================================ stylet ==================================== */
struct input_event { u32 sec, usec; u16 type, code; s32 value; };
_Static_assert(sizeof(struct input_event) == 16, "input_event 16 octets");
#define EV_SYN 0
#define EV_KEY 1
#define EV_ABS 3
#define ABS_X 0
#define ABS_Y 1
#define ABS_PRESSURE 0x18
#define BTN_TOOL_RUBBER 0x141
#define SAUT_MAX 120        /* px entre deux points : au-dela, attendre le point suivant pour juger */
#define SILENCE_MAX 500     /* ms sans point : stylet considere leve (tsp2ev le fait des 100 ms) */

static s32 ex, ey, ep; static int egomme;       /* dernier etat recu */
static int pose, pose_zone;                     /* stylet pose, zone du debut du contact */
static struct trace tr; static int trait_en_cours;
static u32 trait_t0, t_point;                   /* t_point : arrivee du dernier point */
static s32 dx_, dy_, dp_;                       /* dernier point accepte */
static int douteux; static s32 qx, qy, qp; static u32 qt;
static u32 t_evt; static int latence_a_mesurer;

static void trait_finir(void) {
    if (!trait_en_cours) return;
    trace_zone = VIDE; trace_fin(&tr); sale = unir(sale, trace_zone);
    trait_en_cours = 0;
    page_modifiee();
}
static void point_ajouter(s32 x, s32 y, s32 p, u32 t) {
    struct trait *q = &traits[ntraits - 1]; struct point *o = &pts[npts];
    if (npts >= MAX_PTS) { trait_finir(); pose_zone = Z_RIEN; message("Page pleine : ouvrir une nouvelle page", 6000); return; }
    o->x = (u16)x; o->y = (u16)y; o->p = (u16)p; o->t = (u16)(t - trait_t0 > 65535 ? 65535 : t - trait_t0);
    npts++; q->n++;
    trace_zone = VIDE; trace_point(&tr, x, y, p); sale = unir(sale, trace_zone);
    dx_ = x; dy_ = y; dp_ = p;
}
static void stylet_lever(void) {
    int z = zone_de(ex, ey);
    if (!pose) return;
    pose = 0; douteux = 0;
    if (trait_en_cours) trait_finir();
    else if (pose_zone != Z_DESSIN && z == pose_zone) action(z);
}
static void stylet_point(u32 t) {
    s32 y = ey - BARRE;                 /* repere de la page ; au-dessus : borne au bord */
    if (!pose) {
        pose = 1; douteux = 0; pose_zone = zone_de(ex, ey);
        if (pose_zone != Z_DESSIN) return;
        if (ntraits >= MAX_TRAITS || npts >= MAX_PTS) { pose_zone = Z_RIEN; message("Page pleine : ouvrir une nouvelle page", 6000); return; }
        efface_n = 0;
        {
            struct trait *q = &traits[ntraits++];
            q->debut = npts; q->n = 0; q->gomme = egomme || outil == C_GOMME;
            q->taille = q->gomme ? GOMMES[gomme_i] : TAILLES[outil];
            trace_debut(&tr, q->gomme, q->taille);
        }
        trait_en_cours = 1; trait_t0 = t;
        point_ajouter(ex, y, ep, t);
        return;
    }
    if (!trait_en_cours) return;
    y = maxi(y, 0);
    if (ex == dx_ && y == dy_ && ep == dp_) return;
    if (douteux) {
        douteux = 0;
        /* le point eloigne n'est garde que si le suivant le confirme (un point aberrant est
         * possible quand le pilote vide ses files au milieu d'un paquet) */
        if (absd(ex - qx) + absd(y - qy) <= absd(ex - dx_) + absd(y - dy_)) point_ajouter(qx, qy, qp, qt);
        if (trait_en_cours) point_ajouter(ex, y, ep, t);
        return;
    }
    if (absd(ex - dx_) > SAUT_MAX || absd(y - dy_) > SAUT_MAX) { douteux = 1; qx = ex; qy = y; qp = ep; qt = t; return; }
    point_ajouter(ex, y, ep, t);
}
static void evenement(const struct input_event *e) {
    if (e->type == EV_ABS) {
        if (e->code == ABS_X) ex = maxi(0, mini(e->value, W - 1));
        else if (e->code == ABS_Y) ey = maxi(0, mini(e->value, H - 1));
        else if (e->code == ABS_PRESSURE) ep = maxi(0, mini(e->value, 1023));
    } else if (e->type == EV_KEY && e->code == BTN_TOOL_RUBBER) egomme = e->value != 0;
    else if (e->type == EV_SYN) {
        t_evt = e->sec * 1000u + e->usec / 1000u; t_point = now_ms(); latence_a_mesurer = 1;
        if (ep > 0) stylet_point(t_evt); else stylet_lever();
    }
}
/* ms a attendre avant le prochain rafraichissement : l'intervalle entre deux DEBUTS d'ioctl,
 * et sans attente jamais plus de la moitie du temps passe dans l'ioctl (il occupe le processeur) */
static u32 delai_rafr(void) {
    u32 ecoule = now_ms() - t_rafr, d = d_rafr < opt_intervalle ? opt_intervalle - d_rafr : 0;
    if (strat->async && d < d_rafr) d = mini((s32)d_rafr, 200);
    return ecoule < d ? d - ecoule : 0;
}
static void rafraichir_si_possible(void) {
    if (sale.x1 <= sale.x0) return;
    if (delai_rafr()) return;
    afficher_sale();
    if (latence_a_mesurer) { u32 l = t_rafr - t_evt; if (l < 60000) st_ajout(&st_latence, l); latence_a_mesurer = 0; }
}
/* vide la FIFO (au plus "lots" blocs de 4 Ko) AVANT tout rafraichissement : le retard accumule
 * pendant un ioctl bloquant est rattrape en une fois. Rend 0, ou -1 si la FIFO est inutilisable */
static int stylet_lire(int fd, int lots) {
    static struct input_event ev[256]; static ulong reste;      /* octets d'un evenement coupe */
    while (lots-- > 0 && !quitter) {
        long r = sys_read(fd, (u8 *)ev + reste, sizeof ev - reste); int i, n;
        if (r == -EAGAIN || r == -EINTR) return 0;
        if (r <= 0) { dire_err("lecture de la FIFO du stylet en echec", r); return -1; }
        r += (long)reste; n = (int)(r / 16);
        for (i = 0; i < n && !quitter; i++) evenement(&ev[i]);
        reste = (ulong)r & 15;
        if (reste) memcpy(ev, (u8 *)ev + n * 16, reste);
    }
    return 0;
}

/* ---- boutons (docs/boutons.md) ---- */
#define K_RETOUR 3
#define K_SUIV   11
#define K_PREC   19
#define K_MENU   25
static void boutons_lire(int fd) {
    struct input_event ev[16]; long r; int i;
    while ((r = sys_read(fd, ev, sizeof ev)) >= 16) {
        for (i = 0; i < r / 16 && !quitter; i++) {
            if (ev[i].type != EV_KEY || ev[i].value != 1) continue;
            if (ev[i].code == K_RETOUR || ev[i].code == K_SUIV || ev[i].code == K_PREC) {
                trait_finir(); if (pose) pose_zone = Z_RIEN;
            }
            if (fen == F_EFFACER || fen == F_QUITTER) { if (ev[i].code == K_RETOUR) action(Z_NON); continue; }
            if (ev[i].code == K_SUIV) action(C_SUIV);
            else if (ev[i].code == K_PREC) action(C_PREC);
            else if (ev[i].code == K_RETOUR) action(C_QUITTER);
            else if (ev[i].code == K_MENU) action(C_PAGE);
        }
    }
}

static int mainapp_tourne(void) {       /* lecture seule de /proc */
    static u64 dbuf[512]; long d = sys_open("/proc", O_RDONLY | O_DIRECTORY, 0), n; int trouve = 0;
    if (is_err(d)) return 0;
    while ((n = sys3(NR_getdents64, d, (long)dbuf, sizeof dbuf)) > 0) {
        long o = 0;
        while (o < n) {
            struct dirent64 *e = (struct dirent64 *)((char *)dbuf + o);
            char p[300], b[64]; long f, k; int i;
            const char *m = "(MainApp) ";
            o += e->reclen;
            if (e->name[0] < '1' || e->name[0] > '9') continue;
            scat(p, scat(p, scat(p, 0, "/proc/"), e->name), "/stat");
            if (is_err(f = sys_open(p, O_RDONLY, 0))) continue;
            k = sys_read((int)f, b, sizeof b - 1); sys_close((int)f);
            if (k <= 0) continue;
            b[k] = 0;
            i = 0; while (b[i] && b[i] != '(') i++;
            { int j = 0; while (m[j] && b[i + j] == m[j]) j++; if (!m[j] && b[i + j] != 'Z') trouve = 1; }
        }
    }
    sys_close((int)d);
    return trouve;
}

static void ecran_fin(void) {
    memset(ui, 0xFF, sizeof ui);
    fenetre.x0 = 0; fenetre.y0 = 0; fenetre.x1 = W; fenetre.y1 = H;
    texte(&police_moyen, 0, W, 360, quitter == 2 || rev != rev_sauve ? "Dernière page NON enregistrée" : "Notes enregistrées", 1);
    texte(&police_moyen, 0, W, 400, "Retour à l'interface Samsung...", 1);
    afficher_plein();
}

static int boucle(int fifo, int touches) {
    for (;;) {
        struct pollfd p[2]; long r; s32 att = 500; u32 t;
        if (arret_demande()) { dire("signal d'arret recu"); trait_finir(); quitter = 1; }
        if (quitter) break;
        t = now_ms();
        if (sale.x1 > sale.x0) att = mini(att, (s32)delai_rafr());
        else if (a_rattraper.x1 > a_rattraper.x0 && opt_rattrapage)
            att = mini(att, maxi(1, (s32)opt_rattrapage - mini((s32)(t - t_rafr), (s32)(t - t_point))));
        if (fils) att = mini(att, 100);
        p[0].fd = fifo; p[0].events = POLLIN; p[0].revents = 0;
        p[1].fd = touches; p[1].events = POLLIN; p[1].revents = 0;
        r = sys_poll(p, touches >= 0 ? 2 : 1, (int)att);
        if (is_err(r) && r != -EINTR) { dire_err("poll en echec", r); return 3; }
        if (r > 0 && (p[0].revents & (POLLERR | POLLNVAL))) { dire("FIFO du stylet en erreur"); return 3; }
        if (r > 0 && p[0].revents && stylet_lire(fifo, 32)) return 3;
        if (r > 0 && touches >= 0 && p[1].revents) {
            if (p[1].revents & (POLLERR | POLLNVAL)) { dire("boutons en erreur : ignores desormais"); touches = -1; }
            else boutons_lire(touches);
        }
        if (quitter) break;
        t = now_ms();
        if (pose && t - t_point > SILENCE_MAX) { ep = 0; pose_zone = trait_en_cours ? pose_zone : Z_RIEN; stylet_lever(); }
        if (fen == F_MESSAGE && t - fen_t > fen_duree) fenetre_fermer();
        rafraichir_si_possible();
        if (strat->async && opt_rattrapage && !pose && sale.x1 <= sale.x0 && a_rattraper.x1 > a_rattraper.x0
            && t - t_rafr >= opt_rattrapage && t - t_point >= opt_rattrapage) {
            afficher(a_rattraper, strat->type, 1);
            a_rattraper = VIDE;
        }
        sauver_auto(pose);
    }
    return 0;
}

static void usage(void) {
    static const char u[] =
        "usage : notes_e60 [options]   (a lancer par lancer_notes.sh, MainApp arrete)\n"
        "  --fifo F         FIFO de tsp2ev (defaut /tmp/e60_tsp.fifo)\n"
        "  --dossier D      dossier des pages (defaut /home/Notes_E60)\n"
        "  --strategie S    affichage pendant l'ecriture :\n"
        "                   rapide (defaut) DU sans attente ; direct DU avec attente ;\n"
        "                   doux DU + 250 ms ; gris GU + 750 ms\n"
        "  --intervalle MS  temps minimal entre deux debuts de rafraichissement (defaut 30, 10 a 1000)\n"
        "  --rattrapage MS  repos avant la passe de rattrapage (defaut 400, 0 = aucune)\n"
        "  --repos MS       repos avant l'enregistrement automatique (defaut 2000)\n";
    sys_write(2, u, sizeof u - 1);
}
static s32 nombre(const char *s, s32 min, s32 max) {
    s32 v = 0;
    if (!*s) return -1;
    for (; *s; s++) { if (*s < '0' || *s > '9' || v > 100000) return -1; v = v * 10 + *s - '0'; }
    return v < min || v > max ? -1 : v;
}

int c_main(long *sp) {
    int argc = (int)sp[0], i, rc, fifo, touches; long r;
    char **argv = (char **)(sp + 1);
    const char *f = "/tmp/e60_tsp.fifo", *dev;
    g_envp = argv + argc + 1;
    for (i = 1; i < argc; i += 2) {
        const char *o = argv[i], *v = i + 1 < argc ? argv[i + 1] : ""; s32 n; ulong k;
        if (!*v) { usage(); return 1; }
        if (streq(o, "--fifo")) f = v;
        else if (streq(o, "--dossier") && slen(v) < 200) dossier = v;
        else if (streq(o, "--intervalle") && (n = nombre(v, 10, 1000)) >= 0) opt_intervalle = (u32)n;
        else if (streq(o, "--rattrapage") && (n = nombre(v, 0, 10000)) >= 0) opt_rattrapage = (u32)n;
        else if (streq(o, "--repos") && (n = nombre(v, 200, 60000)) >= 0) opt_repos = (u32)n;
        else if (streq(o, "--strategie")) {
            strat = 0;
            for (k = 0; k < sizeof STRATEGIES / sizeof *STRATEGIES; k++) if (streq(v, STRATEGIES[k].nom)) strat = &STRATEGIES[k];
            if (!strat) { usage(); return 1; }
        } else { usage(); return 1; }
    }
    signaux_bloquer();
    if (mainapp_tourne()) { dire("MainApp tourne : refus de dessiner"); return 5; }
    r = sys_open(f, O_RDWR | O_NONBLOCK, 0);        /* O_RDWR : jamais de fin de fichier */
    if (is_err(r)) { dire_err("FIFO du stylet absente", r); return 3; }
    fifo = (int)r;
    if ((rc = ecran_ouvrir())) return rc;
    dev = getenv_("NOTES_E60_EVENT");
    r = sys_open(dev ? dev : "/dev/input/event0", (dev ? O_RDWR : O_RDONLY) | O_NONBLOCK, 0);
    touches = is_err(r) ? -1 : (int)r;
    if (touches < 0) dire_err("boutons indisponibles (stylet seul)", r);
    l_s("notes_e60: strategie "); l_s(strat->nom); l_s(", intervalle "); l_n((s32)opt_intervalle);
    l_s(" ms, rattrapage "); l_n((s32)opt_rattrapage); l_s(" ms, dossier "); l_s(dossier); l_fin();

    crc_init();
    if (!pages_lister()) page_inserer(1);
    ipage = npages - 1;                              /* derniere page */
    memset(ui, 0xFF, sizeof ui);
    page_charger(); barre_dessiner();
    afficher_plein();
    rc = boucle(fifo, touches);
    trait_finir();
    if (quitter != 2 && !sauver_direct()) rc = 4;
    if (quitter == 2) { fils_attendre(1); rc = 4; }
    ecran_fin();                                     /* eFULL synchrone : plus rien en cours */
    stats_dire();
    l_s("notes_e60: fin, code "); l_n(rc); l_fin();
    return rc;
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
