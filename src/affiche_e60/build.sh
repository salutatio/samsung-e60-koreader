#!/bin/sh
# Construit affiche_e60 pour ARM EABI (Linux 2.6.29, sans libc), meme chaine que notes_e60.
set -e
cd "$(dirname "$0")"
CC=${CC:-arm-linux-gnueabi-gcc}
$CC -march=armv7-a -marm -mfloat-abi=soft -Os -Wall -Wextra -Werror \
    -ffreestanding -fno-builtin -fno-short-enums -fno-stack-protector \
    -fno-pic -fno-pie -fno-asynchronous-unwind-tables -fno-unwind-tables \
    -fno-tree-loop-distribute-patterns \
    -nostdlib -static -no-pie -Wl,--build-id=none -Wl,-z,noexecstack -s \
    -o affiche_e60 affiche_e60.c -lgcc
ls -l affiche_e60
md5sum affiche_e60
