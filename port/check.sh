#!/bin/sh
# This file is only copied into the RAM disk of the local test machine.
[ "$$" = 1 ] || exit 1
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
trap 'echo "TEST FAILED at exit code $?" >&2; poweroff -f' EXIT
mount -t proc proc /proc
mount -t devtmpfs devtmpfs /dev
stty -echo -opost < /dev/ttyAMA0
exec </dev/ttyAMA0 >/dev/ttyAMA0 2>&1
d=/tmp/folio.QEMU
r=$d/rootfs
app=$d/enter-folio
mkdir -m 700 "$d"
mkdir -m 755 "$r"
cp /usr/local/bin/enter-folio "$app"
mkdir -p "$r/lib" "$r/usr/local/bin" "$r/usr/share"
cp /lib/ld-musl-armhf.so.1 "$r/lib/"
cp /usr/local/bin/probe "$r/usr/local/bin/ink"
touch "$r/root-marker" /host-marker
export FOLIO_PARENT_TEST=present
expect_rejection() {
    rc=0
    "$app" "$1" 2>/dev/null || rc=$?
    test "$rc" -eq 125
}
expect_rejection /
expect_rejection "/tmp/folio.QEMU/../rootfs"
chmod 0755 "$d"
expect_rejection "$r"
chmod 0700 "$d"
chmod 0777 "$r"
expect_rejection "$r"
chmod 0755 "$r"
ln -s "$d" /tmp/folio.link
expect_rejection /tmp/folio.link/rootfs
mkdir -m 0700 /tmp/folio.redirect
ln -s "$r" /tmp/folio.redirect/rootfs
expect_rejection /tmp/folio.redirect/rootfs
echo "PASS  Rejected unsafe directory modes, paths and symlinks"
"$app" "$r" 8</host-marker
echo "PASS  Probe found uid/gid 65534, no groups or inherited fd 8, clean environment, isolated root and no-new-privileges"
cp -R /usr/share/folio "$r/usr/share/"
cp /usr/local/bin/ink "$r/usr/local/bin/ink"
"$app" "$r"
test -r /host-marker
test "$(id -u)" = 0
echo "PASS  Folio exited on stdin EOF and returned to its original launcher"
trap - EXIT
poweroff -f
