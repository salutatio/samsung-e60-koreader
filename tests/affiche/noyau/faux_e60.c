/* faux_module.ko : peripheriques factices de l'E60 pour les essais dans qemu-system-arm (2.6.29.4).
 * Compile dans le meme module que le VRAI pilote du stylet (s5pc100_tsp.c, source GPL de Samsung).
 *   /dev/fb0            29,0   geometrie, mmap et ioctl FBIO_EPD_LD_UPD_ONE_GO comme s3c_epd
 *   /dev/panneau        29,1   lecture : ce que montre l'ecran (copie faite par l'ioctl)
 *   /dev/journal_ecran  29,2   lecture : une ligne par rafraichissement
 *   /dev/input/event0   230,0 lecture comme evdev ; ecrire dedans injecte des evenements
 *   /dev/ttySAC2        231,0  ecrire dedans = octets recus du numeriseur (vers le vrai pilote)
 * Parametres (/sys/module/faux_module/parameters) : duree (ms), bloque (1 = l'ioctl ne revient pas),
 * erreur (1 = l'ioctl echoue). */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/fs.h>
#include <linux/fb.h>
#include <linux/mm.h>
#include <linux/vmalloc.h>
#include <linux/sched.h>
#include <linux/delay.h>
#include <linux/poll.h>
#include <linux/input.h>
#include <linux/uaccess.h>
#include <linux/mutex.h>

#define TAILLE 240000
static int duree = 948, bloque, erreur;
module_param(duree, int, 0644);
module_param(bloque, int, 0644);
module_param(erreur, int, 0644);

/* appels de l'UART par le pilote du stylet : sans effet ici */
int s5p_serial_writeb(int p, volatile unsigned char c) { return 0; }
int s5p_serial_read(int p, void *b, int n) { return 0; }
int s5p_serial_set_tsp_configuration(int p, int b, int y, int s, int f) { return 0; }

struct epd { u16 x, y, data_x, data_y, dfmt, width, height; u8 erase, buf, async, overlap, only; int type; };
static u8 *image, *panneau;
static char *journal;
static int jl, numero, en_cours;
static DEFINE_MUTEX(verrou);

static int mainapp(void)
{
	struct task_struct *p; int n = 0;
	rcu_read_lock();
	for_each_process(p) if (!strcmp(p->comm, "MainApp") && !p->exit_state) n++;
	rcu_read_unlock();
	return n;
}
static int e_open(struct inode *i, struct file *f) { return 0; }
static ssize_t e_read(struct file *f, char __user *b, size_t n, loff_t *o)
{
	int m = iminor(f->f_dentry->d_inode);
	if (m == 1) return simple_read_from_buffer(b, n, o, panneau, TAILLE);
	if (m == 2) return simple_read_from_buffer(b, n, o, journal, jl);
	return -EINVAL;
}
static int e_mmap(struct file *f, struct vm_area_struct *v) { return remap_vmalloc_range(v, image, 0); }
static int e_ioctl(struct inode *i, struct file *f, unsigned int c, unsigned long a)
{
	struct epd d; int m0, m1, sup, l;
	if (iminor(i)) return -EINVAL;
	if (c == FBIOGET_VSCREENINFO) {
		struct fb_var_screeninfo v; memset(&v, 0, sizeof v);
		v.xres = v.xres_virtual = 600; v.yres = v.yres_virtual = 800; v.bits_per_pixel = 4;
		return copy_to_user((void __user *)a, &v, sizeof v) ? -EFAULT : 0;
	}
	if (c == FBIOGET_FSCREENINFO) {
		struct fb_fix_screeninfo x; memset(&x, 0, sizeof x);
		strcpy(x.id, "s3c_epd"); x.smem_len = TAILLE; x.line_length = 300;
		return copy_to_user((void __user *)a, &x, sizeof x) ? -EFAULT : 0;
	}
	if (c != 0x4004405a) return -EINVAL;
	if (copy_from_user(&d, (void __user *)a, sizeof d)) return -EFAULT;
	if (erreur) return -EIO;
	m0 = mainapp(); sup = en_cours++;
	mutex_lock(&verrou);
	l = d.y;
	for (; l < d.y + d.height && l < 800; l++) memcpy(panneau + l * 300 + d.x / 2, image + l * 300 + d.x / 2, d.width / 2);
	msleep(duree);
	while (bloque) msleep(100);
	m1 = mainapp();
	if (jl < 60000)
		jl += sprintf(journal + jl, "%d t=%u par=%s type=%d zone=%d,%d,%dx%d dfmt=%d erase=%d async=%d mainapp=%d/%d superpose=%d\n",
			++numero, jiffies_to_msecs(jiffies), current->comm, d.type, d.x, d.y, d.width, d.height, d.dfmt, d.erase, d.async, m0, m1, sup);
	en_cours--;
	mutex_unlock(&verrou);
	return 0;
}
static const struct file_operations e_ops = { .owner = THIS_MODULE, .open = e_open, .read = e_read, .mmap = e_mmap, .ioctl = e_ioctl };

static u8 file_ev[4096]; static int ew, er;
static DECLARE_WAIT_QUEUE_HEAD(ev_q);
static int v_open(struct inode *i, struct file *f) { if (f->f_mode & FMODE_READ) er = ew; return 0; }
static ssize_t v_write(struct file *f, const char __user *b, size_t n, loff_t *o)
{
	size_t k; u8 c;
	for (k = 0; k < n; k++) { if (get_user(c, b + k)) return -EFAULT; file_ev[ew % 4096] = c; ew++; }
	wake_up_interruptible(&ev_q); return n;
}
static ssize_t v_read(struct file *f, char __user *b, size_t n, loff_t *o)
{
	size_t k = 0;
	if (er == ew) return -EAGAIN;
	while (k + 16 <= n && er < ew) { int j; for (j = 0; j < 16; j++) if (put_user(file_ev[er++ % 4096], b + k++)) return -EFAULT; }
	return k;
}
static unsigned int v_poll(struct file *f, poll_table *w) { poll_wait(f, &ev_q, w); return er != ew ? POLLIN | POLLRDNORM : 0; }
static const struct file_operations v_ops = { .owner = THIS_MODULE, .open = v_open, .read = v_read, .write = v_write, .poll = v_poll };
int fill_tsp_data(unsigned char c); void wake_up_tsp_parser(void);
static ssize_t t_write(struct file *f, const char __user *b, size_t n, loff_t *o)
{
	size_t k; u8 c;
	for (k = 0; k < n; k++) { if (get_user(c, b + k)) return -EFAULT; fill_tsp_data(c); }
	wake_up_tsp_parser(); return n;
}
static const struct file_operations t_ops = { .owner = THIS_MODULE, .open = e_open, .write = t_write };

int faux_init(void)
{
	image = vmalloc_user(TAILLE); panneau = vmalloc(TAILLE); journal = vmalloc(65536);
	if (!image || !panneau || !journal) return -ENOMEM;
	memset(panneau, 0x77, TAILLE);
	return register_chrdev(29, "fb", &e_ops) || register_chrdev(230, "boutons", &v_ops) || register_chrdev(231, "ttySAC", &t_ops);
}
