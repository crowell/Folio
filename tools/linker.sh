# Sourced by the reader and the chroot launcher. Either lld or rust-lld works.
if [ -n "${LLD:-}" ]; then
    lld="$LLD"
elif command -v lld >/dev/null 2>&1; then
    lld=lld
elif command -v rustup >/dev/null 2>&1; then
    rustc_bin=$(rustup which rustc)
    host=$("$rustc_bin" -vV | sed -n 's/^host: //p')
    lld=$("$rustc_bin" --print sysroot)/lib/rustlib/$host/bin/rust-lld
fi
if [ -z "${lld:-}" ] || ! command -v "$lld" >/dev/null 2>&1; then
    echo 'Install LLVM lld or set LLD to the path of rust-lld.' >&2
    exit 1
fi
