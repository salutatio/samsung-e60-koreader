/* Essais QEMU seulement : credite 512 bits au noyau, a la place des interruptions
 * (disque, boutons) qui n'existent pas dans la machine virtuelle. */
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#define RNDADDENTROPY 0x40085203 /* linux/random.h : _IOW('R', 3, int[2]) */
int main(void) {
	struct { int bits, octets; unsigned char d[64]; } r = { 512, 64, { 0 } };
	int u = open("/dev/urandom", O_RDWR);
	if (u < 0 || read(u, r.d, sizeof(r.d)) != sizeof(r.d)) return 1;
	return ioctl(u, RNDADDENTROPY, &r) ? 1 : 0;
}
