#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# usage : run_putc.sh kernel.bin   (uImage d'origine, 64 octets d'en-tete)
K=$(realpath "$1") && cd "$(dirname "$0")" || exit 1
B=$(mktemp -d) || exit 1
trap 'rm -rf "$B"' EXIT
dd if="$K" of="$B/zImage" bs=64 skip=1 2>/dev/null
[ "$(md5sum < "$B/zImage" | cut -c1-32)" = eac95e7c77e0edea09e560b2b4832796 ] || { echo "zImage inattendu"; exit 1; }
arm-linux-gnueabi-gcc -static -marm -O1 -w -o "$B/p" putc_zimage.c || exit 1
for v in 0x1 0x51 0x0; do qemu-arm "$B/p" "$B/zImage" $v; done
