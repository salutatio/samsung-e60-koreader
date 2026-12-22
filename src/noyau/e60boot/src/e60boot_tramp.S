/*
 * e60boot_tramp.S - trampoline "second boot" pour e60boot.ko
 *
 * Copyright (C) 2026  contributeurs E60_kernel
 * Licence : GPL v2 (comme le noyau Linux).
 *
 * Ecrit de zero. References (GPL v2) : arch/arm/mm/cache-v7.S
 * (v7_flush_dcache_all), arch/arm/mm/proc-v7.S (cpu_v7_reset),
 * et le principe de la liste d'indirection de kexec
 * (arch/arm/kernel/relocate_kernel.S, noyaux >= 2.6.30).
 *
 * Ce code est COPIE dans une page physique par le module puis execute
 * a une adresse virtuelle egale a son adresse physique (mapping 1:1
 * pose par le module). Il doit donc etre entierement independant de
 * la position : pas de pool litteral, pas d'acces a des symboles.
 *
 * Entree : r0 = adresse physique de la premiere page de la liste.
 *          IRQ/FIQ masquees, mode SVC, MMU active, VA == PA ici.
 *
 * Format de la liste (mots de 32 bits, petite-boutiste) :
 *   page 0, mots 0..3 : entree du noyau, numero de machine,
 *                       adresse des ATAG, magique 0x42303645 ("E60B")
 *   puis des paires (dst, src) :
 *     dst & 0xfff == 1 : copier 4096 octets de src vers dst & ~0xfff
 *     dst & 0xfff == 2 : src = adresse physique de la page suivante
 *     dst & 0xfff == 4 : fin de liste
 *
 * N'utilise PAS de pile.  Registres conserves : r8 = tete de liste,
 * r12 = curseur (la routine de cache n'utilise ni r6, ni r8, ni r12).
 */

	.text
	.arm
	.arch	armv7-a
	.syntax	unified

	.align	5
	.globl	e60_tramp_start
e60_tramp_start:
	cpsid	if
	mov	r8, r0

	/* 1. nettoyer + invalider tout le D-cache (L1 + L2) caches actifs */
	bl	e60_v7_flush_dcache_all

	/* 2. couper MMU (M), D-cache (C), I-cache (I), prediction (Z) */
	mrc	p15, 0, r0, c1, c0, 0
	bic	r0, r0, #0x0005
	bic	r0, r0, #0x1800
	mcr	p15, 0, r0, c1, c0, 0
	isb

	/* 3. nouveau passage cache (lignes salies entre-temps), puis
	 *    invalidation I-cache, predicteur de branchement et TLB   */
	bl	e60_v7_flush_dcache_all
	mov	r0, #0
	mcr	p15, 0, r0, c7, c5, 0		@ ICIALLU
	mcr	p15, 0, r0, c7, c5, 6		@ BPIALL
	mcr	p15, 0, r0, c8, c7, 0		@ TLBIALL
	dsb
	isb

	/* 4. copie des pages selon la liste */
	add	r12, r8, #16			@ saute l'en-tete (4 mots)
1:	ldr	r4, [r12], #4			@ dst | drapeau
	ldr	r5, [r12], #4			@ src
	and	r7, r4, #0xff
	lsr	r4, r4, #12
	lsl	r4, r4, #12
	cmp	r7, #1
	beq	2f
	cmp	r7, #2
	moveq	r12, r5
	beq	1b
	b	3f				@ 4 (fin) ou inconnu : on arrete
2:	mov	r6, #4096
21:	ldmia	r5!, {r0-r3}
	stmia	r4!, {r0-r3}
	subs	r6, r6, #16
	bne	21b
	b	1b

	/* 5. invalidation finale I-cache/BTB et saut vers le zImage */
3:	mov	r0, #0
	mcr	p15, 0, r0, c7, c5, 0		@ ICIALLU
	mcr	p15, 0, r0, c7, c5, 6		@ BPIALL
	dsb
	isb
	ldr	r9, [r8, #0]			@ entree
	ldr	r1, [r8, #4]			@ numero de machine
	ldr	r2, [r8, #8]			@ ATAG
	mov	r0, #0
	bx	r9

/*
 * Nettoyage + invalidation de tout le cache de donnees par set/way,
 * jusqu'au niveau de coherence (LoC) : couvre le L2 integre du
 * Cortex-A8.  D'apres v7_flush_dcache_all (cache-v7.S, GPL v2), sans
 * pool litteral (movw).  Detruit r0-r5, r7, r9-r11.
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

	.globl	e60_tramp_end
e60_tramp_end:
	.section .note.GNU-stack,"",%progbits
