"""Rebuild a disposable ARMv7 initramfs and boot it on QEMU's generic virt board."""
import argparse
import gzip
import hashlib
from pathlib import Path, PurePosixPath
import shutil
import stat
import subprocess
import tarfile
import tempfile

HERE = Path(__file__).resolve().parent
GUEST = HERE / 'guest'
ALPINE = HERE / 'base/alpine-minirootfs-3.23.8-armv7.tar.gz'
KERNEL = HERE / 'base/vmlinuz-lts'
PINNED = {
    ALPINE: 'ef53a3a88f1a4d1ff7c3487b2d388ad55b192e3d59cb250e2e24731422a58c5c',
    KERNEL: '3466d10ffe6c8b45244d6af12f4c61668f49070de114f3c762b54a37e240a562',
}


def initramfs():
    """Construct a newc archive in memory. Never unpack guest paths on the host."""
    entries = {}
    with tarfile.open(ALPINE, 'r:gz') as root:
        for item in root:
            path = PurePosixPath(item.name)
            if path == PurePosixPath('.'):
                continue
            if path.is_absolute() or '..' in path.parts:
                raise ValueError(item.name)
            if item.isdir():
                mode, data = stat.S_IFDIR, b''
            elif item.issym():
                mode, data = stat.S_IFLNK, item.linkname.encode()
            elif item.isfile():
                mode, data = stat.S_IFREG, root.extractfile(item).read()
            else:
                raise ValueError(item.name)
            entries[str(path)] = mode | item.mode, data, item.uid, item.gid
    for item in sorted(GUEST.rglob('*')):
        path = item.relative_to(GUEST).as_posix()
        if item.name.startswith('.') or item.is_symlink():
            continue
        if item.is_dir():
            entries.setdefault(path, (stat.S_IFDIR | 0o755, b'', 0, 0))
        elif item.is_file():
            perms = 0o755 if path == 'init' or '/bin/' in path else 0o644
            entries[path] = stat.S_IFREG | perms, item.read_bytes(), 0, 0
    entries['dev/console'] = stat.S_IFCHR | 0o600, b'', 0, 0
    entries['TRAILER!!!'] = 0, b'', 0, 0
    out = bytearray()
    for ino, (name, (mode, data, uid, gid)) in enumerate(entries.items(), start=1):
        path = name.encode() + b'\x00'
        major, minor = (5, 1) if name == 'dev/console' else (0, 0)
        fields = (ino, mode, uid, gid, 2 if stat.S_ISDIR(mode) else 1, 0,
                  len(data), 0, 0, major, minor, len(path), 0)
        out.extend(('070701' + ''.join(f'{n:08x}' for n in fields)).encode())
        out.extend(path)
        out.extend(bytes(-len(out) % 4))
        out.extend(data)
        out.extend(bytes(-len(out) % 4))
    out.extend(bytes(-len(out) % 512))
    return gzip.compress(bytes(out), compresslevel=2, mtime=0)


def display_command(archive):
    return [shutil.which('qemu-system-arm') or 'qemu-system-arm', '-machine', 'virt',
            '-cpu', 'cortex-a7', '-m', '256M', '-nodefaults', '-nic', 'none',
            '-display', 'none', '-monitor', 'none', '-serial', 'stdio', '-no-reboot',
            '-kernel', str(KERNEL), '-initrd', str(archive), '-append',
            'console=ttyAMA0,115200 rdinit=/init panic=1 quiet loglevel=0 folio_display']


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--test', action='store_true', help='exercise the guest over the serial console')
    parser.add_argument('--verbose', action='store_true', help='show kernel messages')
    args = parser.parse_args()
    qemu = shutil.which('qemu-system-arm')
    if not qemu:
        raise SystemExit('Folio needs qemu-system-arm on PATH.')
    for path, expected in PINNED.items():
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != expected:
            raise SystemExit(f'Missing or modified base file: {path.name}')
    print('Booting Folio in QEMU. No network, shared folders or disk drives.', flush=True)
    with tempfile.TemporaryDirectory(prefix='folio-') as scratch:
        archive = Path(scratch) / 'root.cpio.gz'
        archive.write_bytes(initramfs())
        args_linux = 'console=ttyAMA0,115200 rdinit=/init panic=1'
        if not args.verbose:
            args_linux += ' quiet loglevel=3'
        command = [qemu, '-machine', 'virt', '-cpu', 'cortex-a7', '-m', '256M',
                   '-nodefaults', '-nic', 'none', '-display', 'none', '-monitor', 'none',
                   '-serial', 'stdio', '-no-reboot', '-kernel', str(KERNEL),
                   '-initrd', str(archive), '-append', args_linux]
        if args.test:
            from smoke import test
            test(command)
        else:
            try:
                raise SystemExit(subprocess.call(command))
            except KeyboardInterrupt:
                raise SystemExit(130)


if __name__ == '__main__':
    main()
