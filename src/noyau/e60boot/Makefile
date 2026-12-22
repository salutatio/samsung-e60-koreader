# SPDX-License-Identifier: GPL-2.0-only
# e60boot.ko : construit deux variantes a partir de src/
#   make e60   -> out_e60/e60boot.ko  (arbre Samsung reconstruit)
#   make qemu  -> out_qemu/e60boot.ko (2.6.29.4 vanilla realview-pb-a8)
#   make host  -> simulation EPD/UART sur le PC (hosttest/, gcc seul)
# Arbres noyau deja prepares (voir docs/noyau.md) ; a adapter, par exemple :
#   make e60 E60_KDIR=/chemin/vers/linux-2.6.29.4
E60_KDIR  ?= $(CURDIR)/../build/linux-2.6.29.4
QEMU_KDIR ?= $(CURDIR)/../build/qemu_kbuild
KCF := -std=gnu89 -fno-pic -fno-pie -mno-unaligned-access -fno-stack-protector -fno-dwarf2-cfi-asm
MK  := ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- LOCALVERSION=

all: e60 qemu

out_%/Kbuild: src/Kbuild src/e60boot.c src/e60boot_hw.h src/e60boot_tramp.S
	mkdir -p out_$*
	cp src/Kbuild out_$*/Kbuild
	cp src/e60boot.c out_$*/e60boot_main.c
	cp src/e60boot_hw.h out_$*/e60boot_hw.h
	cp src/e60boot_tramp.S out_$*/e60boot_tramp.S

e60: out_e60/Kbuild
	$(MAKE) -C $(E60_KDIR) $(MK) KCFLAGS="$(KCF)" M=$(CURDIR)/out_e60 modules
	cp out_e60/e60boot.ko out_e60/e60boot.debug.ko
	arm-linux-gnueabi-strip --strip-debug out_e60/e60boot.ko
	cd out_e60 && md5sum e60boot.ko > e60boot.ko.md5

qemu: out_qemu/Kbuild
	$(MAKE) -C $(QEMU_KDIR) $(MK) KCFLAGS="$(KCF) -fcommon" M=$(CURDIR)/out_qemu modules
	cp out_qemu/e60boot.ko out_qemu/e60boot.debug.ko
	arm-linux-gnueabi-strip --strip-debug out_qemu/e60boot.ko
	cd out_qemu && md5sum e60boot.ko > e60boot.ko.md5

host:
	sh hosttest/run.sh

clean:
	rm -rf out_e60 out_qemu

.PHONY: all e60 qemu host clean
