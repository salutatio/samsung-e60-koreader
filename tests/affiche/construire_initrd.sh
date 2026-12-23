#!/bin/sh
# initrd d'essai. $1 = racine extraite de l'appareil, $2 = dropbear de l'E60, $3 = ajout_hasard (tests/ssh),
# $4 = faux_module.ko, $5 = faux_mainapp, $6 = sortie. Voir docs/affichage.md.
set -e
ICI=$(cd "$(dirname "$0")" && pwd)
D=${DEPOT:-$(cd "$ICI/../.." && pwd)}
for f in src/affiche_e60/affiche_e60 src/tsp2ev/tsp2ev; do
    [ -f "$D/$f" ] || { echo "ERREUR : $f absent, lancer d'abord ${f%/*}/build.sh" >&2; exit 1; }
done
W=$(mktemp -d)
cp -a "$1/." "$W/"
cp "$ICI/init_vm.sh" "$W/init"; cp "$3" "$W/bin/ajout_hasard"; cp "$4" "$W/faux_module.ko"
Q="$W/usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin"; mkdir -p "$Q"
cp "$5" "$Q/MainApp"; cp "$5" "$W/bin/wpa_supplicant"; cp "$5" "$W/bin/udhcpc"
chmod 755 "$W/init" "$W/bin/ajout_hasard" "$Q/MainApp" "$W/bin/wpa_supplicant" "$W/bin/udhcpc"
L="$W/livraison/E60"; mkdir -p "$L"
cp "$D/koreader-port/E60/lancer_affiche.sh" "$D/src/affiche_e60/affiche_e60" "$L/"
cp "$D/koreader-port/E60/lancer_koreader.sh" "$D/koreader-port/E60/lancer_notes.sh" "$D/koreader-port/E60/menu_demarrage.sh" "$L/"
cp "$D/src/tsp2ev/tsp2ev" "$L/"
mkdir -p "$W/essai"; cp "$2" "$W/essai/dropbear"; chmod 755 "$W/essai/dropbear"
ln -s dropbear "$W/essai/dropbearkey"; ln -sf /essai/dropbear "$W/usr/bin/scp"
( cd "$W" && find . | busybox cpio -o -H newc 2>/dev/null | gzip -1 ) > "$6"
rm -rf "$W"
