#!/bin/sh
# Construit epdtest pour ARM EABI (Linux 2.6.29, sans libc)
set -e
cd "$(dirname "$0")"
CC=${CC:-arm-linux-gnueabi-gcc}
$CC -march=armv7-a -marm -mfloat-abi=soft -Os -Wall -Wextra -Werror \
    -ffreestanding -fno-builtin -fno-short-enums -fno-stack-protector \
    -fno-pic -fno-pie -fno-asynchronous-unwind-tables -fno-unwind-tables \
    -nostdlib -static -no-pie -Wl,--build-id=none -Wl,-z,noexecstack -s \
    -o epdtest epdtest.c
md5sum epdtest > epdtest.md5
ls -l epdtest
cat epdtest.md5
