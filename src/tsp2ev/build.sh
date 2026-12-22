#!/bin/sh
# Construit tsp2ev pour ARM EABI (Linux 2.6.29, sans libc) + test unitaire hote
set -e
cd "$(dirname "$0")"
CC=${CC:-arm-linux-gnueabi-gcc}
$CC -march=armv7-a -marm -mfloat-abi=soft -Os -Wall -Wextra -Werror \
    -ffreestanding -fno-builtin -fno-short-enums -fno-stack-protector \
    -fno-pic -fno-pie -fno-asynchronous-unwind-tables -fno-unwind-tables \
    -nostdlib -static -no-pie -Wl,--build-id=none -Wl,-z,noexecstack -s \
    -o tsp2ev tsp2ev.c
ls -l tsp2ev
md5sum tsp2ev
# Test unitaire de la traduction enregistrement -> input_event (compile natif)
if [ "$1" = "test" ]; then
    ${HOSTCC:-cc} -DTEST_HOTE -Wall -Wextra -Werror -O2 -o /tmp/tsp2ev_test_hote tsp2ev.c
    /tmp/tsp2ev_test_hote
fi
