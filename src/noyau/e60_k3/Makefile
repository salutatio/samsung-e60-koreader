# SPDX-License-Identifier: GPL-2.0-only
# Module externe de test pour le noyau Samsung E60 (2.6.29.4)
obj-m := e60_k3.o

# Arbre noyau 2.6.29.4 + patches Samsung, deja prepare (voir docs/noyau.md) :
#   make KDIR=/chemin/vers/linux-2.6.29.4
KDIR ?= $(CURDIR)/../build/linux-2.6.29.4
K3_KCFLAGS := -std=gnu89 -fno-pic -fno-pie -mno-unaligned-access -fno-stack-protector

all:
	$(MAKE) -C $(KDIR) ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- LOCALVERSION= \
		KCFLAGS="$(K3_KCFLAGS)" M=$(CURDIR) modules

clean:
	$(MAKE) -C $(KDIR) ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- M=$(CURDIR) clean
