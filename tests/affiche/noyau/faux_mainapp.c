/* Faux MainApp, wpa_supplicant et udhcpc (selon argv[0]) pour les essais en machine virtuelle.
 * MainApp : ouvre ttySAC2 puis s5p_tsp, ioctl 3 et 5, comme le greffon Qt de Samsung ; note son
 * lancement et son environnement dans /tmp/lancements, les points de stylet lus dans /tmp/stylet.
 *   /tmp/ma_deconnecte : 2 s apres le demarrage, killall udhcpc et wpa_supplicant
 *                        (ce que fait NWH::disconnectAP() dans le vrai MainApp)
 *   /tmp/ma_sourd      : ignore SIGTERM ;  SIGUSR1 : active le Wi-Fi (enfants qui heritent du stylet) */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <signal.h>
#include <fcntl.h>
#include <sys/ioctl.h>
static volatile int wifi;
static void w(int s) { wifi = 1; }
static void lancer(const char *n) {
	if (!fork()) { char p[64]; snprintf(p, sizeof p, "/bin/%s", n); signal(SIGUSR1, SIG_DFL); setsid(); execl(p, n, (char *)0); _exit(1); }
}
int main(int c, char **v) {
	const char *n = strrchr(v[0], '/'); n = n ? n + 1 : v[0];
	if (strcmp(n, "MainApp")) for (;;) pause();
	signal(SIGCHLD, SIG_IGN); signal(SIGUSR1, w); signal(SIGHUP, SIG_DFL);
	if (!access("/tmp/ma_sourd", F_OK)) signal(SIGTERM, SIG_IGN);
	FILE *f = fopen("/tmp/lancements", "a"); char d[200] = ""; getcwd(d, sizeof d);
	extern char **environ; int k = 0; while (environ[k]) k++;
	if (f) { fprintf(f, "lancement pid=%d args=%s cwd=%s QWS_MOUSE_PROTO=%s LANG=%s nenv=%d ssh=%s\n", getpid(), c > 1 ? v[1] : "", d,
		getenv("QWS_MOUSE_PROTO") ?: "", getenv("LANG") ?: "", k, getenv("SSH_CONNECTION") ?: ""); fclose(f); }
	int type = 1, a = open("/dev/ttySAC2", O_RDWR | O_NOCTTY), t = open("/dev/input/s5p_tsp", O_RDWR), i = 0, lus = 0;
	if (a < 0 || t < 0) return 3;
	ioctl(t, 3, &type); ioctl(t, 5, 0);
	for (;; i++) {
		char b[4096]; int r = read(t, b, sizeof b);
		if (r > 0) { lus += r / 16; f = fopen("/tmp/stylet", "w"); if (f) { fprintf(f, "%d %d\n", getpid(), lus); fclose(f); } }
		if (wifi) { wifi = 0; lancer("wpa_supplicant"); lancer("udhcpc"); }
		if (i == 20 && !access("/tmp/ma_deconnecte", F_OK)) { signal(SIGCHLD, SIG_DFL); system("killall udhcpc; killall wpa_supplicant"); signal(SIGCHLD, SIG_IGN); }
		usleep(100000);
	}
}
