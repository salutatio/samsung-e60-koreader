#!/bin/sh
# Construit tsp2ev_notes pour ARM EABI (Linux 2.6.29, sans libc)
set -e
cd "$(dirname "$0")"
CC=${CC:-arm-linux-gnueabi-gcc}
$CC -march=armv7-a -marm -mfloat-abi=soft -Os -Wall -Wextra -Werror \
    -ffreestanding -fno-builtin -fno-short-enums -fno-stack-protector \
    -fno-pic -fno-pie -fno-asynchronous-unwind-tables -fno-unwind-tables \
    -nostdlib -static -no-pie -Wl,--build-id=none -Wl,-z,noexecstack -s \
    -o tsp2ev_notes tsp2ev_notes.c
ls -l tsp2ev_notes
md5sum tsp2ev_notes
