"""Capture the Kindle renderer under QEMU with an isolated catalog fixture."""
import datetime
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import folio
import display_test
from port.validate import add_luajit

OUT = ROOT / 'docs/screenshots'
CLOCK = datetime.datetime(2026, 10, 17, 9, 41, tzinfo=datetime.timezone.utc)
W, H = 1264, 1680


def capture(proc):
    assert proc.stdout.readline().rstrip() == b'FOLIO/1'
    for command, name in [
        (f'D {int(CLOCK.timestamp())} 4', 'desktop'),
        ('T 202 41', None),
        ('T 325 424', 'stories'),
        ('T 203 534', None),
        ('T 1002 63', 'reading'),
    ]:
        proc.stdin.write((command + '\n').encode())
        proc.stdin.flush()
        assert proc.stdout.readline().startswith(b'S 1 ')
        if name == 'desktop' or command == 'T 202 41':
            assert proc.stdout.readline() == b'H 0 0\n'
        assert proc.stdout.readline() == b'R 2123520\n'
        pixels = proc.stdout.read(W * H)
        assert len(pixels) == W * H
        if name:
            (OUT / f'{name}.png').write_bytes(display_test.png(pixels, W, H))


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        guest = Path(tmp) / 'guest'
        shutil.copytree(folio.GUEST, guest)
        shutil.copyfile(ROOT / 'build/arm/ink-kindle', guest / 'usr/local/bin/ink')
        add_luajit(ROOT / 'build', guest)
        shutil.copyfile(ROOT / 'tools/preview.lua', guest / 'preview.lua')
        shutil.copyfile(ROOT / 'port/books.lua', guest / 'books.lua')
        init = guest / 'init'
        init.write_text(init.read_text().replace(
            '/usr/local/bin/ink </dev/ttyAMA0 >/dev/ttyAMA0',
            '/usr/local/bin/ink </dev/ttyAMA0 | luajit /preview.lua >/dev/ttyAMA0'))
        folio.GUEST = guest
        archive = Path(tmp) / 'capture.cpio.gz'
        archive.write_bytes(folio.initramfs())
        with subprocess.Popen(folio.display_command(archive), stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as proc:
            try:
                capture(proc)
            finally:
                proc.terminate()
                proc.wait(timeout=5)


if __name__ == '__main__':
    main()
