"""Fetch and verify the ARM build inputs. Nothing is installed globally."""
import argparse
import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from folio import ALPINE, KERNEL, PINNED

BASE = 'https://dl-cdn.alpinelinux.org/alpine/v3.23'
PACKAGES = BASE + '/main/armv7'
RELEASES = BASE + '/releases/armv7'
BUILD = ROOT / 'build'


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def fetch(path, url, digest):
    path.parent.mkdir(parents=True, exist_ok=True)
    if path.exists():
        if sha(path) != digest:
            raise SystemExit(f'Unexpected checksum for {path}. Move it aside and retry.')
        return
    print(f'Fetching {url.rsplit("/", 1)[1]}', flush=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as temp:
        incoming = Path(temp) / path.name
        subprocess.run(['curl', '-fsSL', '--proto', '=https', '--retry', '2',
                        '--connect-timeout', '15', '-o', str(incoming), url], check=True)
        if sha(incoming) != digest:
            raise SystemExit(f'Checksum mismatch for {path.name}')
        incoming.replace(path)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--qemu', action='store_true')
    parser.add_argument('--test', action='store_true')
    args = parser.parse_args()

    fetch(ALPINE, f'{RELEASES}/{ALPINE.name}', PINNED[ALPINE])
    fetch(BUILD / 'arm/musl-dev.apk', f'{PACKAGES}/musl-dev-1.2.5-r24.apk',
          '67989a17e4f8d618f4773f890ef58332bbe385d893da426ae88b192e5c97e346')
    if args.qemu or args.test:
        fetch(KERNEL, f'{RELEASES}/netboot-3.23.8/vmlinuz-lts', PINNED[KERNEL])
    if args.test:
        fetch(BUILD / 'libgcc.apk', f'{PACKAGES}/libgcc-15.2.0-r2.apk',
              'da0c58a4a46d9dea40db4cead48dc327ba3261422a21dc3d36dff6a57aa59ba1')
        fetch(BUILD / 'luajit.apk', f'{PACKAGES}/luajit-2.1_p20240815-r1.apk',
              'a8838789add7aad75fd87bdb9d857139094e6d73e4d12e3aafeef8115191373d')
