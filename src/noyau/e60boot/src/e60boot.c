/*
 * e60boot.c - "second boot" (facon kexec / 2ndboot) en module externe
 *             pour le Samsung E60 (Linux 2.6.29.4, S5PC100, Cortex-A8).
 *
 * Copyright (C) 2026  contributeurs E60_kernel
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License version 2 as
 * published by the Free Software Foundation.
 *
 * Ecrit de zero (2ndboot-ng est sous GPL v3 : incompatible avec un
 * module lie au noyau GPL v2 seulement ; il n'en est rien repris).
 * Principe inspire de kexec ARM (machine_kexec.c / relocate_kernel.S,
 * noyaux >= 2.6.30, GPL v2) et de arm_machine_restart()/
 * setup_mm_for_reboot() de 2.6.29.
 *
 * Interface : /proc/e60boot/
 *   kernel   (w)  cat zImage > kernel          (ouverture = remise a zero)
 *   initrd   (w)  cat initrd.cpio.gz > initrd  (facultatif)
 *   cmdline  (rw) echo "console=..." > cmdline
 *   status   (r)  etat, tailles, crc32, adresses, ATAG : NE SAUTE PAS
 *   go       (w)  "check"  : prepare tout (liste, ATAG, trampoline),
 *                            journalise, puis libere -> aucun saut
 *                 GO_MAGIC : prepare puis demarre le nouveau noyau
 *
 * Ce module n'ecrit sur AUCUN peripherique bloc.
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/mm.h>
#include <linux/gfp.h>
#include <linux/list.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>
#include <linux/vmalloc.h>
#include <linux/slab.h>
#include <linux/mutex.h>
#include <linux/crc32.h>
#include <linux/reboot.h>
#include <linux/kallsyms.h>
#include <linux/sched.h>
#include <linux/io.h>
#include <asm/uaccess.h>
#include <asm/cacheflush.h>
#include <asm/tlbflush.h>
#include <asm/pgtable.h>
#include <asm/pgtable-hwdef.h>
#include <asm/setup.h>
#include <asm/system.h>
#include <asm/mach-types.h>

#define E60_VERSION	"0.3"
#define GO_MAGIC	"JE-CONFIRME-BOOT-E60"

#define ZIMAGE_MAGIC	0x016f2818
#define MAX_KERNEL	(8UL << 20)
#define MAX_INITRD	(16UL << 20)
#define MAX_CMDLINE	1024

#define ENT_COPY	1
#define ENT_NEXT	2
#define ENT_END		4
#define LIST_MAGIC	0x42303645	/* "E60B" */

/* ---------- parametres (valeurs par defaut = E60) ---------- */
static unsigned int mach_type = 1826;		/* SNE-60K / SMDKC100 */
static ulong ram_base = 0x20000000;
static ulong ram_size = 0x10000000;		/* 256 Mo */
static ulong load_addr = 0x20008000;		/* zImage */
static ulong atag_addr = 0x20000100;
static ulong initrd_addr = 0x21000000;		/* base + 16 Mo */
static int use_shutdown = 1;		/* 1 = kernel_restart() -> device_shutdown() */
static int pass_rev_serial = 1;		/* ATAG_REVISION/SERIAL du noyau courant */
static ulong wdt_phys = 0xEA200000;	/* WTCON S5PC100 ; 0 = ignorer */
static ulong expect_kernel_restart;	/* adresse /proc/kallsyms a verifier ; 0 = non */
static ulong expect_mach;		/* si != 0 : refuser si machine_arch_type differe */

module_param(mach_type, uint, 0444);
MODULE_PARM_DESC(mach_type, "numero de machine passe en r1 (E60: 1826)");
module_param(ram_base, ulong, 0444);
MODULE_PARM_DESC(ram_base, "base physique de la RAM (E60: 0x20000000)");
module_param(ram_size, ulong, 0444);
MODULE_PARM_DESC(ram_size, "taille RAM pour ATAG_MEM (E60: 0x10000000)");
module_param(load_addr, ulong, 0444);
MODULE_PARM_DESC(load_addr, "adresse physique du zImage et point d'entree (E60: 0x20008000)");
module_param(atag_addr, ulong, 0444);
MODULE_PARM_DESC(atag_addr, "adresse physique des ATAG, passee en r2 (E60: 0x20000100)");
module_param(initrd_addr, ulong, 0444);
MODULE_PARM_DESC(initrd_addr, "adresse physique de l'initrd (E60: 0x21000000)");
module_param(use_shutdown, int, 0644);
MODULE_PARM_DESC(use_shutdown, "1: passer par kernel_restart() (device_shutdown), 0: saut direct");
module_param(pass_rev_serial, int, 0644);
MODULE_PARM_DESC(pass_rev_serial, "1: recopier system_rev/system_serial dans les ATAG");
module_param(wdt_phys, ulong, 0444);
MODULE_PARM_DESC(wdt_phys, "adresse physique WTCON (lecture dans status, arret en saut direct); 0=aucun");
module_param(expect_kernel_restart, ulong, 0444);
MODULE_PARM_DESC(expect_kernel_restart, "adresse de kernel_restart lue dans /proc/kallsyms (verification)");
module_param(expect_mach, ulong, 0444);
MODULE_PARM_DESC(expect_mach, "si non nul, refuse de charger si machine_arch_type differe");

/* ---------- tampons d'image ---------- */
struct e60_blob {
	const char *name;
	unsigned long max;
	unsigned long size;
	unsigned int npages;
	unsigned int maxpages;
	struct page **pages;
	int writer;
};

static struct e60_blob kblob = { .name = "kernel", .max = MAX_KERNEL };
static struct e60_blob iblob = { .name = "initrd", .max = MAX_INITRD };
static char cmdline[MAX_CMDLINE];
static DEFINE_MUTEX(e60_lock);
static LIST_HEAD(reject_list);
static unsigned int nreject, nreject_total;

/* objets de preparation (liste, ATAG, trampoline) */
static struct page *list_head_page;
static LIST_HEAD(list_pages);
static unsigned int nlist_pages;
static struct page *atag_page;
static struct page *tramp_page;
static int prepared;
static int going;
static char last_check[512];

extern char e60_tramp_start[], e60_tramp_end[];

static struct proc_dir_entry *e60_dir;

/* ---------- zones interdites aux pages sources ---------- */
static int in_range(unsigned long p, unsigned long s, unsigned long len)
{
	return p >= s && p < s + len;
}

static int phys_is_reserved(unsigned long phys)
{
	if (in_range(phys, atag_addr & PAGE_MASK, PAGE_SIZE))
		return 1;
	if (in_range(phys, load_addr, MAX_KERNEL))
		return 1;
	if (in_range(phys, initrd_addr, MAX_INITRD))
		return 1;
	/* le trampoline doit etre mappable 1:1 dans l'espace utilisateur */
	if (phys >= TASK_SIZE - SZ_2M)
		return 1;
	return 0;
}

static void free_rejects(void)
{
	struct page *p, *n;

	list_for_each_entry_safe(p, n, &reject_list, lru) {
		list_del(&p->lru);
		__free_page(p);
	}
	nreject = 0;
}

/* page de RAM basse dont l'adresse physique n'est pas dans une zone
 * de destination (sinon elle serait ecrasee pendant la copie) */
static struct page *alloc_safe_page(void)
{
	unsigned int tries;

	for (tries = 0; tries < 8192; tries++) {
		struct page *p = alloc_page(GFP_KERNEL);

		if (!p)
			return NULL;
		if (!PageHighMem(p) && !phys_is_reserved(page_to_phys(p)))
			return p;
		list_add(&p->lru, &reject_list);
		nreject++;
		nreject_total++;
	}
	return NULL;
}

static void blob_free(struct e60_blob *b)
{
	unsigned int i;

	for (i = 0; i < b->npages; i++)
		if (b->pages[i])
			__free_page(b->pages[i]);
	b->npages = 0;
	b->size = 0;
}

static int blob_init(struct e60_blob *b)
{
	b->maxpages = b->max >> PAGE_SHIFT;
	b->pages = vmalloc(b->maxpages * sizeof(struct page *));
	if (!b->pages)
		return -ENOMEM;
	memset(b->pages, 0, b->maxpages * sizeof(struct page *));
	return 0;
}

static u32 blob_crc32(struct e60_blob *b)
{
	u32 crc = ~0U;
	unsigned long left = b->size;
	unsigned int i;

	for (i = 0; i < b->npages && left; i++) {
		unsigned long n = min(left, (unsigned long)PAGE_SIZE);

		crc = crc32_le(crc, page_address(b->pages[i]), n);
		left -= n;
	}
	return ~crc;	/* identique a zlib.crc32 / python binascii.crc32 */
}

static u32 blob_word(struct e60_blob *b, unsigned long off)
{
	if (off + 4 > b->size || (off >> PAGE_SHIFT) >= b->npages)
		return 0;
	return *(u32 *)((char *)page_address(b->pages[off >> PAGE_SHIFT]) +
			(off & ~PAGE_MASK));
}

static void blob_phys_span(struct e60_blob *b, unsigned long *lo, unsigned long *hi)
{
	unsigned int i;

	*lo = ~0UL;
	*hi = 0;
	for (i = 0; i < b->npages; i++) {
		unsigned long p = page_to_phys(b->pages[i]);

		if (p < *lo)
			*lo = p;
		if (p > *hi)
			*hi = p;
	}
}

/* ---------- ecriture kernel / initrd ---------- */
static int blob_open(struct inode *inode, struct file *f)
{
	struct e60_blob *b = PDE(inode)->data;

	if (!(f->f_mode & FMODE_WRITE))
		return -EINVAL;
	mutex_lock(&e60_lock);
	if (b->writer || going) {
		mutex_unlock(&e60_lock);
		return -EBUSY;
	}
	b->writer = 1;
	blob_free(b);		/* chaque ouverture remplace l'image */
	mutex_unlock(&e60_lock);
	f->private_data = b;
	return 0;
}

static ssize_t blob_write(struct file *f, const char __user *buf,
			  size_t count, loff_t *ppos)
{
	struct e60_blob *b = f->private_data;
	size_t done = 0;
	ssize_t ret = 0;

	mutex_lock(&e60_lock);
	if (*ppos != b->size) {
		ret = -EINVAL;		/* ecriture strictement sequentielle */
		goto out;
	}
	if (b->size + count > b->max) {
		ret = -EFBIG;
		goto out;
	}
	while (done < count) {
		unsigned long off = b->size & ~PAGE_MASK;
		unsigned int idx = b->size >> PAGE_SHIFT;
		size_t n = min(count - done, (size_t)(PAGE_SIZE - off));

		if (idx >= b->npages) {
			struct page *p = alloc_safe_page();

			if (!p) {
				ret = -ENOMEM;
				goto out;
			}
			b->pages[b->npages++] = p;
		}
		if (copy_from_user((char *)page_address(b->pages[idx]) + off,
				   buf + done, n)) {
			ret = -EFAULT;
			goto out;
		}
		b->size += n;
		done += n;
	}
out:
	if (done) {
		*ppos += done;
		ret = done;
	}
	mutex_unlock(&e60_lock);
	return ret;
}

static int blob_release(struct inode *inode, struct file *f)
{
	struct e60_blob *b = f->private_data;

	mutex_lock(&e60_lock);
	b->writer = 0;
	free_rejects();
	mutex_unlock(&e60_lock);
	printk(KERN_INFO "e60boot: %s charge : %lu octets, %u pages, crc32 %08x\n",
	       b->name, b->size, b->npages, blob_crc32(b));
	return 0;
}

static const struct file_operations blob_fops = {
	.owner   = THIS_MODULE,
	.open    = blob_open,
	.write   = blob_write,
	.release = blob_release,
};

/* ---------- cmdline ---------- */
static int cmdline_show(struct seq_file *m, void *v)
{
	seq_printf(m, "%s\n", cmdline);
	return 0;
}

static int cmdline_open(struct inode *inode, struct file *f)
{
	return single_open(f, cmdline_show, NULL);
}

static ssize_t cmdline_write(struct file *f, const char __user *buf,
			     size_t count, loff_t *ppos)
{
	char tmp[MAX_CMDLINE];

	if (count >= MAX_CMDLINE)
		return -EINVAL;
	if (copy_from_user(tmp, buf, count))
		return -EFAULT;
	tmp[count] = 0;
	while (count && (tmp[count - 1] == '\n' || tmp[count - 1] == '\r'))
		tmp[--count] = 0;
	mutex_lock(&e60_lock);
	if (going) {
		mutex_unlock(&e60_lock);
		return -EBUSY;
	}
	memcpy(cmdline, tmp, count + 1);
	mutex_unlock(&e60_lock);
	return count ? count : 1;
}

static const struct file_operations cmdline_fops = {
	.owner   = THIS_MODULE,
	.open    = cmdline_open,
	.read    = seq_read,
	.llseek  = seq_lseek,
	.release = single_release,
	.write   = cmdline_write,
};

/* ---------- verifications ---------- */
static int check_image(char *why, size_t len)
{
	u32 magic, zs, ze;

	if (!kblob.size) {
		snprintf(why, len, "aucun noyau charge");
		return -ENOENT;
	}
	magic = blob_word(&kblob, 0x24);
	zs = blob_word(&kblob, 0x28);
	ze = blob_word(&kblob, 0x2c);
	if (magic != ZIMAGE_MAGIC) {
		snprintf(why, len, "magique zImage absent (0x%08x a 0x24)", magic);
		return -EINVAL;
	}
	if (kblob.size < 0x30 || kblob.size > MAX_KERNEL) {
		snprintf(why, len, "taille noyau anormale (%lu)", kblob.size);
		return -EINVAL;
	}
	if (ze <= zs || ze - zs > kblob.size) {
		snprintf(why, len, "zImage tronque : en-tete dit %u octets, recu %lu",
			 ze - zs, kblob.size);
		return -EINVAL;
	}
	if (!cmdline[0]) {
		snprintf(why, len, "cmdline vide");
		return -EINVAL;
	}
	if (!in_range(load_addr, ram_base, ram_size) ||
	    !in_range(load_addr + kblob.size - 1, ram_base, ram_size) ||
	    !in_range(atag_addr, ram_base, ram_size) ||
	    (load_addr & ~PAGE_MASK) || (initrd_addr & ~PAGE_MASK) ||
	    (atag_addr & 3)) {
		snprintf(why, len, "adresses hors RAM ou mal alignees");
		return -EINVAL;
	}
	if (in_range(atag_addr & PAGE_MASK, load_addr, kblob.size) ||
	    in_range(load_addr, atag_addr & PAGE_MASK, PAGE_SIZE)) {
		snprintf(why, len, "ATAG et zImage se chevauchent");
		return -EINVAL;
	}
	if (iblob.size) {
		if (!in_range(initrd_addr + iblob.size - 1, ram_base, ram_size) ||
		    !in_range(initrd_addr, ram_base, ram_size) ||
		    initrd_addr < load_addr + MAX_KERNEL) {
			snprintf(why, len, "initrd_addr invalide");
			return -EINVAL;
		}
	}
	snprintf(why, len, "OK");
	return 0;
}

/* ---------- preparation (liste + ATAG + trampoline) ---------- */
struct list_writer {
	u32 *va;
	unsigned int idx;	/* index de mot dans la page courante */
};

#define WORDS_PER_PAGE	(PAGE_SIZE / 4)

static void free_prepared(void)
{
	struct page *p, *n;

	list_for_each_entry_safe(p, n, &list_pages, lru) {
		list_del(&p->lru);
		__free_page(p);
	}
	list_head_page = NULL;
	nlist_pages = 0;
	if (atag_page)
		__free_page(atag_page);
	atag_page = NULL;
	if (tramp_page)
		__free_page(tramp_page);
	tramp_page = NULL;
	prepared = 0;
}

static struct page *new_list_page(void)
{
	struct page *p = alloc_safe_page();

	if (!p)
		return NULL;
	memset(page_address(p), 0, PAGE_SIZE);
	list_add_tail(&p->lru, &list_pages);
	nlist_pages++;
	return p;
}

static int lw_add(struct list_writer *w, u32 dst, u32 src)
{
	/* garder toujours 2 mots libres pour un ENT_NEXT */
	if (w->idx + 2 >= WORDS_PER_PAGE - 2) {
		struct page *np = new_list_page();

		if (!np)
			return -ENOMEM;
		w->va[w->idx++] = ENT_NEXT;
		w->va[w->idx++] = page_to_phys(np);
		w->va = page_address(np);
		w->idx = 0;
	}
	w->va[w->idx++] = dst;
	w->va[w->idx++] = src;
	return 0;
}

static u32 *atag_put(u32 *t, u32 size, u32 tag)
{
	t[0] = size;
	t[1] = tag;
	return t + 2;
}

static int build_atags(char *why, size_t len)
{
	u32 *base, *t;
	size_t cl = strlen(cmdline);
	unsigned long off = atag_addr & ~PAGE_MASK;

	atag_page = alloc_safe_page();
	if (!atag_page)
		return -ENOMEM;
	memset(page_address(atag_page), 0, PAGE_SIZE);
	base = t = (u32 *)((char *)page_address(atag_page) + off);

	if (off + 4 * (5 + 4 + 4 + 3 + 4 + 2 + 2) + cl + 4 > PAGE_SIZE) {
		snprintf(why, len, "ATAG ne tiennent pas dans la page");
		return -EINVAL;
	}
	t = atag_put(t, 5, ATAG_CORE);
	t[0] = 1; t[1] = PAGE_SIZE; t[2] = 0; t += 3;
	t = atag_put(t, 4, ATAG_MEM);
	t[0] = ram_size; t[1] = ram_base; t += 2;
	if (iblob.size) {
		t = atag_put(t, 4, ATAG_INITRD2);
		t[0] = initrd_addr; t[1] = iblob.size; t += 2;
	}
	if (pass_rev_serial) {
		t = atag_put(t, 3, ATAG_REVISION);
		t[0] = system_rev; t += 1;
		t = atag_put(t, 4, ATAG_SERIAL);
		t[0] = system_serial_low; t[1] = system_serial_high; t += 2;
	}
	t = atag_put(t, 2 + (cl + 1 + 3) / 4, ATAG_CMDLINE);
	memcpy(t, cmdline, cl + 1);
	t += (cl + 1 + 3) / 4;
	t = atag_put(t, 0, ATAG_NONE);
	return (int)((char *)t - (char *)base);
}

static int e60_prepare(char *why, size_t len)
{
	struct list_writer w;
	unsigned int i;
	int ret, atag_bytes;
	size_t tsz = e60_tramp_end - e60_tramp_start;

	free_prepared();
	ret = check_image(why, len);
	if (ret)
		return ret;
	if (tsz > PAGE_SIZE) {
		snprintf(why, len, "trampoline trop gros");
		return -EINVAL;
	}

	atag_bytes = build_atags(why, len);
	if (atag_bytes < 0) {
		ret = atag_bytes;
		goto fail;
	}

	tramp_page = alloc_safe_page();
	if (!tramp_page) {
		ret = -ENOMEM;
		goto fail;
	}
	memset(page_address(tramp_page), 0, PAGE_SIZE);
	memcpy(page_address(tramp_page), e60_tramp_start, tsz);

	list_head_page = new_list_page();
	if (!list_head_page) {
		ret = -ENOMEM;
		goto fail;
	}
	w.va = page_address(list_head_page);
	w.va[0] = load_addr;
	w.va[1] = mach_type;
	w.va[2] = atag_addr;
	w.va[3] = LIST_MAGIC;
	w.idx = 4;

	ret = lw_add(&w, (atag_addr & PAGE_MASK) | ENT_COPY,
		     page_to_phys(atag_page));
	for (i = 0; !ret && i < kblob.npages; i++)
		ret = lw_add(&w, (load_addr + (i << PAGE_SHIFT)) | ENT_COPY,
			     page_to_phys(kblob.pages[i]));
	for (i = 0; !ret && i < iblob.npages; i++)
		ret = lw_add(&w, (initrd_addr + (i << PAGE_SHIFT)) | ENT_COPY,
			     page_to_phys(iblob.pages[i]));
	if (ret)
		goto fail;
	w.va[w.idx++] = ENT_END;
	w.va[w.idx++] = 0;

	free_rejects();
	prepared = 1;
	snprintf(why, len,
		 "OK: %u pages noyau + %u pages initrd + 1 page ATAG (%d o), "
		 "%u page(s) de liste @%08lx, trampoline %u o @%08lx",
		 kblob.npages, iblob.npages, atag_bytes, nlist_pages,
		 (unsigned long)page_to_phys(list_head_page), (unsigned)tsz,
		 (unsigned long)page_to_phys(tramp_page));
	return 0;
fail:
	free_rejects();
	free_prepared();
	if (ret == -ENOMEM)
		snprintf(why, len, "plus de memoire");
	return ret;
}

/* ---------- le saut ---------- */
typedef void (*tramp_fn_t)(unsigned long list_phys);

static void __attribute__((noreturn)) e60_final_jump(void)
{
	unsigned long tphys = page_to_phys(tramp_page);
	unsigned long lphys = page_to_phys(list_head_page);
	unsigned long base = tphys & ~(SZ_2M - 1);
	unsigned long secbits = PMD_TYPE_SECT | PMD_SECT_AP_WRITE | PMD_SECT_AP_READ;
	struct mm_struct *mm = current->active_mm ? current->active_mm : &init_mm;
	pmd_t *pmd;

	if (!use_shutdown && wdt_phys) {
		/* (ioremap peut dormir : fait avant de masquer les IRQ) */
		void __iomem *wdt = ioremap(wdt_phys, 0x10);

		if (wdt) {
			/* WTCON: bit5 = enable, bit2 = IRQ, bit0 = reset enable */
			writel(readl(wdt) & ~((1 << 5) | (1 << 2) | (1 << 0)), wdt);
			iounmap(wdt);
		}
	}

	local_irq_disable();
	local_fiq_disable();

	/* mapping 1:1 (section 2 Mo) du trampoline, comme
	 * setup_mm_for_reboot() : VA == PA, non cache, domaine 0 */
	pmd = pmd_offset(pgd_offset(mm, base), base);
	pmd[0] = __pmd(base | secbits);
	pmd[1] = __pmd((base + SZ_1M) | secbits);
	flush_pmd_entry(pmd);

	flush_cache_all();
	local_flush_tlb_all();

	((tramp_fn_t)tphys)(lphys);
	for (;;)
		;
}

static void e60_restart_hook(char mode)
{
	/* appele par machine_restart() apres device_shutdown() */
	printk(KERN_EMERG "e60boot: saut vers le second noyau (entree %08lx, "
	       "machine %u, ATAG %08lx)\n", load_addr, mach_type, atag_addr);
	e60_final_jump();
}

/* ---------- go ---------- */
static ssize_t go_write(struct file *f, const char __user *buf,
			size_t count, loff_t *ppos)
{
	char tmp[64];
	char why[256];
	int ret;

	if (count >= sizeof(tmp))
		return -EINVAL;
	if (copy_from_user(tmp, buf, count))
		return -EFAULT;
	tmp[count] = 0;
	while (count && (tmp[count - 1] == '\n' || tmp[count - 1] == '\r'))
		tmp[--count] = 0;

	mutex_lock(&e60_lock);
	if (going || kblob.writer || iblob.writer) {
		mutex_unlock(&e60_lock);
		return -EBUSY;
	}
	if (!strcmp(tmp, "check")) {
		ret = e60_prepare(why, sizeof(why));
		free_prepared();
		snprintf(last_check, sizeof(last_check), "%s (%d)", why, ret);
		mutex_unlock(&e60_lock);
		printk(KERN_INFO "e60boot: check: %s\n", last_check);
		return ret ? ret : (ssize_t)count;
	}
	if (strcmp(tmp, GO_MAGIC)) {
		mutex_unlock(&e60_lock);
		printk(KERN_WARNING "e60boot: chaine de confirmation incorrecte\n");
		return -EPERM;
	}
	ret = e60_prepare(why, sizeof(why));
	snprintf(last_check, sizeof(last_check), "%s (%d)", why, ret);
	printk(KERN_INFO "e60boot: go: %s\n", last_check);
	if (ret) {
		mutex_unlock(&e60_lock);
		return ret;
	}
	going = 1;
	mutex_unlock(&e60_lock);

	printk(KERN_EMERG "e60boot: demarrage du second noyau (%s)\n",
	       use_shutdown ? "kernel_restart/device_shutdown" : "saut direct");
	if (use_shutdown) {
		arm_pm_restart = e60_restart_hook;
		kernel_restart(NULL);		/* ne revient pas */
	}
	e60_final_jump();
	return count;
}

static const struct file_operations go_fops = {
	.owner = THIS_MODULE,
	.write = go_write,
};

/* ---------- status (dry-run, sans saut) ---------- */
static int status_show(struct seq_file *m, void *v)
{
	char why[256], sym[KSYM_SYMBOL_LEN];
	unsigned long lo, hi;
	int ok;

	mutex_lock(&e60_lock);
	ok = check_image(why, sizeof(why));
	seq_printf(m, "e60boot %s (aucun saut n'est fait par cette lecture)\n", E60_VERSION);
	seq_printf(m, "machine_arch_type courant : %u   mach_type passe : %u\n",
		   __machine_arch_type, mach_type);
	seq_printf(m, "ram_base 0x%08lx ram_size 0x%08lx\n", ram_base, ram_size);
	seq_printf(m, "load_addr 0x%08lx  atag_addr 0x%08lx  initrd_addr 0x%08lx\n",
		   load_addr, atag_addr, initrd_addr);
	seq_printf(m, "kernel : %lu octets, %u pages, crc32 %08x\n",
		   kblob.size, kblob.npages, blob_crc32(&kblob));
	if (kblob.size >= 0x30)
		seq_printf(m, "  zImage magic 0x%08x debut 0x%08x fin 0x%08x\n",
			   blob_word(&kblob, 0x24), blob_word(&kblob, 0x28),
			   blob_word(&kblob, 0x2c));
	if (kblob.npages) {
		blob_phys_span(&kblob, &lo, &hi);
		seq_printf(m, "  pages sources phys 0x%08lx..0x%08lx\n", lo, hi);
	}
	seq_printf(m, "initrd : %lu octets, %u pages, crc32 %08x\n",
		   iblob.size, iblob.npages, blob_crc32(&iblob));
	seq_printf(m, "cmdline : \"%s\"\n", cmdline);
	seq_printf(m, "use_shutdown %d  pass_rev_serial %d (system_rev 0x%x serial %08x%08x)\n",
		   use_shutdown, pass_rev_serial, system_rev,
		   system_serial_high, system_serial_low);
	seq_printf(m, "pages rejetees (zone destination) au total : %u\n", nreject_total);
	sprint_symbol(sym, (unsigned long)arm_pm_restart);
	seq_printf(m, "arm_pm_restart -> %s\n", sym);
	seq_printf(m, "&kernel_restart = %p\n", kernel_restart);
	if (wdt_phys) {
		void __iomem *wdt = ioremap(wdt_phys, 0x10);

		if (wdt) {
			seq_printf(m, "WTCON @0x%08lx = 0x%08x\n", wdt_phys, readl(wdt));
			iounmap(wdt);
		}
	}
	seq_printf(m, "trampoline : %u octets\n",
		   (unsigned)(e60_tramp_end - e60_tramp_start));
	seq_printf(m, "dernier check : %s\n", last_check[0] ? last_check : "(aucun)");
	seq_printf(m, "verdict : %s%s\n", ok ? "REFUSE - " : "PRET - ", why);
	mutex_unlock(&e60_lock);
	return 0;
}

static int status_open(struct inode *inode, struct file *f)
{
	return single_open(f, status_show, NULL);
}

static const struct file_operations status_fops = {
	.owner   = THIS_MODULE,
	.open    = status_open,
	.read    = seq_read,
	.llseek  = seq_lseek,
	.release = single_release,
};

/* ---------- init / exit ---------- */
static int __init e60boot_init(void)
{
	int ret;

	if (expect_kernel_restart &&
	    expect_kernel_restart != (unsigned long)kernel_restart) {
		printk(KERN_ERR "e60boot: kernel_restart est a %p, pas a 0x%08lx : "
		       "mauvais noyau ? refus\n", kernel_restart, expect_kernel_restart);
		return -EINVAL;
	}
	if (expect_mach && expect_mach != __machine_arch_type) {
		printk(KERN_ERR "e60boot: machine %u != attendu %lu : refus\n",
		       __machine_arch_type, expect_mach);
		return -EINVAL;
	}
	ret = blob_init(&kblob);
	if (!ret)
		ret = blob_init(&iblob);
	if (ret)
		goto fail;

	ret = -ENOMEM;
	e60_dir = proc_mkdir("e60boot", NULL);
	if (!e60_dir)
		goto fail;
	if (!proc_create_data("kernel", 0200, e60_dir, &blob_fops, &kblob) ||
	    !proc_create_data("initrd", 0200, e60_dir, &blob_fops, &iblob) ||
	    !proc_create("cmdline", 0600, e60_dir, &cmdline_fops) ||
	    !proc_create("status", 0400, e60_dir, &status_fops) ||
	    !proc_create("go", 0200, e60_dir, &go_fops))
		goto fail_proc;

	printk(KERN_INFO "e60boot %s: pret. machine %u, RAM 0x%08lx+0x%08lx, "
	       "zImage@0x%08lx ATAG@0x%08lx initrd@0x%08lx, shutdown=%d\n",
	       E60_VERSION, mach_type, ram_base, ram_size, load_addr, atag_addr,
	       initrd_addr, use_shutdown);
	return 0;

fail_proc:
	remove_proc_entry("kernel", e60_dir);
	remove_proc_entry("initrd", e60_dir);
	remove_proc_entry("cmdline", e60_dir);
	remove_proc_entry("status", e60_dir);
	remove_proc_entry("go", e60_dir);
	remove_proc_entry("e60boot", NULL);
fail:
	if (kblob.pages)
		vfree(kblob.pages);
	if (iblob.pages)
		vfree(iblob.pages);
	return ret;
}

static void __exit e60boot_exit(void)
{
	remove_proc_entry("kernel", e60_dir);
	remove_proc_entry("initrd", e60_dir);
	remove_proc_entry("cmdline", e60_dir);
	remove_proc_entry("status", e60_dir);
	remove_proc_entry("go", e60_dir);
	remove_proc_entry("e60boot", NULL);
	mutex_lock(&e60_lock);
	free_prepared();
	free_rejects();
	blob_free(&kblob);
	blob_free(&iblob);
	mutex_unlock(&e60_lock);
	vfree(kblob.pages);
	vfree(iblob.pages);
	printk(KERN_INFO "e60boot: decharge, memoire liberee\n");
}

module_init(e60boot_init);
module_exit(e60boot_exit);

MODULE_LICENSE("GPL");
MODULE_AUTHOR("E60_kernel");
MODULE_DESCRIPTION("Second boot (facon kexec) pour Samsung E60, Linux 2.6.29");
MODULE_VERSION(E60_VERSION);
