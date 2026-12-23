/*
 * affiche_e60 - affichage direct de pages envoyees par un ordinateur (Samsung E60, pilote s3c_epd)
 * Cible : S5PC100 (Cortex-A8), Linux 2.6.29.4, ARM EABI. Aucune libc : appels systeme directs
 * (d'apres notes_e60). Lance par lancer_affiche.sh, jamais directement.
 *
 * Usage : affiche_e60 DOSSIER        (DOSSIER = /tmp/affiche_e60, en memoire vive)
 *   DOSSIER/courant        lien symbolique dont la CIBLE est le texte "LOT N" (N pages) ; pose par
 *                          renommage par le lanceur, relu 4 fois par seconde
 *   DOSSIER/lot.LOT/pNNNN.raw   pages deja validees par le lanceur (240000 octets)
 *   DOSSIER/etat           lien symbolique, cible "LOT I N REFUSE" : page I/N reellement affichee ;
 *                          REFUSE = dernier lot illisible (0 = aucun)
 * Des liens plutot que des fichiers : creation et renommage atomiques, et aucun bloc de /tmp
 * consomme, donc tout continue de marcher quand /tmp est plein.
 *
 * AFFICHAGE : uniquement eFULL synchrone, plein ecran (seule combinaison verifiee des le premier
 * essai, 948 ms). Un seul mmap de /dev/fb0 (le pilote lit l'image a l'adresse du dernier mmap).
 * Les touches recues pendant un rafraichissement sont toutes lues avant le suivant : N appuis
 * donnent un seul rafraichissement, sur la page finale.
 *
 * REGLE : ne jamais dessiner pendant que MainApp tourne (liseuse figee, constate). /proc est relu
 * juste avant chaque dessin et toutes les 500 ms ; s'il est illisible, on considere que MainApp
 * tourne. Rien n'est dessine en sortant dans ce cas.
 *
 * Si le lanceur disparait (kill -9), le programme se remplace par "lancer_affiche.sh secours", qui
 * relance MainApp. Aucun fichier hors de DOSSIER, /dev et /proc n'est ouvert.
 *
 * Codes de sortie : 0 quitter (bouton ou SIGTERM), 1 usage, 2 ecran, 3 boutons, 5 MainApp tourne.
 */
typedef unsigned char      u8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef int                s32;
typedef unsigned long      ulong;
typedef unsigned long long u64;

#define NR_exit           1
#define NR_read           3
#define NR_write          4
#define NR_open           5
#define NR_close          6
#define NR_unlink         10
#define NR_execve         11
#define NR_lseek          19
#define NR_rename         38
#define NR_ioctl          54
#define NR_getppid        64
#define NR_symlink        83
#define NR_readlink       85
#define NR_poll           168
#define NR_rt_sigaction   174
#define NR_rt_sigprocmask 175
#define NR_rt_sigpending  176
#define NR_mmap2          192
#define NR_getdents64     217
#define NR_clock_gettime  263

#define O_RDONLY    0
#define O_RDWR      2
#define O_NONBLOCK  04000
#define O_DIRECTORY 040000      /* valeurs ARM */
#define O_NOFOLLOW  0100000
#define O_CLOEXEC   02000000
#define EINTR   4
#define EAGAIN  11
#define ENOENT  2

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
static long sys_read(int fd, void *b, ulong n)     { return sys3(NR_read, fd, (long)b, (long)n); }
static long sys_open(const char *p, int fl)        { return sys3(NR_open, (long)p, fl | O_CLOEXEC, 0); }
static long sys_close(int fd)                      { return sys1(NR_close, fd); }
static long sys_ioctl(int fd, ulong req, void *a)  { return sys3(NR_ioctl, fd, (long)req, (long)a); }
struct pollfd { int fd; short events, revents; };
#define POLLIN   1
#define POLLERR  8
#define POLLNVAL 32
static int is_err(long r) { return (ulong)r >= (ulong)-4095; }

void *memset(void *d, int c, ulong n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, ulong n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }
/* libgcc (__aeabi_idiv0) reference raise() : jamais appele (pas de division par zero) */
int raise(int sig);
int raise(int sig) { (void)sig; return 0; }

static ulong slen(const char *s) { ulong n = 0; while (s[n]) n++; return n; }
static int scat(char *d, int n, const char *s) { while (*s) d[n++] = *s++; d[n] = 0; return n; }
static int snum(char *d, int n, u32 v, int zeros) {     /* v en decimal, au moins "zeros" chiffres */
    char b[12]; int k = 0;
    do { b[k++] = (char)('0' + v % 10); v /= 10; } while (v || k < zeros);
    while (k) d[n++] = b[--k];
    d[n] = 0;
    return n;
}

/* ---- journal (stderr, redirige par le lanceur vers la memoire vive) ---- */
static char lbuf[300];
static int ln;
static void l_s(const char *s) { while (*s && ln < (int)sizeof lbuf - 2) lbuf[ln++] = *s++; }
static void l_n(s32 v) { char b[14]; int n = 0; if (v < 0) { b[n++] = '-'; v = -v; } snum(b, n, (u32)v, 1); l_s(b); }
static void l_fin(void) { lbuf[ln++] = '\n'; sys3(NR_write, 2, (long)lbuf, ln); ln = 0; }
static void dire(const char *s) { l_s("affiche_e60: "); l_s(s); l_fin(); }
static void dire_err(const char *s, long r) { l_s("affiche_e60: "); l_s(s); l_s(", errno "); l_n((s32)-r); l_fin(); }

static u32 now_ms(void) {
    struct { long sec, nsec; } t = {0, 0};
    sys3(NR_clock_gettime, 1 /* CLOCK_MONOTONIC */, (long)&t, 0);
    return (u32)t.sec * 1000u + (u32)t.nsec / 1000000u;
}

/* ---- signaux : bloques, sondes par rt_sigpending (comme notes_e60 et tsp2ev) ---- */
#define SIGBIT(s) (1u << ((s) - 1))
#define SIGNAUX_ARRET (SIGBIT(2) | SIGBIT(3) | SIGBIT(15))      /* INT QUIT TERM */
static void signaux(int bloquer) {
    static const int s[] = {2, 3, 15};
    u32 set[2], dfl[5] = {0, 0, 0, 0, 0}; int i;
    for (i = 0; bloquer && i < 3; i++) sys6(NR_rt_sigaction, s[i], (long)dfl, 0, 8, 0, 0);
    set[0] = SIGNAUX_ARRET | SIGBIT(1) | SIGBIT(13);            /* + HUP, PIPE */
    set[1] = 0;
    sys6(NR_rt_sigprocmask, bloquer ? 0 : 1, (long)set, 0, 8, 0, 0);
}
static int arret_demande(void) {
    u32 set[2] = {0, 0};
    if (is_err(sys3(NR_rt_sigpending, (long)set, 8, 0))) return 0;
    return (set[0] & SIGNAUX_ARRET) != 0;
}

/* ---- MainApp : lecture seule de /proc ; en cas de doute, "il tourne" ---- */
struct dirent64 { u64 ino; long long off; u16 reclen; u8 type; char name[]; };
static int mainapp_tourne(void) {
    static u64 dbuf[512]; long d = sys_open("/proc", O_RDONLY | O_DIRECTORY), n; int trouve = 0, vus = 0;
    if (is_err(d)) { dire_err("/proc illisible", d); return 1; }
    while ((n = sys3(NR_getdents64, d, (long)dbuf, sizeof dbuf)) > 0) {
        long o = 0;
        while (o < n) {
            struct dirent64 *e = (struct dirent64 *)((char *)dbuf + o);
            static const char m[] = "(MainApp) ";
            char p[300], b[64]; long f, k; int i = 0, j = 0;
            o += e->reclen;
            if (e->name[0] < '1' || e->name[0] > '9') continue;
            scat(p, scat(p, scat(p, 0, "/proc/"), e->name), "/stat");
            if (is_err(f = sys_open(p, O_RDONLY))) continue;            /* processus disparu */
            k = sys_read((int)f, b, sizeof b - 1); sys_close((int)f);
            if (k <= 0) continue;
            b[k] = 0; vus++;
            while (b[i] && b[i] != '(') i++;
            while (m[j] && b[i + j] == m[j]) j++;
            if (!m[j] && b[i + j] != 'Z' && b[i + j] != 'X') trouve = 1;
        }
    }
    sys_close((int)d);
    return trouve || n < 0 || !vus;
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
struct epd_control_data {
    u16 x, y, data_x, data_y, dfmt, width, height;
    u8 erase_flag, buf_index, async_mtd, overlap_check, update_only;
    int type;                                           /* 0 = eFULL */
};
_Static_assert(sizeof(struct epd_control_data) == 24, "taille epd_control_data");
_Static_assert(__builtin_offsetof(struct epd_control_data, type) == 20, "type");
#define FBIO_EPD_LD_UPD_ONE_GO 0x4004405aUL

#define W       600
#define H       800
#define LL      300
#define FBSIZE  (LL * H)
#define MAX_PAGES 60

static u8 ui[FBSIZE] __attribute__((aligned(4)));       /* image preparee : page lue ou message */
static u8 *fb;
static int fb_fd = -1;

static int ecran_ouvrir(void) {
    struct fb_var_screeninfo v; struct fb_fix_screeninfo f; long r;
    r = sys_open("/dev/fb0", O_RDWR);
    if (is_err(r)) { dire_err("ouverture de l'ecran impossible", r); return 2; }
    fb_fd = (int)r;
    memset(&v, 0, sizeof v); memset(&f, 0, sizeof f);
    if (is_err(sys_ioctl(fb_fd, FBIOGET_VSCREENINFO, &v)) || is_err(sys_ioctl(fb_fd, FBIOGET_FSCREENINFO, &f))) {
        dire("ioctl FBIOGET_*SCREENINFO en echec"); return 2;
    }
    if (v.xres != W || v.yres != H || v.bits_per_pixel != 4 || f.line_length != LL || f.smem_len < FBSIZE) {
        dire("geometrie inattendue (attendu 600x800 4bpp ligne 300), refus"); return 2;
    }
    r = sys6(NR_mmap2, 0, FBSIZE, 3 /* RW */, 1 /* SHARED */, fb_fd, 0);
    if (is_err(r)) { dire_err("mmap de l'ecran en echec", r); return 2; }
    fb = (u8 *)r;
    return 0;
}
/* affiche ui : 0, 5 si MainApp est la (rien n'est touche), 2 si l'ecran refuse */
static int afficher(void) {
    struct epd_control_data d; u32 t; long r; ulong i;
    if (mainapp_tourne()) { dire("MainApp tourne : rien n'est dessine"); return 5; }
    for (i = 0; i < FBSIZE / 4; i++) ((u32 *)(void *)fb)[i] = ((const u32 *)(const void *)ui)[i];
    memset(&d, 0, sizeof d);
    d.width = W; d.height = H; d.dfmt = 2; d.erase_flag = 1;
    t = now_ms();
    r = sys_ioctl(fb_fd, FBIO_EPD_LD_UPD_ONE_GO, &d);
    if (is_err(r)) { dire_err("ioctl FBIO_EPD_LD_UPD_ONE_GO en echec", r); return 2; }
    l_s("affiche_e60: eFULL "); l_n((s32)(now_ms() - t)); l_s(" ms"); l_fin();
    return 0;
}

/* ---- textes (attente et sortie) : fonctions de notes_e60 ---- */
static inline void px(int x, int y) { ui[y * LL + (x >> 1)] &= (x & 1) ? 0xF0 : 0x0F; }
#include "police.h"
static int car(const u8 **ps) {         /* UTF-8 -> Latin-1 */
    const u8 *s = *ps; int c = *s;
    if (!c) return 0;
    if (c >= 0xC0 && (s[1] & 0xC0) == 0x80) { *ps = s + 2; return (((c & 0x1F) << 6) | (s[1] & 0x3F)) & 255; }
    *ps = s + 1; return c;
}
static void texte(const struct police *f, int y, const char *t) {       /* centre */
    const u8 *s = (const u8 *)t; int c, x = 0, i, j;
    while ((c = car(&s))) x += f->g[c].adv;
    x = (W - x) / 2; s = (const u8 *)t;
    while ((c = car(&s))) {
        const struct glyphe *g = &f->g[c];
        const u8 *b = f->bits + g->off;
        for (j = 0; j < g->h; j++, b += (g->w + 7) / 8)
            for (i = 0; i < g->w; i++) {
                int X = x + g->bx + i, Y = y + g->by + j;
                if ((b[i >> 3] >> (7 - (i & 7)) & 1) && X >= 0 && X < W && Y >= 0 && Y < H) px(X, Y);
            }
        x += g->adv;
    }
}
static int message(const char *a, const char *b) {
    memset(ui, 0xFF, sizeof ui);
    texte(&police_moyen, 370, a); texte(&police_petit, 410, b);
    return afficher();
}

/* ================================ lots ====================================== */
static const char *dossier;
static u32 lot, nb, page_i, refuse;             /* lot 0 = aucun (ecran d'attente) */

static int nombre(const char **s, u32 *v) {     /* decimal, 9 chiffres au plus ; 0 = OK */
    int k = 0; *v = 0;
    while (**s >= '0' && **s <= '9' && k < 9) { *v = *v * 10 + (u32)(*(*s)++ - '0'); k++; }
    return k ? 0 : -1;
}
/* lit DOSSIER/courant ; 0 et *l, *n si une demande bien formee existe */
static int courant_lire(u32 *l, u32 *n) {
    char p[160], b[40]; const char *s = b; long r;
    scat(p, scat(p, 0, dossier), "/courant");
    r = sys3(NR_readlink, (long)p, (long)b, sizeof b - 1);
    if (is_err(r)) return -1;
    b[r] = 0;
    if (nombre(&s, l) || *s++ != ' ' || nombre(&s, n) || *s || !*l || !*n || *n > MAX_PAGES) return -1;
    return 0;
}
static long page_ouvrir(u32 l, u32 i) {         /* descripteur, ou erreur si la taille est fausse */
    char p[200]; int n; long f, t;
    n = scat(p, scat(p, 0, dossier), "/lot."); n = snum(p, n, l, 1);
    n = scat(p, n, "/p"); n = snum(p, n, i, 4); scat(p, n, ".raw");
    f = sys_open(p, O_RDONLY | O_NOFOLLOW);
    if (is_err(f)) return f;
    t = sys3(NR_lseek, f, 0, 2);
    if (t != FBSIZE || sys3(NR_lseek, f, 0, 0)) { sys_close((int)f); return -5; }
    return f;
}
static int page_lire(u32 l, u32 i) {            /* page -> ui ; 0 = OK (sinon ui est a refaire) */
    long f = page_ouvrir(l, i), r = 0; ulong k = 0;
    if (is_err(f)) { dire_err("page illisible", f); return -1; }
    while (k < FBSIZE && (r = sys_read((int)f, ui + k, FBSIZE - k)) > 0) k += (ulong)r;
    sys_close((int)f);
    if (k != FBSIZE) { dire_err("page tronquee", r); return -1; }
    return 0;
}
static void etat_ecrire(void) {
    char a[160], b[160], v[60]; int n; long r;
    n = snum(v, 0, lot, 1); n = scat(v, n, " "); n = snum(v, n, page_i, 1); n = scat(v, n, " ");
    n = snum(v, n, nb, 1); n = scat(v, n, " "); snum(v, n, refuse, 1);
    scat(a, scat(a, 0, dossier), "/etat.neuf"); scat(b, scat(b, 0, dossier), "/etat");
    sys1(NR_unlink, (long)a);
    r = sys3(NR_symlink, (long)v, (long)a, 0);
    if (!is_err(r)) r = sys3(NR_rename, (long)a, (long)b, 0);
    if (is_err(r)) dire_err("etat non ecrit", r);
}

/* ---- boutons (docs/boutons.md) ---- */
struct input_event { u32 sec, usec; u16 type, code; s32 value; };
_Static_assert(sizeof(struct input_event) == 16, "taille input_event");
#define EV_KEY    1
#define K_HAUT    2
#define K_RETOUR  3
#define K_ENTREE  10
#define K_SUIV    11
#define K_GAUCHE  18
#define K_PREC    19
#define K_DROITE  26
#define K_ACCUEIL 33
#define K_BAS     34
#define REBOND    60            /* ms : second appui de la meme touche, plus proche = rebond */
static int quitter, rafraichir; /* demandes issues des boutons */
static s32 deplacement;
static int boutons_lire(int fd) {
    static u32 t_code, t_ms; struct input_event ev[16]; long r; int i;
    while ((r = sys_read(fd, ev, sizeof ev)) >= 16) {
        for (i = 0; i < r / 16; i++) {
            u32 t = ev[i].sec * 1000u + ev[i].usec / 1000u, c = ev[i].code;
            if (ev[i].type != EV_KEY || ev[i].value != 1) continue;     /* ni maintien ni relachement */
            if (c == t_code && t - t_ms < REBOND) { t_ms = t; continue; }
            t_code = c; t_ms = t;
            if (c == K_SUIV || c == K_BAS || c == K_DROITE) deplacement = 1;
            else if (c == K_PREC || c == K_HAUT || c == K_GAUCHE) deplacement = -1;
            else if (c == K_ENTREE) rafraichir = 1;
            else if (c == K_RETOUR || c == K_ACCUEIL) quitter = 1;
            if (deplacement && lot) {   /* borne a chaque appui : pas de "reserve" en fin de lot */
                if (deplacement > 0 && page_i < nb) page_i++;
                if (deplacement < 0 && page_i > 1) page_i--;
            }
            deplacement = 0;
        }
    }
    return r == 0 || r == -EAGAIN || r == -EINTR || r > 0 ? 0 : -1;
}

static int accueil(void) { return message("Affichage direct : en attente d'une page", "Retour ou Accueil : quitter"); }

static int orphelin;
static int boucle(int touches, long pere) {
    u32 vu = 0, t_mainapp = now_ms(); int rc;
    for (;;) {
        struct pollfd p; long r; u32 l, n, avant = page_i;
        if (arret_demande()) { dire("signal d'arret recu"); return 0; }
        if (pere == 1 || sys1(NR_getppid, 0) != pere) { dire("le lanceur a disparu"); orphelin = 1; return 0; }
        if (now_ms() - t_mainapp >= 500) {
            if (mainapp_tourne()) { dire("MainApp est revenu : arret immediat, sans dessiner"); return 5; }
            t_mainapp = now_ms();
        }
        /* nouveau lot : toutes les pages doivent s'ouvrir avec la bonne taille */
        if (!courant_lire(&l, &n) && l != vu) {
            u32 i, bon = 1;
            vu = l;
            for (i = 1; i <= n && bon; i++) {
                long f = page_ouvrir(l, i);
                if (is_err(f)) bon = 0; else sys_close((int)f);
            }
            if (bon && !page_lire(l, 1)) {
                l_s("affiche_e60: lot "); l_n((s32)l); l_s(", "); l_n((s32)n); l_s(" page(s)"); l_fin();
                if ((rc = afficher())) return rc;
                lot = l; nb = n; page_i = 1; etat_ecrire();
            } else {
                l_s("affiche_e60: lot "); l_n((s32)l); l_s(" illisible, affichage conserve"); l_fin();
                if (!lot && (rc = accueil())) return rc;
                refuse = l; etat_ecrire();
            }
            continue;
        }
        p.fd = touches; p.events = POLLIN; p.revents = 0;
        r = sys3(NR_poll, (long)&p, 1, 250);
        if (is_err(r) && r != -EINTR) { dire_err("poll en echec", r); return 3; }
        if (r > 0 && ((p.revents & (POLLERR | POLLNVAL)) || boutons_lire(touches))) {
            dire("boutons en erreur : on ne pourrait plus quitter"); return 3;
        }
        if (quitter) { dire("bouton quitter"); return 0; }
        if (lot && (page_i != avant || rafraichir)) {
            if (page_lire(lot, page_i)) page_i = avant;
            else { if ((rc = afficher())) return rc; etat_ecrire(); }
        }
        rafraichir = 0;
    }
}

int c_main(long *sp) {
    int argc = (int)sp[0], rc, touches; long r, pere; u32 l, n;
    char **argv = (char **)(sp + 1), **envp = argv + argc + 1;
    if (argc != 2 || argv[1][0] != '/' || slen(argv[1]) > 100) {
        dire("usage : affiche_e60 DOSSIER   (a lancer par lancer_affiche.sh, MainApp arrete)"); return 1;
    }
    dossier = argv[1];
    signaux(1);
    pere = sys1(NR_getppid, 0);
    if (mainapp_tourne()) { dire("MainApp tourne : refus de dessiner"); return 5; }
    r = sys_open("/dev/input/event0", O_RDONLY | O_NONBLOCK);
    if (is_err(r)) { dire_err("boutons indisponibles, on ne pourrait pas quitter", r); return 3; }
    touches = (int)r;
    if ((rc = ecran_ouvrir())) return rc;
    if (courant_lire(&l, &n)) {         /* aucun lot en attente : ecran d'accueil */
        if ((rc = accueil())) return rc;
        etat_ecrire();
    } else {                            /* un blanc d'abord : efface les traces de l'ecran precedent */
        memset(ui, 0xFF, sizeof ui);
        if ((rc = afficher())) return rc;
    }
    rc = boucle(touches, pere);
    if (rc == 0) message("Retour à l'interface Samsung...", "");    /* verifie MainApp lui-meme */
    l_s("affiche_e60: fin, code "); l_n(rc); l_fin();
    if (orphelin) {
        char p[160]; char *a[4];
        scat(p, scat(p, 0, dossier), "/lancer_affiche.sh");
        a[0] = "sh"; a[1] = p; a[2] = "secours"; a[3] = 0;
        signaux(0);
        dire_err("relance de MainApp par le secours en echec", sys3(NR_execve, (long)"/bin/sh", (long)a, (long)envp));
    }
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
