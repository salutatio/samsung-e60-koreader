#!/bin/sh
# /init de la machine virtuelle d'essai (d'apres tests/ssh/init_vm.sh) : montages de rcS, faux
# peripheriques, faux MainApp a la place du vrai, lancement comme rcS.
PATH=/sbin:/usr/sbin:/bin:/usr/bin; export PATH
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /tmp -o size=64m
for D in 0 1; do mkdosfs /dev/ram$D > /dev/null 2>&1; done
mount -t vfat -o umask=022 /dev/ram1 /root
mount -t vfat -o umask=022 /dev/ram0 /home
cp -r /livraison/* /home/
mount devpts /dev/pts -t devpts
insmod /faux_module.ko
mkdir -p /dev/input
mknod /dev/fb0 c 29 0; mknod /dev/panneau c 29 1; mknod /dev/journal_ecran c 29 2
mknod /dev/input/event0 c 230 0; mknod /dev/ttySAC2 c 231 0; mknod /dev/input/s5p_tsp c 215 1
ifconfig lo up
ifconfig eth0 10.0.2.15 netmask 255.255.255.0 up
stty -echo
: > /tmp/ma_deconnecte
(
  export QWS_MOUSE_PROTO=s5pc100_mouseplugin QWS_KEYBOARD=s5pc100_keypad_plugin
  export LD_LIBRARY_PATH=/lib LANG=ko_KR.UTF-8 LC_ALL=ko_KR.UTF-8 HOME=/root
  cd /usr/local/Trolltech/QtEmbedded-4.5.1-arm/bin && exec ./MainApp -qws
) > /dev/null 2>&1 < /dev/null &
HOME=/root; export HOME
echo VM-PRETE
while :; do /bin/sh; done
