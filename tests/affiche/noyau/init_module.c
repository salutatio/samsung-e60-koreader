/* point d'entree commun : le vrai s5pc100_tsp.c est inclus tel quel, ses module_init/exit neutralises */
#include <linux/module.h>
#include <linux/init.h>
#undef module_init
#undef module_exit
#define module_init(x) static int __maybe_unused (*tsp_init)(void) = x;
#define module_exit(x)
#include "s5pc100_tsp.c"
int faux_init(void);
static int __init tout(void) { int r = s5p_tsp_init(); return r ? r : faux_init(); }
#undef module_init
#define module_init(initfn) int init_module(void) __attribute__((alias(#initfn)));
module_init(tout)
