#!/bin/sh
# /init de la machine virtuelle : memes montages que rcS, avec vfat a la place de RFS.
PATH=/sbin:/usr/sbin:/bin:/usr/bin; export PATH
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t tmpfs tmpfs /tmp -o size=64m
OPT=$(sed -n 's/.*fatopt=\([^ ]*\).*/\1/p' /proc/cmdline)
for D in 0 1; do mkdosfs /dev/ram$D > /dev/null 2>&1; done
mount -t vfat -o ${OPT:-umask=022} /dev/ram1 /root
mount -t vfat -o ${OPT:-umask=022} /dev/ram0 /home
cp -r /livraison/* /home/
mount devpts /dev/pts -t devpts
ifconfig lo up
ifconfig eth0 10.0.2.15 netmask 255.255.255.0 up
HOME=/root; export HOME
stty -echo
echo VM-PRETE
while :; do /bin/sh; done
