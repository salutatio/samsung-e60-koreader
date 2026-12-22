#!/bin/sh
# Construit notes_e60 pour ARM EABI (Linux 2.6.29, sans libc), meme chaine que menu_e60/tsp2ev.
# -O2 (et non -Os) : le trace des traits est dans le chemin critique de la latence.
set -e
cd "$(dirname "$0")"
CC=${CC:-arm-linux-gnueabi-gcc}
[ -f police.h ] || python3 -I genfont.py /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf > police.h
$CC -march=armv7-a -marm -mfloat-abi=soft -O2 -Wall -Wextra -Werror \
    -ffreestanding -fno-builtin -fno-short-enums -fno-stack-protector \
    -fno-pic -fno-pie -fno-asynchronous-unwind-tables -fno-unwind-tables \
    -fno-tree-loop-distribute-patterns \
    -nostdlib -static -no-pie -Wl,--build-id=none -Wl,-z,noexecstack -s \
    -o notes_e60 notes_e60.c -lgcc
ls -l notes_e60
md5sum notes_e60
