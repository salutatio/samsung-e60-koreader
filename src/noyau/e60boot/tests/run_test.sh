#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Lance N essais QEMU independants ; chaque essai enchaine 4 sauts e60boot
# (generations 1->5). Arret des que "E60TEST: PASS" ou "ECHEC" apparait.
# Fichiers a fournir (non inclus dans le depot, voir ../README_K4.md) :
#   init    : init.c compile
#   MODULE  : e60boot.ko construit par "make qemu"
#   ZIMAGE  : zImage 2.6.29.4 vanilla pour realview-pb-a8
cd "$(dirname "$0")"
MODULE=${MODULE:-../out_qemu/e60boot.ko}
ZIMAGE=${ZIMAGE:-zImage-2.6.29.4-realview-pba8}
LOGS=${LOGS:-logs}
for f in init "$MODULE" "$ZIMAGE"; do
	[ -f "$f" ] || { echo "fichier absent : $f" >&2; exit 1; }
done
mkdir -p "$LOGS"
N=${1:-3}
python3 -I mkcpio.py initrd.cpio init:init:100755 "$MODULE":e60boot.ko:100644 \
	"$ZIMAGE":zImage:100644
i=1
while [ $i -le $N ]; do
	log=$LOGS/run$i.log
	rm -f $log
	qemu-system-arm -M realview-pb-a8 -m 128 -audio none \
		-kernel "$ZIMAGE" -initrd initrd.cpio \
		-append "console=ttyAMA0 mem=128M rdinit=/init e60gen=1" \
		-display none -no-reboot -monitor none -serial file:$log &
	pid=$!
	t=0
	while [ $t -lt 180 ]; do
		sleep 1; t=$((t+1))
		grep -aq "E60TEST: PASS\|E60TEST: ECHEC\|Kernel panic" $log 2>/dev/null && break
	done
	sleep 1; kill $pid 2>/dev/null; wait $pid 2>/dev/null
	if grep -aq "E60TEST: PASS" $log; then r=PASS; else r=FAIL; fi
	echo "essai $i : $r ($t s, $(grep -ac 'Uncompressing Linux' $log) demarrages du noyau, $(grep -ac 'e60boot: demarrage du second noyau' $log) sauts e60boot)"
	i=$((i+1))
done
