#!/bin/sh
# Usage: sh src/build-arm.sh build/arm [kindle]
set -eu
d=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
echo "67989a17e4f8d618f4773f890ef58332bbe385d893da426ae88b192e5c97e346  $d/musl-dev.apk" | shasum -a 256 -c -
tar -xzf "$d/musl-dev.apk" -C "$d" usr/include usr/lib/crt1.o usr/lib/crti.o usr/lib/crtn.o
tar -xOzf base/alpine-minirootfs-3.23.8-armv7.tar.gz ./lib/ld-musl-armhf.so.1 > "$d/libc.so"
. ./tools/linker.sh
extra=
target=guest/usr/local/bin/ink
if [ "${2:-}" = kindle ]; then
    extra=-DFOLIO_KINDLE
    target="$d/ink-kindle"
fi
clang -std=gnu11 -target armv7-linux-musleabihf -mcpu=cortex-a7 -mfpu=neon-vfpv4 -mfloat-abi=hard -O2 -Wall -Wextra $extra --sysroot="$d" -c src/ink.c -o "$d/ink.o"
"$lld" -flavor gnu -m armelf_linux_eabi --dynamic-linker /lib/ld-musl-armhf.so.1 -o "$target" "$d/usr/lib/crt1.o" "$d/usr/lib/crti.o" "$d/ink.o" "$d/libc.so" "$d/usr/lib/crtn.o"
