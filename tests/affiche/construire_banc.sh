#!/bin/sh
# Construit le banc d'essai dans $1 : module (vrai pilote du stylet + faux ecran), faux MainApp, initrd.
# Prerequis (non fournis) : voir docs/affichage.md. A donner par des variables d'environnement :
#   NOYAU_SRC  linux-2.6.29.4 vanilla, avec les deux correctifs cites dans docs/ssh.md
#   NOYAU_OBJ  dossier ou il a ete construit (make O=...) avec tests/ssh/noyau_essai.config
#   RACINE     racine extraite du firmware de sa liseuse
#   TSP        dossier de s5pc100_tsp.c et .h (sources GPL du noyau Samsung)
#   MUSL       musl installe (bin/musl-gcc), pour le faux MainApp
#   DROPBEAR   facultatif : par defaut celui que construit src/ssh/build.sh
#   HASARD     facultatif : ajout_hasard compile (tests/ssh/ajout_hasard.c)
set -e
ICI=$(cd "$(dirname "$0")" && pwd); D=${DEPOT:-$(cd "$ICI/../.." && pwd)}
: "${1:?usage : construire_banc.sh DOSSIER}" "${NOYAU_SRC:?}" "${NOYAU_OBJ:?}" "${RACINE:?}" "${TSP:?}" "${MUSL:?}"
DROPBEAR=${DROPBEAR:-$D/koreader-port/E60/ssh/dropbear}
HASARD=${HASARD:-$D/tests/ssh/ajout_hasard}
B=$1; mkdir -p "$B/mod"; B=$(cd "$B" && pwd)
[ -d "$B/kb" ] || cp -a "$NOYAU_OBJ" "$B/kb"
cp "$ICI/noyau/faux_e60.c" "$ICI/noyau/init_module.c" "$ICI/noyau/Kbuild" "$TSP/s5pc100_tsp.c" "$TSP/s5pc100_tsp.h" "$B/mod/"
make -C "$NOYAU_SRC" O="$B/kb" M="$B/mod" ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- modules >"$B/module.log" 2>&1
"$MUSL/bin/musl-gcc" -static -Os -march=armv7-a -marm -mfloat-abi=soft -o "$B/faux_mainapp" "$ICI/noyau/faux_mainapp.c"
sh "$ICI/construire_initrd.sh" "$RACINE" "$DROPBEAR" "$HASARD" "$B/mod/faux_module.ko" "$B/faux_mainapp" "$B/initrd.gz"
cp "$NOYAU_OBJ/arch/arm/boot/zImage" "$B/zImage"
echo "banc pret : $B"
