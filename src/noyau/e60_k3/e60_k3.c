// SPDX-License-Identifier: GPL-2.0-only
/*
 * e60_k3 : module de test minimal pour le Samsung E60 (noyau 2.6.29.4).
 * Il affiche un message au chargement et au dechargement, rien d'autre.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/jiffies.h>

static int __init e60_k3_init(void)
{
	printk(KERN_INFO "e60_k3: bonjour depuis un module externe (jiffies=%lu)\n",
	       jiffies);
	return 0;
}

static void __exit e60_k3_exit(void)
{
	printk(KERN_INFO "e60_k3: au revoir\n");
}

module_init(e60_k3_init);
module_exit(e60_k3_exit);

MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("E60 K3 : module de test minimal");
