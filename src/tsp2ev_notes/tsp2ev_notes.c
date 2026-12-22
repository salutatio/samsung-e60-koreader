/*
 * tsp2ev - lecture du stylet (numeriseur Hanwang) du Samsung E60
 * Cible : Samsung S5PC100 (Cortex-A8), Linux 2.6.29.4, ARM EABI
 * (CONFIG_AEABI=y, pas d'OABI). Aucune libc : appels systeme directs
 * (svc #0, numero dans r7), comme epdtest.
 *
 * Pilote : s5pc100_tsp.c (source GPL Samsung)
 *   /dev/ttySAC2       UART2 vers le numeriseur (IRQ demandee a l'ouverture du tty)
 *   /dev/input/s5p_tsp char 215,1 ; read() rend des enregistrements de 16 octets
 *                      {int x; int y; int pr; int gomme;}, ne bloque jamais (0 = file vide)
 *   ioctl 3 = SET_TOUCHSCREEN (int *type, 1 = eHANWANG_6), ioctl 5 = BEGIN_PARSER
 *   (cree le thread noyau ktouchparserd), ioctl 6 = END_PARSER : JAMAIS appele ici.
 *
 * DANGERS (voir NOTES.md) :
 *   - open(s5p_tsp) reinitialise les files ET les tetes de files d'attente ;
 *   - release (dernier close d'une description ouverte) appelle TOUJOURS
 *     end_parser_thread -> wait_for_completion : sans thread, le processus
 *     qui ferme reste bloque pour toujours (etat D).
 * Politique : tsp2ev n'ouvre les peripheriques QUE si personne d'autre ne les
 * tient et qu'aucun ktouchparserd n'existe (situation B) ; il demarre alors
 * son propre thread et ne ferme qu'apres avoir verifie que ce thread tourne.
 *
 * VERSION POUR NOTES (derivee de src/tsp2ev/tsp2ev.c) : deux options de --fifo en plus,
 * placees APRES le chemin. Sans elles, le comportement est celui de l'original.
 *   --gomme        signale la gomme physique : EV_KEY BTN_TOOL_RUBBER 1/0 avant le contact ;
 *                  un changement de bout en cours de contact produit un relachement.
 *   --periode MS   attente entre deux lectures a vide (1..50, defaut 15)
 *
 * Modes :
 *   tsp2ev --verifier              lecture seule (/proc), n'ouvre aucun peripherique
 *   tsp2ev --afficher [secondes]   affiche les enregistrements (defaut 20 s)
 *   tsp2ev --fifo [chemin]         demon : evenements input_event dans une FIFO
 *                                  (defaut /tmp/e60_tsp.fifo)
 *
 * Appels systeme (numeros ARM EABI, verifies dans asm/unistd-eabi.h) :
 *   exit 1, read 3, write 4, open 5, close 6, unlink 10, mknod 14, getpid 20,
 *   ioctl 54, readlink 85, getdents64 217, nanosleep 162,
 *   rt_sigaction 174, rt_sigprocmask 175, rt_sigpending 176, lstat64 196,
 *   clock_gettime 263.
 *
 * Compile aussi sur le PC hote avec -DTEST_HOTE : seule la traduction
 * enregistrement -> input_event est alors compilee, avec un main() de test.
 */
typedef unsigned char      u8;
typedef unsigned short     u16;
typedef unsigned int       u32;
typedef int                s32;
typedef unsigned long      ulong;
typedef unsigned long long u64;

/* ======================= traduction (commune hote/cible) ================== */

#define SCR_W 600
#define SCR_H 800
#define RELEASE_TIMEOUT_MS 100

#define EV_SYN 0x00
#define EV_ABS 0x03
#define SYN_REPORT   0x00
#define ABS_X        0x00
#define ABS_Y        0x01
#define ABS_PRESSURE 0x18
#define EV_KEY 0x01
#define BTN_TOOL_RUBBER 0x141
#define EV_MAX_REC 7      /* evenements au plus par enregistrement */

struct tsp_rec { s32 x, y, pr, eraser; };            /* format du pilote */
struct input_event { u32 sec, usec; u16 type, code; s32 value; };  /* linux/input.h, ARM 32 bits */
_Static_assert(sizeof(struct tsp_rec) == 16, "taille tsp_rec");
_Static_assert(sizeof(struct input_event) == 16, "taille input_event");

struct tr_state {
    int down;          /* contact en cours (evenement pression > 0 emis) */
    s32 x, y, pr;      /* dernieres valeurs emises */
    u32 last_ms;       /* instant (monotone, ms) du dernier point avec pr > 0 */
    int eraser_on;     /* 1 = option --gomme */
    int eraser;        /* dernier etat de gomme emis */
};

static s32 clamp(s32 v, s32 lo, s32 hi) { return v < lo ? lo : (v > hi ? hi : v); }

static int ev_put(struct input_event *o, int n, u16 type, u16 code, s32 value) {
    o[n].sec = 0; o[n].usec = 0; o[n].type = type; o[n].code = code; o[n].value = value;
    return n + 1;
}

/* Relachement : ABS_PRESSURE 0 + SYN. Rend le nombre d'evenements (0 ou 2). */
static int tr_release(struct tr_state *s, struct input_event *o) {
    int n = 0;
    if (!s->down) return 0;
    n = ev_put(o, n, EV_ABS, ABS_PRESSURE, 0);
    n = ev_put(o, n, EV_SYN, SYN_REPORT, 0);
    s->down = 0; s->pr = 0;
    return n;
}

/* Un enregistrement du pilote -> 0..EV_MAX_REC evenements dans o[]. */
static int tr_record(struct tr_state *s, const struct tsp_rec *r, u32 now_ms, struct input_event *o) {
    int n = 0, k;
    s32 x, y, pr;
    if (r->pr <= 0) {                      /* survol ou stylet leve */
        return tr_release(s, o);           /* rien si pas de contact (survol ignore) */
    }
    x = clamp(r->x, 0, SCR_W - 1);
    y = clamp(r->y, 0, SCR_H - 1);
    pr = clamp(r->pr, 1, 1023);
    /* releve perdu (files videes apres un rafraichissement complet) suivi d'un
     * nouveau contact sans passage par le test de delai : on relache d'abord */
    if (s->down && (u32)(now_ms - s->last_ms) >= RELEASE_TIMEOUT_MS)
        n = tr_release(s, o);
    if (s->eraser_on && (r->eraser != 0) != s->eraser) {
        if (s->down) n = tr_release(s, o);
        s->eraser = r->eraser != 0;
        n = ev_put(o, n, EV_KEY, BTN_TOOL_RUBBER, s->eraser);
    }
    s->last_ms = now_ms;
    k = n;
    if (!s->down || x != s->x) n = ev_put(o, n, EV_ABS, ABS_X, x);
    if (!s->down || y != s->y) n = ev_put(o, n, EV_ABS, ABS_Y, y);
    if (!s->down || pr != s->pr) n = ev_put(o, n, EV_ABS, ABS_PRESSURE, pr);
    if (n > k) n = ev_put(o, n, EV_SYN, SYN_REPORT, 0);
    s->down = 1; s->x = x; s->y = y; s->pr = pr;
    return n;
}

/* A appeler quand la file du pilote est vide : relachement synthetique si
 * contact sans point depuis RELEASE_TIMEOUT_MS. */
static int tr_timeout(struct tr_state *s, u32 now_ms, struct input_event *o) {
    if (s->down && (u32)(now_ms - s->last_ms) >= RELEASE_TIMEOUT_MS) return tr_release(s, o);
    return 0;
}

#ifdef TEST_HOTE
/* =========================== test unitaire hote ============================ */
#include <stdio.h>
static void show(const char *what, u32 t, struct input_event *o, int n) {
    int i;
    printf("t=%4u ms %-34s ->", t, what);
    if (!n) printf(" (rien)");
    for (i = 0; i < n; i++) {
        if (o[i].type == EV_SYN) printf(" SYN");
        else if (o[i].type == EV_KEY) printf(" GOMME=%d", o[i].value);
        else printf(" %s=%d", o[i].code == ABS_X ? "X" : o[i].code == ABS_Y ? "Y" : "P", o[i].value);
    }
    printf("\n");
}
static int total_bad;
static void rec(struct tr_state *s, u32 t, s32 x, s32 y, s32 pr, s32 er, const char *what, int expect) {
    struct tsp_rec r; struct input_event o[EV_MAX_REC]; int n; char lab[80];
    r.x = x; r.y = y; r.pr = pr; r.eraser = er;
    n = tr_record(s, &r, t, o);
    snprintf(lab, sizeof lab, "rec(%d,%d,pr=%d,g=%d) %s", x, y, pr, er, what);
    show(lab, t, o, n);
    if (n != expect) { printf("   ECHEC : %d evenements, attendu %d\n", n, expect); total_bad++; }
}
static void tmo(struct tr_state *s, u32 t, int expect) {
    struct input_event o[EV_MAX_REC]; int n = tr_timeout(s, t, o);
    show("file vide (test delai)", t, o, n);
    if (n != expect) { printf("   ECHEC : %d evenements, attendu %d\n", n, expect); total_bad++; }
}
int main(void) {
    struct tr_state s = {0, 0, 0, 0, 0, 0, 0};
    rec(&s, 0,   100, 200, 0, 0,    "survol", 0);
    rec(&s, 10,  101, 201, 0, 0,    "survol", 0);
    tmo(&s, 20, 0);
    rec(&s, 30,  102, 202, 350, 0,  "appui", 4);
    rec(&s, 40,  102, 202, 350, 0,  "immobile identique", 0);
    rec(&s, 50,  110, 202, 360, 0,  "deplacement X + pression", 3);
    rec(&s, 60,  110, 230, 360, 0,  "deplacement Y", 2);
    tmo(&s, 100, 0);
    rec(&s, 110, 110, 230, 0, 0,    "leve (pr=0)", 2);
    rec(&s, 120, 111, 231, 0, 0,    "survol apres leve", 0);
    rec(&s, 200, 650, 900, 2000, 4, "appui hors bornes + gomme", 4);
    rec(&s, 210, -5, -7, 500, 0,    "valeurs negatives", 4);
    tmo(&s, 250, 0);
    tmo(&s, 310, 2);    /* 100 ms sans point : releve perdu */
    tmo(&s, 400, 0);
    rec(&s, 500, 300, 400, 200, 0,  "nouvel appui", 4);
    rec(&s, 700, 10, 10, 200, 0,    "appui 200 ms plus tard sans test", 6);
#ifdef TEST_GOMME
    rec(&s, 710, 10, 10, 0, 0,      "leve", 2);
    s.eraser_on = 1;
    printf("-- option --gomme\n");
    rec(&s, 800, 50, 50, 200, 4,    "appui gomme", 5);
    rec(&s, 805, 52, 50, 200, 4,    "deplacement gomme", 2);
    rec(&s, 810, 52, 50, 200, 0,    "bout change en contact", 7);
    rec(&s, 815, 52, 50, 0, 0,      "leve", 2);
    rec(&s, 900, 60, 50, 200, 0,    "appui plume, pas de GOMME", 4);
    rec(&s, 1100, 70, 70, 200, 4,   "releve perdu puis gomme", 7);
#endif
    printf("%s (%d echec(s))\n", total_bad ? "TEST ECHOUE" : "TEST REUSSI", total_bad);
    return total_bad ? 1 : 0;
}
#else
/* ============================ programme ARM ================================= */

#define NR_exit           1
#define NR_read           3
#define NR_write          4
#define NR_open           5
#define NR_close          6
#define NR_unlink         10
#define NR_mknod          14
#define NR_getpid         20
#define NR_ioctl          54
#define NR_readlink       85
#define NR_nanosleep      162
#define NR_rt_sigaction   174
#define NR_rt_sigprocmask 175
#define NR_rt_sigpending  176
#define NR_lstat64        196
#define NR_getdents64     217
#define NR_clock_gettime  263

#define O_RDONLY    0
#define O_RDWR      2
#define O_NOCTTY    00400
#define O_NONBLOCK  04000
#define O_DIRECTORY 040000      /* valeur ARM */
#define S_IFMT      0170000
#define S_IFIFO     0010000
#define EINTR  4
#define EAGAIN 11
#define EEXIST 17
#define CLOCK_MONOTONIC 1
#define SIG_BLOCK 0
#define SIGHUP 1
#define SIGINT 2
#define SIGQUIT 3
#define SIGPIPE 13
#define SIGTERM 15

/* ioctl du pilote s5p_tsp : numeros bruts (pas d'encodage _IO) */
#define TSP_SET_TOUCHSCREEN 3
#define TSP_BEGIN_PARSER    5
/* 6 = END_PARSER : volontairement non defini, ne jamais l'appeler */

/* chemins redefinissables uniquement pour les tests sur PC (build.sh test) */
#ifndef DEV_TTY_PATH
#define DEV_TTY_PATH "/dev/ttySAC2"
#define DEV_TSP_PATH "/dev/input/s5p_tsp"
#define TOUCH_CONF_PATH "/root/touch_type.conf"
#endif
static const char DEV_TTY[] = DEV_TTY_PATH;
static const char DEV_TSP[] = DEV_TSP_PATH;
static const char TOUCH_CONF[] = TOUCH_CONF_PATH;
static const char THREAD_NAME[] = "ktouchparserd";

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
static long sys4(long n, long a, long b, long c, long d) {
    register long r7 __asm__("r7") = n;
    register long r0 __asm__("r0") = a;
    register long r1 __asm__("r1") = b;
    register long r2 __asm__("r2") = c;
    register long r3 __asm__("r3") = d;
    __asm__ volatile("svc #0" : "+r"(r0) : "r"(r7), "r"(r1), "r"(r2), "r"(r3) : "memory");
    return r0;
}

static __attribute__((noreturn)) void sys_exit(int code) { for (;;) sys1(NR_exit, code); }
static long sys_read(int fd, void *b, ulong n)        { return sys3(NR_read, fd, (long)b, (long)n); }
static long sys_write(int fd, const void *b, ulong n) { return sys3(NR_write, fd, (long)b, (long)n); }
static long sys_open(const char *p, int fl)           { return sys3(NR_open, (long)p, fl, 0); }
static long sys_close(int fd)                          { return sys1(NR_close, fd); }
static long sys_unlink(const char *p)                  { return sys1(NR_unlink, (long)p); }
static long sys_mknod(const char *p, u32 mode, u32 dev){ return sys3(NR_mknod, (long)p, (long)mode, (long)dev); }
static long sys_getpid(void)                           { return sys1(NR_getpid, 0); }
static long sys_ioctl(int fd, ulong req, void *arg)    { return sys3(NR_ioctl, fd, (long)req, (long)arg); }
static long sys_readlink(const char *p, char *b, ulong n) { return sys3(NR_readlink, (long)p, (long)b, (long)n); }
static long sys_getdents64(int fd, void *b, ulong n)   { return sys3(NR_getdents64, fd, (long)b, (long)n); }
static long sys_lstat64(const char *p, void *st)       { return sys3(NR_lstat64, (long)p, (long)st, 0); }

static int is_err(long r) { return (ulong)r >= (ulong)-4095; }

void *memset(void *d, int c, ulong n) { u8 *p = d; while (n--) *p++ = (u8)c; return d; }
void *memcpy(void *d, const void *s, ulong n) { u8 *p = d; const u8 *q = s; while (n--) *p++ = *q++; return d; }

/* division non signee sans libgcc */
static u32 udiv(u32 n, u32 d) {
    u32 q = 0, r = 0; int i;
    for (i = 31; i >= 0; i--) {
        r = (r << 1) | ((n >> i) & 1);
        if (r >= d) { r -= d; q |= 1u << i; }
    }
    return q;
}

/* ---- temps ---- */
struct kts { long sec, nsec; };
static u32 now_ms(void) {
    struct kts t; t.sec = 0; t.nsec = 0;
    sys3(NR_clock_gettime, CLOCK_MONOTONIC, (long)&t, 0);
    return (u32)t.sec * 1000u + udiv((u32)t.nsec, 1000000u);
}
static void sleep_ms(u32 ms) {
    struct kts t, rem; long r;
    t.sec = 0; while (ms >= 1000) { t.sec++; ms -= 1000; }
    t.nsec = (long)ms * 1000000L;
    do { r = sys3(NR_nanosleep, (long)&t, (long)&rem, 0); if (r == -EINTR) t = rem; } while (r == -EINTR);
}

/* ---- sortie texte, tamponnee ---- */
static int g_out = 1;
static char obuf[1024];
static ulong olen;
static void oflush(void) { if (olen) { sys_write(g_out, obuf, olen); olen = 0; } }
static void oput(const char *s, ulong n) {
    while (n--) { if (olen == sizeof obuf) oflush(); obuf[olen++] = *s++; }
}
static ulong slen(const char *s) { ulong n = 0; while (s[n]) n++; return n; }
static void puts1(const char *s) { oput(s, slen(s)); }
static void putu(u32 v) {
    static const u32 p10[] = {1000000000u,100000000u,10000000u,1000000u,100000u,
                              10000u,1000u,100u,10u,1u};
    char buf[12]; int n = 0, started = 0, i;
    for (i = 0; i < 10; i++) {
        char d = '0';
        while (v >= p10[i]) { v -= p10[i]; d++; }
        if (d != '0' || started || i == 9) { buf[n++] = d; started = 1; }
    }
    oput(buf, n);
}
static void puti(long v) { if (v < 0) { puts1("-"); putu((u32)(-v)); } else putu((u32)v); }
static void line(const char *s) { puts1(s); puts1("\n"); oflush(); }

static const char *errname(long e) {
    switch (e) {
    case 1: return "EPERM";  case 2: return "ENOENT"; case 3: return "ESRCH";
    case 4: return "EINTR";  case 5: return "EIO";    case 6: return "ENXIO";
    case 9: return "EBADF";  case 11: return "EAGAIN"; case 12: return "ENOMEM";
    case 13: return "EACCES"; case 14: return "EFAULT"; case 16: return "EBUSY";
    case 17: return "EEXIST"; case 19: return "ENODEV"; case 20: return "ENOTDIR";
    case 22: return "EINVAL"; case 25: return "ENOTTY"; case 38: return "ENOSYS";
    default: return "?";
    }
}
static void report(const char *what, long r) {
    puts1(what); puts1(" -> retour "); puti(r);
    if (is_err(r)) { puts1(" (erreur errno="); puti(-r); puts1(" "); puts1(errname(-r)); puts1(")"); }
    puts1("\n"); oflush();
}

static int streq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }
static int scat(char *d, int n, const char *s) { while (*s) d[n++] = *s++; d[n] = 0; return n; }
static int parse_u(const char *s, u32 *v) {
    u32 r = 0;
    if (!*s) return -1;
    for (; *s; s++) { if (*s < '0' || *s > '9' || r > 100000) return -1; r = r * 10 + (u32)(*s - '0'); }
    *v = r; return 0;
}

/* ---- signaux : bloques en permanence, sondes par rt_sigpending ----
 * Aucun gestionnaire (pas de trampoline sigreturn a fournir, pas d'EINTR).
 * SIGTERM/SIGINT/SIGQUIT -> arret propre ; SIGHUP ignore ; SIGPIPE -> EPIPE. */
#define SIGBIT(s) (1u << ((s) - 1))
static void signals_block(void) {
    u32 set[2], dfl[5] = {0, 0, 0, 0, 0};    /* {handler=SIG_DFL, flags, restorer, mask[2]} */
    sys4(NR_rt_sigaction, SIGTERM, (long)dfl, 0, 8);
    sys4(NR_rt_sigaction, SIGINT, (long)dfl, 0, 8);
    sys4(NR_rt_sigaction, SIGQUIT, (long)dfl, 0, 8);
    set[0] = SIGBIT(SIGHUP) | SIGBIT(SIGINT) | SIGBIT(SIGQUIT) | SIGBIT(SIGPIPE) | SIGBIT(SIGTERM);
    set[1] = 0;
    sys4(NR_rt_sigprocmask, SIG_BLOCK, (long)set, 0, 8);
}
static int stop_requested(void) {
    u32 set[2] = {0, 0};
    if (is_err(sys3(NR_rt_sigpending, (long)set, 8, 0))) return 0;
    return (set[0] & (SIGBIT(SIGINT) | SIGBIT(SIGQUIT) | SIGBIT(SIGTERM))) != 0;
}

/* ---- exploration de /proc (lecture seule) ---- */
struct dirent64 { u64 d_ino; long long d_off; u16 d_reclen; u8 d_type; char d_name[]; };

struct scan {
    int holders;          /* references (pid,fd) vers tty/tsp hors processus courant */
    int self_holds;       /* le processus courant tient deja un des peripheriques (herite) */
    int thread_pid;       /* pid du thread ktouchparserd, 0 si absent */
    int threads;          /* nombre de ktouchparserd */
    int mainapp;          /* nombre de processus MainApp */
};

static int is_num(const char *s) { if (!*s) return 0; for (; *s; s++) if (*s < '0' || *s > '9') return 0; return 1; }

/* lit le champ comm de /proc/PID/stat ; rend 0 si OK */
static int read_comm(const char *pid, char *comm, int max) {
    char path[48], buf[160]; long fd, n; int i, a = -1, b = -1, k = 0;
    scat(path, scat(path, scat(path, 0, "/proc/"), pid), "/stat");
    fd = sys_open(path, O_RDONLY);
    if (is_err(fd)) return -1;
    n = sys_read((int)fd, buf, sizeof buf - 1);
    sys_close((int)fd);
    if (is_err(n) || n <= 0) return -1;
    for (i = 0; i < n; i++) { if (buf[i] == '(' && a < 0) a = i; if (buf[i] == ')') b = i; }
    if (a < 0 || b <= a) return -1;
    for (i = a + 1; i < b && k < max - 1; i++) comm[k++] = buf[i];
    comm[k] = 0;
    return 0;
}

static void scan_proc(struct scan *s, int verbose) {
    static u64 dbuf[512];      /* 4 Ko, aligne sur 8 */
    static u64 fbuf[512];
    long pfd, n, self = sys_getpid();
    memset(s, 0, sizeof *s);
    pfd = sys_open("/proc", O_RDONLY | O_DIRECTORY);
    if (is_err(pfd)) { report("open /proc", pfd); s->holders = 1000; return; }
    while ((n = sys_getdents64((int)pfd, dbuf, sizeof dbuf)) > 0) {
        long off = 0;
        while (off < n) {
            struct dirent64 *d = (struct dirent64 *)((char *)dbuf + off);
            char comm[32], fdpath[48];
            long ffd, m;
            off += d->d_reclen;
            if (!is_num(d->d_name)) continue;
            if (read_comm(d->d_name, comm, sizeof comm) != 0) continue;
            if (streq(comm, THREAD_NAME)) {
                s->threads++;
                if (!s->thread_pid) { u32 v = 0; parse_u(d->d_name, &v); s->thread_pid = (int)v; }
                if (verbose) { puts1("  thread noyau "); puts1(THREAD_NAME); puts1(" : pid "); puts1(d->d_name); puts1("\n"); }
            }
            if (streq(comm, "MainApp")) {
                s->mainapp++;
                if (verbose) { puts1("  MainApp en cours : pid "); puts1(d->d_name); puts1("\n"); }
            }
            scat(fdpath, scat(fdpath, scat(fdpath, 0, "/proc/"), d->d_name), "/fd");
            ffd = sys_open(fdpath, O_RDONLY | O_DIRECTORY);
            if (is_err(ffd)) continue;               /* thread noyau ou processus disparu */
            while ((m = sys_getdents64((int)ffd, fbuf, sizeof fbuf)) > 0) {
                long o2 = 0;
                while (o2 < m) {
                    struct dirent64 *e = (struct dirent64 *)((char *)fbuf + o2);
                    char lp[64], tgt[64]; long l;
                    o2 += e->d_reclen;
                    if (!is_num(e->d_name)) continue;
                    scat(lp, scat(lp, scat(lp, 0, fdpath), "/"), e->d_name);
                    l = sys_readlink(lp, tgt, sizeof tgt - 1);
                    if (is_err(l)) continue;
                    tgt[l] = 0;
                    if (streq(tgt, DEV_TTY) || streq(tgt, DEV_TSP)) {
                        u32 pv = 0; parse_u(d->d_name, &pv);
                        if ((long)pv == self) s->self_holds++; else s->holders++;
                        if (verbose) {
                            puts1("  detenteur : pid "); puts1(d->d_name);
                            puts1(" ("); puts1(comm); puts1(") fd "); puts1(e->d_name);
                            puts1(" -> "); puts1(tgt);
                            if ((long)pv == self) puts1("  [CE PROCESSUS : descripteur herite !]");
                            puts1("\n");
                        }
                    }
                }
            }
            sys_close((int)ffd);
        }
    }
    sys_close((int)pfd);
    oflush();
}

static int thread_running(void) { struct scan s; scan_proc(&s, 0); return s.threads > 0; }

/* ---- mode --verifier ---- */
static int cmd_verifier(void) {
    struct scan s;
    line("tsp2ev --verifier : lecture seule de /proc (aucun peripherique ouvert)");
    puts1("recherche des detenteurs de "); puts1(DEV_TTY); puts1(" et "); puts1(DEV_TSP);
    line(" et du thread ktouchparserd :");
    scan_proc(&s, 1);
    puts1("resume : detenteurs="); putu((u32)s.holders);
    puts1(" herites_par_moi="); putu((u32)s.self_holds);
    puts1(" ktouchparserd="); putu((u32)s.threads);
    puts1(" MainApp="); putu((u32)s.mainapp); puts1("\n"); oflush();
    if (s.self_holds) {
        line("ETAT : ANORMAL - ce processus a herite d'un descripteur du stylet. Ne rien lancer.");
        return 3;
    }
    if (s.holders == 0 && s.threads == 0) {
        line("ETAT : B (libre) - aucun detenteur, pas de ktouchparserd : tsp2ev peut demarrer.");
        return 0;
    }
    if (s.holders > 0 && s.threads > 0) {
        line("ETAT : A (occupe) - le stylet est tenu par d'autres processus, thread actif.");
        line("       tsp2ev refusera de demarrer. Tuer ces processus est sans danger tant que le thread tourne.");
        return 1;
    }
    if (s.holders > 0) {
        line("ETAT : DANGER - detenteurs SANS ktouchparserd : leur fermeture bloquerait (etat D).");
        line("       Ne PAS tuer ces processus ; redemarrer la liseuse.");
    } else {
        line("ETAT : ANORMAL - ktouchparserd sans detenteur visible. tsp2ev refusera de demarrer.");
    }
    return 3;
}

/* ---- preconditions communes a --afficher et --fifo ---- */
static int preconditions(s32 *type) {
    struct scan s; long fd, n; s32 v = 0;
    line("verification de l'etat (lecture seule de /proc) :");
    scan_proc(&s, 1);
    if (s.self_holds) { line("REFUS : ce processus a herite d'un descripteur du stylet (fermeture risquee)."); return 2; }
    if (s.mainapp)    { line("REFUS : MainApp tourne (il tient le stylet). L'arreter d'abord."); return 2; }
    if (s.holders)    { line("REFUS : d'autres processus tiennent le stylet (situation A). Voir --verifier."); return 2; }
    if (s.threads)    { line("REFUS : un ktouchparserd existe deja ; en demarrer un second est inconnu/risque."); return 2; }
    line("etat B confirme : aucun detenteur, pas de ktouchparserd.");
    fd = sys_open(TOUCH_CONF, O_RDONLY);
    if (is_err(fd)) {
        puts1(TOUCH_CONF); line(" absent : type 1 (eHANWANG_6) par defaut");
        *type = 1; return 0;
    }
    n = sys_read((int)fd, &v, 4);
    sys_close((int)fd);
    if (n != 4) { puts1("REFUS : lecture de "); puts1(TOUCH_CONF); line(" incomplete"); return 2; }
    puts1(TOUCH_CONF); puts1(" : type "); puti(v); puts1("\n"); oflush();
    if (v != 1) { line("REFUS : seul le type 1 (eHANWANG_6) est connu/teste"); return 2; }
    *type = v;
    return 0;
}

/* ---- ouverture et demarrage du parseur ----
 * Rend 0 si OK (fds remplis), 1 si echec SANS rien laisser ouvert,
 * et ne revient pas (attente infinie) si s5p_tsp est ouvert sans thread. */
static void stuck_forever(const char *why) {
    line("!!! SITUATION BLOQUEE !!!");
    puts1("raison : "); line(why);
    line("s5p_tsp est ouvert mais aucun ktouchparserd ne tourne : fermer bloquerait ce");
    line("processus pour toujours (etat D). tsp2ev reste donc en attente (etat S) et ignore");
    line("SIGTERM. NE PAS le tuer : redemarrer la liseuse.");
    for (;;) sleep_ms(60000);
}

static int start_parser(int tsp, s32 type) {
    long r; int i;
    r = sys_ioctl(tsp, TSP_SET_TOUCHSCREEN, &type);
    report("ioctl SET_TOUCHSCREEN (3)", r);
    /* meme en cas d'echec on demarre le parseur : sans lui, fermer est impossible */
    r = sys_ioctl(tsp, TSP_BEGIN_PARSER, 0);
    report("ioctl BEGIN_PARSER (5)", r);
    for (i = 0; i < 20; i++) {
        if (thread_running()) { line("ktouchparserd present"); return 0; }
        sleep_ms(50);
    }
    return -1;
}

static int open_devices(int *tty, int *tsp, s32 type) {
    long a, b;
    a = sys_open(DEV_TTY, O_RDWR | O_NOCTTY | O_NONBLOCK);
    puts1("open "); puts1(DEV_TTY); report("", a);
    if (is_err(a)) return 1;
    b = sys_open(DEV_TSP, O_RDWR | O_NOCTTY | O_NONBLOCK);
    puts1("open "); puts1(DEV_TSP); report("", b);
    if (is_err(b)) { puts1("close "); puts1(DEV_TTY); report("", sys_close((int)a)); return 1; }
    /* a partir d'ici, s5p_tsp ne doit plus etre ferme sans thread */
    if (start_parser((int)b, type) != 0) {
        line("ktouchparserd absent apres 1 s : nouvel essai ioctl 3 + 5");
        if (start_parser((int)b, type) != 0) stuck_forever("BEGIN_PARSER n'a pas cree ktouchparserd");
    }
    *tty = (int)a; *tsp = (int)b;
    return 0;
}

/* Fermeture : seulement si le thread tourne (release l'arrete alors proprement). */
static void close_devices(int tty, int tsp, s32 type) {
    if (!thread_running()) {
        line("ATTENTION : ktouchparserd a disparu avant la fermeture ; redemarrage du parseur");
        if (start_parser(tsp, type) != 0) stuck_forever("parseur disparu et impossible a relancer");
    }
    report("close /dev/input/s5p_tsp (arrete ktouchparserd)", sys_close(tsp));
    report("close /dev/ttySAC2", sys_close(tty));
    {   /* le thread peut rester visible un court instant apres complete() */
        int i, up = 1;
        for (i = 0; i < 20 && (up = thread_running()) != 0; i++) sleep_ms(50);
        puts1("apres fermeture : ktouchparserd ");
        line(up ? "ENCORE PRESENT apres 1 s (inattendu)" : "arrete (attendu)");
    }
}

/* ---- mode --afficher ---- */
static void print_events(const struct input_event *o, int n) {
    int i;
    if (!n) return;
    puts1("    ->");
    for (i = 0; i < n; i++) {
        if (o[i].type == EV_SYN) puts1(" SYN");
        else {
            puts1(o[i].code == ABS_X ? " X=" : o[i].code == ABS_Y ? " Y=" : " P=");
            puti(o[i].value);
        }
    }
    puts1("\n");
}

static int cmd_afficher(u32 secs) {
    s32 type = 1; int tty, tsp, rc;
    static struct tsp_rec rb[32];
    struct tr_state st; struct input_event ev[EV_MAX_REC];
    u32 t0, t, nrec = 0, nreads = 0, nempty = 0, nodd = 0;
    s32 xmin = 0x7fffffff, xmax = -0x7fffffff, ymin = 0x7fffffff, ymax = -0x7fffffff, prmax = 0;
    signals_block();
    rc = preconditions(&type);
    if (rc) return rc;
    if (open_devices(&tty, &tsp, type) != 0) { line("ECHEC : peripheriques non ouverts, rien n'a ete modifie"); return 1; }
    memset(&st, 0, sizeof st);
    puts1("lecture pendant "); putu(secs); line(" s ; colonnes : t_ms x y pr gomme (valeurs brutes)");
    t0 = now_ms();
    for (;;) {
        long n; int i, k;
        t = now_ms() - t0;
        if (t >= secs * 1000u) { line("duree ecoulee"); break; }
        if (stop_requested()) { line("signal d'arret recu"); break; }
        n = sys_read(tsp, rb, sizeof rb);
        nreads++;
        if (is_err(n)) { report("read s5p_tsp", n); if (n == -EAGAIN) { sleep_ms(15); continue; } break; }
        if (n == 0) {
            nempty++;
            k = tr_timeout(&st, t, ev);
            if (k) { puts1(" (relachement synthetique : 100 ms sans point)\n"); print_events(ev, k); oflush(); }
            sleep_ms(15);
            continue;
        }
        if (n & 15) { nodd++; puts1("ATTENTION : lecture de "); puti(n); puts1(" octets (pas un multiple de 16)\n"); }
        for (i = 0; i < (int)(n >> 4); i++) {
            const struct tsp_rec *r = &rb[i];
            nrec++;
            putu(t); puts1(" "); puti(r->x); puts1(" "); puti(r->y); puts1(" ");
            puti(r->pr); puts1(" "); puti(r->eraser); puts1("\n");
            if (r->pr > 0) {
                if (r->x < xmin) xmin = r->x;
                if (r->x > xmax) xmax = r->x;
                if (r->y < ymin) ymin = r->y;
                if (r->y > ymax) ymax = r->y;
                if (r->pr > prmax) prmax = r->pr;
            }
            k = tr_record(&st, r, t, ev);
            print_events(ev, k);
        }
        oflush();
    }
    puts1("bilan : enregistrements="); putu(nrec); puts1(" lectures="); putu(nreads);
    puts1(" vides="); putu(nempty); puts1(" lectures_non_multiples_de_16="); putu(nodd); puts1("\n");
    if (prmax > 0) {
        puts1("contact : x "); puti(xmin); puts1(".."); puti(xmax);
        puts1("  y "); puti(ymin); puts1(".."); puti(ymax);
        puts1("  pression max "); puti(prmax); puts1("\n");
    } else puts1("aucun point avec pression > 0\n");
    oflush();
    close_devices(tty, tsp, type);
    return 0;
}

/* ---- mode --fifo ---- */
#define EVBUF_MAX 256      /* 256 * 16 = 4096 octets = PIPE_BUF : ecriture atomique */
static struct input_event evbuf[EVBUF_MAX];
static int evn;
static u32 ndropped;

/* Horodatage CLOCK_MONOTONIC (et non gettimeofday) : c'est l'echelle de temps de
 * KOReader (time.now(), UIManager:getTime()). GestureDetector:probeClockSource la
 * reconnait, et Input:setTimeout utilise alors directement "instant de l'evenement +
 * delai" pour les delais d'appui long / double tape (sans timerfd sur kindle-legacy) ;
 * insensible a un changement de date. */
static void ev_flush(int ff) {
    struct kts ts; long r; int i; u32 usec;
    if (!evn) return;
    ts.sec = 0; ts.nsec = 0;
    sys3(NR_clock_gettime, CLOCK_MONOTONIC, (long)&ts, 0);
    usec = udiv((u32)ts.nsec, 1000u);
    for (i = 0; i < evn; i++) { evbuf[i].sec = (u32)ts.sec; evbuf[i].usec = usec; }
    r = sys_write(ff, evbuf, (ulong)evn * sizeof evbuf[0]);
    if (is_err(r)) ndropped += (u32)evn;     /* EAGAIN : lecteur absent ou lent -> on jette */
    evn = 0;
}
static void ev_add(int ff, const struct input_event *o, int k) {
    int i;
    if (evn + k > EVBUF_MAX) ev_flush(ff);
    for (i = 0; i < k; i++) evbuf[evn++] = o[i];
}

static int cmd_fifo(const char *path, int gomme, u32 periode) {
    s32 type = 1; int tty, tsp, rc; long ff, r;
    u32 st64[32];      /* struct stat64 ARM EABI = 104 octets, st_mode a l'offset 16 */
    static struct tsp_rec rb[32];
    struct tr_state st; struct input_event ev[EV_MAX_REC];
    g_out = 2;
    signals_block();
    rc = preconditions(&type);
    if (rc) return rc;
    r = sys_lstat64(path, st64);
    if (!is_err(r)) {
        if ((st64[4] & S_IFMT) != S_IFIFO) { puts1("REFUS : "); puts1(path); line(" existe et n'est pas une FIFO"); return 2; }
        report("FIFO existante (reste d'un ancien lancement) : unlink", sys_unlink(path));
    }
    r = sys_mknod(path, S_IFIFO | 0600, 0);
    report("mknod FIFO", r);
    if (is_err(r)) return 1;
    ff = sys_open(path, O_RDWR | O_NONBLOCK);
    report("open FIFO (O_RDWR|O_NONBLOCK)", ff);
    if (is_err(ff)) { report("unlink FIFO", sys_unlink(path)); return 1; }
    if (open_devices(&tty, &tsp, type) != 0) {
        line("ECHEC : peripheriques non ouverts, rien n'a ete modifie");
        report("close FIFO", sys_close((int)ff));
        report("unlink FIFO", sys_unlink(path));
        return 1;
    }
    memset(&st, 0, sizeof st);
    st.eraser_on = gomme;
    line("demon actif (SIGTERM ou SIGINT pour arreter)");
    for (;;) {
        long n; int i, k; u32 t;
        if (stop_requested()) { line("signal d'arret recu"); break; }
        n = sys_read(tsp, rb, sizeof rb);
        t = now_ms();
        if (is_err(n)) { report("read s5p_tsp", n); if (n == -EAGAIN) { sleep_ms(15); continue; } break; }
        if (n == 0) {
            k = tr_timeout(&st, t, ev);
            if (k) ev_add((int)ff, ev, k);
            ev_flush((int)ff);
            sleep_ms(periode);
            continue;
        }
        for (i = 0; i < (int)(n >> 4); i++) {
            k = tr_record(&st, &rb[i], t, ev);
            if (k) ev_add((int)ff, ev, k);
        }
        ev_flush((int)ff);
    }
    close_devices(tty, tsp, type);
    report("close FIFO", sys_close((int)ff));
    report("unlink FIFO", sys_unlink(path));
    puts1("evenements jetes (FIFO pleine) : "); putu(ndropped); puts1("\n"); oflush();
    return 0;
}

static void usage(void) {
    puts1("tsp2ev - stylet du Samsung E60 (/dev/ttySAC2 + /dev/input/s5p_tsp)\n"
          "Usage :\n"
          "  tsp2ev --verifier             lecture seule : detenteurs et ktouchparserd\n"
          "                                (code 0 = libre, 1 = occupe, 3 = anormal)\n"
          "  tsp2ev --afficher [secondes]  affiche les points du stylet (defaut 20 s)\n"
          "  tsp2ev --fifo [chemin [--gomme] [--periode MS]]  demon : input_event vers une FIFO\n"
          "                                (defaut /tmp/e60_tsp.fifo)\n"
          "--afficher et --fifo refusent (code 2) si MainApp ou un autre processus tient\n"
          "le stylet, ou si ktouchparserd existe deja. Ne jamais utiliser kill -9.\n");
    oflush();
}

int c_main(long *sp) {
    int argc = (int)sp[0];
    char **argv = (char **)(sp + 1);
    if (argc < 2) { usage(); return 2; }
    if (streq(argv[1], "--verifier") && argc == 2) return cmd_verifier();
    if (streq(argv[1], "--afficher") && argc <= 3) {
        u32 s = 20;
        if (argc == 3 && (parse_u(argv[2], &s) != 0 || s < 1 || s > 3600)) {
            line("duree invalide (1..3600 s)"); return 2;
        }
        return cmd_afficher(s);
    }
    if (streq(argv[1], "--fifo")) {
        int i, gomme = 0; u32 periode = 15;
        for (i = 3; i < argc; i++) {
            if (streq(argv[i], "--gomme")) gomme = 1;
            else if (streq(argv[i], "--periode") && i + 1 < argc && parse_u(argv[i + 1], &periode) == 0
                     && periode >= 1 && periode <= 50) i++;
            else { usage(); return 2; }
        }
        return cmd_fifo(argc >= 3 ? argv[2] : "/tmp/e60_tsp.fifo", gomme, periode);
    }
    usage();
    return 2;
}

void c_start(long *sp) __attribute__((noreturn, used));
void c_start(long *sp) { int rc = c_main(sp); oflush(); sys_exit(rc); }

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
#endif
