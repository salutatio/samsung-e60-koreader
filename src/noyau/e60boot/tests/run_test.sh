#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# e60boot v0.5 - N essais QEMU independants, deux scenarios par essai :
#  A) chaine : 4 sauts noyau enchaines (generations 1->5), temoin + LED
#     verifies a chaque generation, use_shutdown alterne, l2_off en gen 3 ;
#  B) test   : saut vers la charge utile (MMU off) qui ecrit sur la PL011
#     puis demande un reset ; QEMU (-no-reboot) doit s'arreter tout seul.
#     use_shutdown = 1 pour les essais impairs, 0 pour les pairs.
# Fichiers a fournir (non inclus dans le depot, voir ../README.md) :
#   init    : init.c compile
#   MODULE  : e60boot.ko construit par "make qemu"
#   ZIMAGE  : zImage 2.6.29.4 vanilla pour realview-pb-a8
cd "$(dirname "$0")"
N=${1:-3}
MODULE=${MODULE:-../out_qemu/e60boot.ko}
ZIMAGE=${ZIMAGE:-zImage-2.6.29.4-realview-pba8}
LOGS=${LOGS:-logs}
for f in init "$MODULE" "$ZIMAGE"; do
	[ -f "$f" ] || { echo "fichier absent : $f" >&2; exit 1; }
done
mkdir -p "$LOGS"
python3 -I mkcpio.py initrd.cpio init:init:100755 "$MODULE":e60boot.ko:100644 \
	"$ZIMAGE":zImage:100644

runq() {	# $1 = journal, $2 = ajout cmdline ; renvoie la duree dans T, sortie dans EXITED
	rm -f $1
	qemu-system-arm -M realview-pb-a8 -m 128 -audio none \
		-kernel "$ZIMAGE" -initrd initrd.cpio \
		-append "console=ttyAMA0 mem=128M rdinit=/init $2" \
		-display none -no-reboot -monitor none -serial file:$1 &
	pid=$!
	T=0; EXITED=0
	while [ $T -lt 180 ]; do
		sleep 1; T=$((T+1))
		if ! kill -0 $pid 2>/dev/null; then EXITED=1; break; fi
		grep -aq "E60TEST: PASS\|E60TEST: ECHEC\|Kernel panic" $1 2>/dev/null && break
	done
	sleep 1
	if kill -0 $pid 2>/dev/null; then kill $pid 2>/dev/null; fi
	wait $pid 2>/dev/null
}

i=1
while [ $i -le $N ]; do
	log=$LOGS/chain$i.log
	runq $log "e60gen=1 e60mode=chain"
	if grep -aq "E60TEST: PASS" $log; then r=PASS; else r=FAIL; fi
	echo "essai $i chaine : $r ($T s, $(grep -ac 'Uncompressing Linux' $log) demarrages du noyau, $(grep -ac 'e60boot: demarrage du second noyau' $log) sauts e60boot, $(grep -ac 'saut effectue) OK' $log) temoins verifies)"

	sd=$((i % 2))
	log=$LOGS/test$i.log
	runq $log "e60gen=1 e60mode=test e60sd=$sd"
	if [ $EXITED = 1 ] && grep -aq "E60PAYLOAD: debut" $log && grep -aq "E60PAYLOAD: reset logiciel" $log \
	   && grep -aq "E60TEST: GO TEST" $log && ! grep -aq "E60TEST: ECHEC" $log; then r=PASS; else r=FAIL; fi
	echo "essai $i test   : $r ($T s, use_shutdown=$sd, QEMU arrete par la charge : $EXITED)"
	i=$((i+1))
done
