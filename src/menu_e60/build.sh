#!/bin/sh
# Construit menu_e60 pour ARM EABI (Linux 2.6.29, sans libc), meme chaine que epdtest.
# font_data.h est regenere par genfont.py (outil hote, Python + Pillow) si absent.
set -e
cd "$(dirname "$0")"
CC=${CC:-arm-linux-gnueabi-gcc}
[ -f font_data.h ] || python3 -I genfont.py /usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf > font_data.h
$CC -march=armv7-a -marm -mfloat-abi=soft -Os -Wall -Wextra -Werror \
    -ffreestanding -fno-builtin -fno-short-enums -fno-stack-protector \
    -fno-pic -fno-pie -fno-asynchronous-unwind-tables -fno-unwind-tables \
    -nostdlib -static -no-pie -Wl,--build-id=none -Wl,-z,noexecstack -s \
    -o menu_e60 menu_e60.c -lgcc
ls -l menu_e60
md5sum menu_e60
