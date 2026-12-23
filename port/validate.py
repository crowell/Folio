"""Exercise the real KOReader plugin and chroot with UI stubs in ARM QEMU.

Run make test from the project directory.
Requires the test-only Alpine LuaJIT and libgcc packages in build/. No mounted
volumes, Kindle connection, network adapter or shared folders are used.
"""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile
import tempfile

SRC = Path(__file__).resolve().parent
WORK = SRC.parent / "build"
sys.path.insert(0, str(SRC.parent))
import folio


def unpack(apk, guest, digest, files):
    if hashlib.sha256(apk.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Different or damaged archive: {apk}")
    with tarfile.open(apk, 'r:gz') as package:
        for entry, dest in files.items():
            if not package.getmember(entry).isfile():
                raise ValueError(f"Expected a regular file: {entry}")
            path = guest / dest
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(package.extractfile(entry).read())


INIT = """#!/bin/sh
[ "$$" = 1 ] || exit 1
set -eu
export PATH=/bin:/sbin:/usr/bin:/usr/sbin
trap 'echo "QEMU harness failed ($?)"; poweroff -f' EXIT
mount -t proc proc /proc
mount -t devtmpfs devtmpfs /dev
mount -t tmpfs -o mode=1777,size=48m tmpfs /tmp
exec </dev/ttyAMA0 >/dev/ttyAMA0 2>&1
stty -echo -opost
cd /mnt/us/koreader
mkdir -p settings
luajit -e 'assert(jit.arch=="arm" and require("ffi").os=="Linux"); print("PASS  ARM Linux and " .. jit.version)'
luajit /harness.lua
for d in /tmp/folio.*; do
    if [ -e "$d" ]; then echo "Leftover RAM directory $d"; exit 1; fi
done
echo "PASS  Temporary Folio directories removed"
echo "FOLIO-HARNESS-CLEAN-EXIT"
trap - EXIT
poweroff -f
"""


def add_luajit(work, guest):
    unpack(work/'luajit.apk', guest,
           'a8838789add7aad75fd87bdb9d857139094e6d73e4d12e3aafeef8115191373d', {
               'usr/bin/luajit-2.1.1723681758': 'usr/bin/luajit',
               'usr/lib/libluajit-5.1.so.2.1.1723681758': 'usr/lib/libluajit-5.1.so.2',
           })
    unpack(work/'libgcc.apk', guest,
           'da0c58a4a46d9dea40db4cead48dc327ba3261422a21dc3d36dff6a57aa59ba1', {'usr/lib/libgcc_s.so.1': 'usr/lib/libgcc_s.so.1'})


def image(work, guest, plugin, host_only):
    for path, digest in folio.PINNED.items():
        if hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Bad Alpine asset: {path}")
    dest = guest / 'mnt/us/koreader/plugins/folio.koplugin'
    dest.mkdir(parents=True)
    if not host_only:
        for name in ('main.lua', '_meta.lua', 'payload.bin'):
            shutil.copyfile(plugin/name, dest/name)
    add_luajit(work, guest)
    (guest/'usr/bin/lipc-set-prop').write_text("""#!/bin/sh
test "$1" = com.lab126.kppReader && test "$2" = openDocumentWithParams || exit 1
test "$3" = '{"asin":"B000000001","type":"EBOK"}' || exit 1
test "$#" -eq 3 || exit 1
touch /tmp/handoff
""")
    (guest/'init').write_text(INIT.replace('luajit /harness.lua', """
sh -c 'luajit /harness.lua || exit 1; echo "PASS  Test launcher finished"'
for n in 1 2 3 4 5; do
    [ -f /tmp/handoff ] && break
    sleep 1
done
test -f /tmp/handoff
echo "PASS  Handoff waited for launcher exit and sent the chosen title to the mock Kindle reader"
"""), encoding='ascii')
    shutil.copyfile(SRC/'harness.lua', guest/'harness.lua')
    shutil.copyfile(SRC/'fixtures.lua', guest/'fixtures.lua')
    if host_only:
        (guest/'init').write_text(INIT.replace(
            'luajit /harness.lua',
            '''luajit -e 'assert(loadfile("/harness.lua")); print("PASS  Compiled harness only")' '''
        ), encoding='ascii')
    old = folio.GUEST
    try:
        folio.GUEST = guest
        return folio.initramfs()
    finally:
        folio.GUEST = old


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--host-only', action='store_true')
    parser.add_argument('--work', type=Path, default=WORK)
    parser.add_argument('--plugin', type=Path)
    args = parser.parse_args()
    scratch = args.work / 'port'
    scratch.mkdir(parents=True, exist_ok=True)
    plugin = args.plugin or args.work / 'folio.koplugin'
    with tempfile.TemporaryDirectory(prefix="validate-", dir=scratch) as tmp:
        root = Path(tmp)
        archive = root / 'test.cpio.gz'
        archive.write_bytes(image(args.work, root/'guest', plugin, args.host_only))
        cmd = folio.display_command(archive)
        cmd[-1] = 'console=ttyAMA0,115200 rdinit=/init panic=1 quiet loglevel=3'
        try:
            guest = subprocess.run(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, timeout=55)
        except subprocess.TimeoutExpired as exc:
            print((exc.stdout or b'').decode(errors='replace'))
            raise SystemExit('QEMU harness timed out')
        print(guest.stdout.decode(errors='replace'), end='')
        if guest.returncode != 0 or b'FOLIO-HARNESS-CLEAN-EXIT' not in guest.stdout:
            raise SystemExit("The plugin did not complete a clean test boot")
        print("PASS  Test machine powered off cleanly")


if __name__ == '__main__':
    main()
