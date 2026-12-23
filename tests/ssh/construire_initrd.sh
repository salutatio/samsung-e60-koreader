#!/bin/sh
# initrd d'essai. $1 = racine extraite de l'appareil, $2 = ajout_hasard (compile), $3 = sortie
# Les scripts essayes sont ceux du depot ; construire d'abord dropbear (src/ssh/build.sh).
set -e
ICI=$(cd "$(dirname "$0")" && pwd)
DEPOT=$(cd "$ICI/../.." && pwd)
[ -f "$DEPOT/koreader-port/E60/ssh/dropbear" ] || { echo "ERREUR : lancer d'abord src/ssh/build.sh" >&2; exit 1; }
W=$(mktemp -d)
cp -a "$1/." "$W/"
cp "$ICI/init_vm.sh" "$W/init"; cp "$2" "$W/bin/ajout_hasard"; chmod 755 "$W/init" "$W/bin/ajout_hasard"
L="$W/livraison"
mkdir -p "$L/E60/ssh" "$L/Custom" "$L/AV/E60" "$L/AV/Custom"
cp "$DEPOT/koreader-port/E60/ssh.sh" "$L/E60/"
cp "$DEPOT/koreader-port/E60/ssh/dropbear" "$L/E60/ssh/"
cp "$DEPOT/scripts/Custom/customrun_ssh.sh" "$L/Custom/customrun.sh"
cp "$DEPOT/scripts/Custom/telnet.sh" "$L/Custom/"
cp "$DEPOT/scripts/ssh/permarun.sh" "$L/AV/Custom/"
cp "$DEPOT/scripts/ssh/arreter_telnet.sh" "$L/AV/E60/"
( cd "$W" && find . | busybox cpio -o -H newc 2>/dev/null | gzip -1 ) > "$3"
rm -rf "$W"
