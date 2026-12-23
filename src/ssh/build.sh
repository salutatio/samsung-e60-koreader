#!/bin/sh
# Construit koreader-port/E60/ssh/dropbear (binaire unique : dropbear, dropbearkey, scp)
# pour la Samsung E60 : ARMv7 (jeu d'instructions ARM), flottants logiciels, statique avec musl.
# Prerequis : arm-linux-gnueabi-gcc, make, patch, et les deux archives de sources a cote de ce
# script (non versionnees, voir docs/ssh.md). Usage : sh build.sh [repertoire_de_travail]
set -e
ICI=$(cd "$(dirname "$0")" && pwd)
DEST=$(cd "$ICI/../../koreader-port/E60" && pwd)
MD5_REFERENCE=be3bc4c81570bbaf437cbc4334a63d97
X=arm-linux-gnueabi-
CPU="-march=armv7-a -mtune=cortex-a8 -marm -mfloat-abi=soft"

MANQUE=
for A in dropbear-2026.95.tar.gz musl-1.2.4.tar.gz; do
	[ -f "$ICI/$A" ] || MANQUE="$MANQUE $A"
done
if [ -n "$MANQUE" ]; then
	echo "ERREUR : archive(s) de sources absente(s) de $ICI :$MANQUE" >&2
	echo "Elles ne sont pas dans le depot. Ou les obtenir : docs/ssh.md, « Construire dropbear »." >&2
	exit 1
fi
( cd "$ICI" && sha256sum -c SHA256SUMS.sources ) || {
	echo "ERREUR : archive differente de celle attendue (voir docs/ssh.md)" >&2; exit 1; }
for P in ${X}gcc make patch; do
	command -v $P > /dev/null || { echo "ERREUR : $P introuvable" >&2; exit 1; }
done

W=${1:-$(mktemp -d)}
mkdir -p "$W"; W=$(cd "$W" && pwd)
echo "repertoire de travail : $W"
export SOURCE_DATE_EPOCH=0 LC_ALL=C
MAPS="-ffile-prefix-map=$W=."

rm -rf "$W/musl-1.2.4" "$W/dropbear-2026.95" "$W/musl"
tar xzf "$ICI/musl-1.2.4.tar.gz" -C "$W"
tar xzf "$ICI/dropbear-2026.95.tar.gz" -C "$W"

cd "$W/musl-1.2.4"
CROSS_COMPILE=$X CC=${X}gcc CFLAGS="$CPU -Os $MAPS" ./configure --target=arm-linux-musleabi \
	--prefix="$W/musl" --syslibdir="$W/musl/lib" --disable-shared --enable-wrapper=gcc > "$W/musl.log" 2>&1
make -j4 >> "$W/musl.log" 2>&1
make install >> "$W/musl.log" 2>&1
CCM="${X}gcc -specs $W/musl/lib/musl-gcc.specs"

cd "$W/dropbear-2026.95"
patch -p1 < "$ICI/e60.patch"
cp "$ICI/localoptions.h" .
./configure --host=arm-linux-musleabi --enable-static --enable-bundled-libtom --disable-zlib \
	--disable-pam --disable-syslog --disable-shadow --disable-lastlog --disable-utmp \
	--disable-utmpx --disable-wtmp --disable-wtmpx --disable-loginfunc --disable-pututline \
	--disable-pututxline CC="$CCM" AR=${X}ar RANLIB=${X}ranlib STRIP=${X}strip \
	CFLAGS="$CPU -Os -ffunction-sections -fdata-sections $MAPS" \
	LDFLAGS="-static -Wl,--gc-sections" > "$W/configure.log" 2>&1
grep -q "^#define HAVE_OPENPTY" config.h || { echo "ERREUR : openpty non detecte"; exit 1; }
make -j4 PROGRAMS="dropbear dropbearkey scp" MULTI=1 STATIC=1 > "$W/dropbear.log" 2>&1
${X}strip -s -R .comment dropbearmulti
mkdir -p "$DEST/ssh"
cp dropbearmulti "$DEST/ssh/dropbear"
ls -l "$DEST/ssh/dropbear"
M=$(md5sum < "$DEST/ssh/dropbear" | cut -c1-32)
# ssh.sh refuse un binaire dont l'empreinte n'est pas celle-ci
sed -i "s/^MD5_ATTENDU=.*/MD5_ATTENDU=$M/" "$DEST/ssh.sh"
echo "$M  E60/ssh/dropbear (reporte dans ssh.sh)"
if [ "$M" != $MD5_REFERENCE ]; then
	echo "ATTENTION : empreinte differente de la reference ($MD5_REFERENCE)." >&2
	echo "Autre compilateur ? ssh.sh vient d'etre modifie : MD5SUMS ne lui correspond plus." >&2
fi
