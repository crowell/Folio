#!/bin/sh
# Build a static ARMv7 launcher. All inputs are local.
# Usage: sh port/build.sh build/arm/musl-dev.apk build/port
set -eu
apk=$1
mkdir -p "$2"
out=$(cd "$2" && pwd)
src=$(cd "$(dirname "$0")" && pwd)
echo "67989a17e4f8d618f4773f890ef58332bbe385d893da426ae88b192e5c97e346  $apk" | shasum -a 256 -c -
tar -xzf "$apk" -C "$out" usr/include usr/lib/crt1.o usr/lib/crti.o usr/lib/crtn.o usr/lib/libc.a
. "$src/../tools/linker.sh"
targets="enter-folio"
if [ "${3:-}" = "--test" ]; then targets="enter-folio probe"; fi
for target in $targets; do
    clang -std=gnu11 -target armv7-linux-musleabihf -mcpu=cortex-a7 -mfpu=neon-vfpv4 \
        -mfloat-abi=hard -O2 -Wall -Wextra -Werror -fno-pie -ffunction-sections -fdata-sections \
        --sysroot="$out" -c "$src/$target.c" -o "$out/$target.o"
    "$lld" -flavor gnu -m armelf_linux_eabi -static --gc-sections -s -z noexecstack \
        -o "$out/$target" "$out/usr/lib/crt1.o" "$out/usr/lib/crti.o" "$out/$target.o" \
        "$out/usr/lib/libc.a" "$out/usr/lib/crtn.o"
done
file "$out/enter-folio"
