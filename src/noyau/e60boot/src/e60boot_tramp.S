/*
 * e60boot_tramp.S - trampoline "second boot" + charge utile de test
 *                   pour e60boot.ko v0.4
 *
 * Copyright (C) 2026  contributeurs E60_kernel
 * Licence : GPL v2 (comme le noyau Linux).
 *
 * Ecrit de zero. References (GPL v2) : arch/arm/mm/cache-v7.S
 * (v7_flush_dcache_all), arch/arm/mm/proc-v7.S (cpu_v7_reset),
 * principe de la liste d'indirection de kexec
 * (arch/arm/kernel/relocate_kernel.S, noyaux >= 2.6.30).
 *
 * Les deux blocs (trampoline et charge utile) sont COPIES dans des pages
 * physiques par le module ; ils doivent etre independants de la position
 * (pas de pool litteral, pas de symbole externe, movw/movt seulement).
 *
 * ---------------------------------------------------------------------
 * TRAMPOLINE.  Entree : r0 = adresse physique de la page 0 de la liste.
 *   IRQ/FIQ masquees, mode SVC, MMU active, VA == PA pour la page du
 *   trampoline SEULEMENT (les pages de liste ne sont lues qu'une fois la
 *   MMU coupee).  L'en-tete est donc lu dans une copie placee dans la page
 *   du trampoline (e60_tramp_hdr, rempli par le module) ; la page 0 de la
 *   liste garde le meme en-tete a titre d'information.
 *
 * En-tete (mots de 32 bits) :
 *   +0  entree (noyau ou charge utile)     +4  numero de machine
 *   +8  adresse des ATAG                   +12 magique 0x42303645 "E60B"
 *   +16 drapeaux (bit0 = couper le L2 (ACTLR.L2EN) avant le saut,
 *                 bit1 = recharger le watchdog juste avant le saut)
 *   +20 LED : VA (MMU active)   +24 LED : PA (MMU coupee)   (0 = pas de LED)
 *   +28 masque du bit de la LED dans le registre GPxDAT
 *   +32 temoin : VA             +36 temoin : PA             (0 = aucun)
 *   +40 watchdog : VA           +44 watchdog : PA           (0 = aucun)
 *   +48 demi-periode de clignotement en tics du watchdog
 *   +52 valeur de recharge WTDAT (pour le calcul du temps ecoule)
 *   +56 base du temoin (0xE60B0000 | code EPD << 8) ; l'etape est ajoutee
 *   +60 reserve
 *   puis, a partir de +64, des paires (dst, src) :
 *     dst & 0xfff == 1 : copier 4096 octets de src vers dst & ~0xfff
 *     dst & 0xfff == 2 : src = adresse physique de la page suivante
 *     dst & 0xfff == 4 : fin de liste
 *
 * Etapes visibles (temoin = INFORM6 sur l'E60, LED bleue GPJ1(0)) :
 *   0x40 entree (MMU+caches actifs)         LED : 1 eclair
 *   0x50 MMU/caches coupes, caches vides    LED : 2 eclairs
 *   0x60 copie terminee                     LED : 3 eclairs
 *   0x70 saut                                LED : allumee fixe
 *
 * Registres : r8 = en-tete (permanent), r6 = 0 (adresses VA) ou 4
 * (adresses PA), r12 = liste puis curseur de copie.  La routine de cache detruit
 * r0-r5, r7, r9-r11 ; les sous-routines LED/delai detruisent r0-r5, r7,
 * r10, r11.  Aucune pile.
 */

	.text
	.arm
	.arch	armv7-a
	.syntax	unified

#define H_ENTRY		0
#define H_MACH		4
#define H_ATAG		8
#define H_FLAGS		16
#define H_LED		20
#define H_LEDMASK	28
#define H_CRUMB		32
#define H_WDT		40
#define H_TICKS		48
#define H_RELOAD	52
#define H_CBASE		56
#define H_ENTRIES	64

#define F_L2OFF		1
#define F_WDTRELOAD	2

#define WTDAT		4
#define WTCNT		8

	.align	5
	.globl	e60_tramp_start
e60_tramp_start:
	cpsid	if
	mov	r12, r0				@ liste (lue apres coupure MMU)
	adr	r8, e60_tramp_hdr		@ en-tete : dans cette page (1:1)
	mov	r6, #0				@ adresses virtuelles (MMU active)

	ldr	r0, [r8, #H_CBASE]
	orr	r0, r0, #0x40
	bl	t_crumb
	mov	r0, #1
	bl	t_blink

	/* 1. nettoyer + invalider tout le D-cache (L1 + L2) caches actifs */
	bl	e60_v7_flush_dcache_all

	/* 2. couper MMU (M), D-cache (C), I-cache (I), prediction (Z) */
	mrc	p15, 0, r0, c1, c0, 0
	bic	r0, r0, #0x0005
	bic	r0, r0, #0x1800
	mcr	p15, 0, r0, c1, c0, 0
	isb
	mov	r6, #4				@ desormais : adresses physiques

	/* 3. second passage (lignes salies entre-temps), puis invalidation
	 *    I-cache, predicteur et TLB */
	bl	e60_v7_flush_dcache_all
	mov	r0, #0
	mcr	p15, 0, r0, c7, c5, 0		@ ICIALLU
	mcr	p15, 0, r0, c7, c5, 6		@ BPIALL
	mcr	p15, 0, r0, c8, c7, 0		@ TLBIALL
	dsb
	isb

	/* 3b. option : couper le L2 (ACTLR.L2EN, bit 1), comme le fait
	 *     l2_cache_disable() de U-Boot ; puis un dernier passage */
	ldr	r0, [r8, #H_FLAGS]
	tst	r0, #F_L2OFF
	beq	1f
	mrc	p15, 0, r0, c1, c0, 1
	bic	r0, r0, #2
	mcr	p15, 0, r0, c1, c0, 1
	isb
	bl	e60_v7_flush_dcache_all
1:
	ldr	r0, [r8, #H_CBASE]
	orr	r0, r0, #0x50
	bl	t_crumb
	mov	r0, #2
	bl	t_blink

	/* 4. copie des pages selon la liste */
	add	r12, r12, #H_ENTRIES
2:	ldr	r4, [r12], #4			@ dst | drapeau
	ldr	r5, [r12], #4			@ src
	and	r7, r4, #0xff
	lsr	r4, r4, #12
	lsl	r4, r4, #12
	cmp	r7, #1
	beq	3f
	cmp	r7, #2
	moveq	r12, r5
	beq	2b
	b	4f				@ 4 (fin) ou inconnu : on arrete
3:	mov	r9, #4096
31:	ldmia	r5!, {r0-r3}
	stmia	r4!, {r0-r3}
	subs	r9, r9, #16
	bne	31b
	b	2b

	/* 5. invalidation I-cache/BTB, temoins, saut */
4:	mov	r0, #0
	mcr	p15, 0, r0, c7, c5, 0		@ ICIALLU
	mcr	p15, 0, r0, c7, c5, 6		@ BPIALL
	dsb
	isb
	ldr	r0, [r8, #H_CBASE]
	orr	r0, r0, #0x60
	bl	t_crumb
	mov	r0, #3
	bl	t_blink
	ldr	r0, [r8, #H_CBASE]
	orr	r0, r0, #0x70
	bl	t_crumb
	mov	r0, #1
	bl	t_led				@ LED allumee fixe = saut atteint

	ldr	r0, [r8, #H_FLAGS]
	tst	r0, #F_WDTRELOAD
	ldrne	r1, [r8, #H_WDT + 4]
	cmpne	r1, #0
	ldrne	r2, [r1, #WTDAT]		@ delai complet pour le noyau
	strne	r2, [r1, #WTCNT]
	dsb

	ldr	r9, [r8, #H_ENTRY]
	ldr	r1, [r8, #H_MACH]
	ldr	r2, [r8, #H_ATAG]
	mov	r0, #0
	bx	r9

/* t_crumb(r0) : ecrit r0 dans le temoin.  Detruit r1. */
t_crumb:
	add	r1, r8, r6
	ldr	r1, [r1, #H_CRUMB]
	cmp	r1, #0
	strne	r0, [r1]
	dsb
	bx	lr

/* t_led(r0 = 0/1) : lecture-modification-ecriture de GPxDAT.  r1-r3. */
t_led:
	add	r1, r8, r6
	ldr	r1, [r1, #H_LED]
	cmp	r1, #0
	bxeq	lr
	ldr	r2, [r8, #H_LEDMASK]
	ldr	r3, [r1]
	cmp	r0, #0
	orrne	r3, r3, r2
	biceq	r3, r3, r2
	str	r3, [r1]
	dsb
	bx	lr

/* t_delay(r0 = tics) : attend r0 tics du compteur WTCNT (qui decompte et
 * se recharge a WTDAT).  Borne a 2^26 lectures si le compteur ne bouge
 * pas.  Detruit r1-r5, r7. */
t_delay:
	add	r1, r8, r6
	ldr	r1, [r1, #H_WDT]
	cmp	r1, #0
	cmpne	r0, #0
	bxeq	lr
	ldr	r5, [r8, #H_RELOAD]
	ldr	r2, [r1, #WTCNT]
	mov	r7, #0x4000000
1:	ldr	r3, [r1, #WTCNT]
	subs	r4, r2, r3
	addmi	r4, r4, r5
	addmi	r4, r4, #1
	cmp	r4, r0
	bxhs	lr
	subs	r7, r7, #1
	bne	1b
	bx	lr

/* t_blink(r0 = n) : n eclairs puis une pause de 4 demi-periodes,
 * LED eteinte a la fin.  Detruit r0-r5, r7, r10, r11. */
t_blink:
	mov	r11, lr
	mov	r10, r0
1:	mov	r0, #1
	bl	t_led
	ldr	r0, [r8, #H_TICKS]
	bl	t_delay
	mov	r0, #0
	bl	t_led
	ldr	r0, [r8, #H_TICKS]
	bl	t_delay
	subs	r10, r10, #1
	bne	1b
	ldr	r0, [r8, #H_TICKS]
	lsl	r0, r0, #2
	bl	t_delay
	mov	lr, r11
	bx	lr

/*
 * Nettoyage + invalidation de tout le cache de donnees par set/way,
 * jusqu'au niveau de coherence (LoC) : couvre le L2 integre du
 * Cortex-A8 (CLIDR : L1 separe, L2 unifie, LoC = 2).  D'apres
 * v7_flush_dcache_all (cache-v7.S, GPL v2), sans pool litteral.
 * Detruit r0-r5, r7, r9-r11.
 */
e60_v7_flush_dcache_all:
	dmb
	mrc	p15, 1, r0, c0, c0, 1		@ CLIDR
	ands	r3, r0, #0x7000000
	mov	r3, r3, lsr #23			@ LoC * 2
	beq	f_done
	mov	r10, #0
f_loop1:
	add	r2, r10, r10, lsr #1
	mov	r1, r0, lsr r2
	and	r1, r1, #7
	cmp	r1, #2
	blt	f_skip
	mcr	p15, 2, r10, c0, c0, 0		@ CSSELR
	isb
	mrc	p15, 1, r1, c0, c0, 0		@ CCSIDR
	and	r2, r1, #7
	add	r2, r2, #4
	movw	r4, #0x3ff
	ands	r4, r4, r1, lsr #3
	clz	r5, r4
	movw	r7, #0x7fff
	ands	r7, r7, r1, lsr #13
f_loop2:
	mov	r9, r4
f_loop3:
	orr	r11, r10, r9, lsl r5
	orr	r11, r11, r7, lsl r2
	mcr	p15, 0, r11, c7, c14, 2		@ DCCISW
	subs	r9, r9, #1
	bge	f_loop3
	subs	r7, r7, #1
	bge	f_loop2
f_skip:
	add	r10, r10, #2
	cmp	r3, r10
	bgt	f_loop1
f_done:
	mov	r10, #0
	mcr	p15, 2, r10, c0, c0, 0
	dsb
	isb
	bx	lr

	.align	2
	.globl	e60_tramp_hdr
e60_tramp_hdr:
	.space	64

	.globl	e60_tramp_end
e60_tramp_end:

/*
 * ---------------------------------------------------------------------
 * CHARGE UTILE DE TEST ("JE-CONFIRME-TEST-LED").
 * Copiee par le trampoline a load_addr (comme le serait le zImage) puis
 * executee MMU et caches coupes.  Elle prouve, sans noyau, que le
 * chemin trampoline -> MMU off -> copie -> saut fonctionne.
 *
 * Bloc de parametres (rempli par le module, adresses physiques) :
 */
#define P_CBASE		0	/* 0xE60B0000 | code EPD << 8 */
#define P_LED		4	/* GPxDAT (0 = pas de LED) */
#define P_LEDMASK	8
#define P_CRUMB		12	/* temoin (0 = aucun) */
#define P_WDT		16	/* watchdog arme (0 = aucun) */
#define P_RELOAD	20
#define P_TICKS		24
#define P_NBLINK	28
#define P_MODE		32	/* 0 = attendre le watchdog, 1 = reset logiciel, 2 = clignoter sans fin */
#define P_UNLK		36	/* adresse de deverrouillage avant reset (0 = aucune) */
#define P_UNLKV		40
#define P_RST		44	/* registre de reset logiciel (0 = aucun) */
#define P_RSTV		48
#define P_UART		52	/* UART (0 = aucune) */
#define P_UTYPE		56	/* 1 = PL011, 2 = UART Samsung */
#define P_SIZE		64

	.align	5
	.globl	e60_payload_start
e60_payload_start:
	b	p_code
	.globl	e60_payload_params
e60_payload_params:
	.space	P_SIZE

p_code:
	cpsid	if
	adr	r8, e60_payload_params
	ldr	r0, [r8, #P_CBASE]
	orr	r0, r0, #0x80
	bl	p_crumb
	adr	r0, msg_start
	bl	p_puts

	ldr	r10, [r8, #P_NBLINK]
1:	cmp	r10, #0
	beq	2f
	mov	r0, #1
	bl	p_led
	ldr	r0, [r8, #P_TICKS]
	bl	p_delay
	mov	r0, #0
	bl	p_led
	ldr	r0, [r8, #P_TICKS]
	bl	p_delay
	sub	r10, r10, #1
	b	1b
2:	ldr	r0, [r8, #P_CBASE]
	orr	r0, r0, #0x81
	bl	p_crumb

	ldr	r0, [r8, #P_MODE]
	cmp	r0, #2
	beq	p_forever
	cmp	r0, #1
	beq	p_swreset
	ldr	r1, [r8, #P_WDT]
	cmp	r1, #0
	beq	p_swreset			@ pas de watchdog : reset logiciel
	ldr	r0, [r8, #P_CBASE]
	orr	r0, r0, #0x8e
	bl	p_crumb
	adr	r0, msg_wdt
	bl	p_puts
	mov	r0, #1
	bl	p_led				@ LED fixe pendant l'attente
3:	b	3b

p_swreset:
	ldr	r0, [r8, #P_CBASE]
	orr	r0, r0, #0x8f
	bl	p_crumb
	adr	r0, msg_rst
	bl	p_puts
	ldr	r1, [r8, #P_UNLK]
	cmp	r1, #0
	ldrne	r0, [r8, #P_UNLKV]
	strne	r0, [r1]
	ldr	r1, [r8, #P_RST]
	cmp	r1, #0
	ldrne	r0, [r8, #P_RSTV]
	strne	r0, [r1]
	dsb
4:	b	4b				@ si le reset n'a pas lieu : watchdog

p_forever:
	ldr	r0, [r8, #P_CBASE]
	orr	r0, r0, #0x8d
	bl	p_crumb
5:	mov	r0, #1
	bl	p_led
	ldr	r0, [r8, #P_TICKS]
	bl	p_delay
	mov	r0, #0
	bl	p_led
	ldr	r0, [r8, #P_TICKS]
	bl	p_delay
	b	5b

p_crumb:
	ldr	r1, [r8, #P_CRUMB]
	cmp	r1, #0
	strne	r0, [r1]
	dsb
	bx	lr

p_led:
	ldr	r1, [r8, #P_LED]
	cmp	r1, #0
	bxeq	lr
	ldr	r2, [r8, #P_LEDMASK]
	ldr	r3, [r1]
	cmp	r0, #0
	orrne	r3, r3, r2
	biceq	r3, r3, r2
	str	r3, [r1]
	dsb
	bx	lr

p_delay:
	ldr	r1, [r8, #P_WDT]
	cmp	r1, #0
	cmpne	r0, #0
	bxeq	lr
	ldr	r5, [r8, #P_RELOAD]
	ldr	r2, [r1, #WTCNT]
	mov	r7, #0x4000000
1:	ldr	r3, [r1, #WTCNT]
	subs	r4, r2, r3
	addmi	r4, r4, r5
	addmi	r4, r4, #1
	cmp	r4, r0
	bxhs	lr
	subs	r7, r7, #1
	bne	1b
	bx	lr

/* p_puts(r0 = chaine) : sortie polling, bornee.  Detruit r0-r5. */
p_puts:
	ldr	r1, [r8, #P_UART]
	cmp	r1, #0
	bxeq	lr
	ldr	r4, [r8, #P_UTYPE]
1:	ldrb	r2, [r0], #1
	cmp	r2, #0
	bxeq	lr
	mov	r3, #0x100000
	cmp	r4, #1
	beq	3f
2:	ldr	r5, [r1, #0x10]			@ Samsung UTRSTAT
	tst	r5, #2				@ tampon d'emission vide
	bne	21f
	subs	r3, r3, #1
	bne	2b
21:	strb	r2, [r1, #0x20]			@ UTXH
	b	1b
3:	ldr	r5, [r1, #0x18]			@ PL011 UARTFR
	tst	r5, #0x20			@ TXFF
	beq	31f
	subs	r3, r3, #1
	bne	3b
31:	str	r2, [r1]			@ UARTDR
	b	1b

msg_start:
	.asciz	"\r\nE60PAYLOAD: debut (MMU et caches coupes, copie OK)\r\n"
	.align	2
msg_wdt:
	.asciz	"E60PAYLOAD: attente du reset par le watchdog\r\n"
	.align	2
msg_rst:
	.asciz	"E60PAYLOAD: reset logiciel\r\n"
	.align	2
	.globl	e60_payload_end
e60_payload_end:
	.section .note.GNU-stack,"",%progbits
