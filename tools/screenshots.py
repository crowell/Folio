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
    home = f'D {int(CLOCK.timestamp())} 4'
    for command, name, header in [
        (home, 'desktop', b'H 0 0 -1'),
        ('L 1 4 0 0 0 EEEE---', 'my-books', b'L 0'),
        (home, None, b'H 0 0 -1'),
        ('T 202 41', None, b'H 0 0 1'),
        ('T 325 424', 'stories', None),
        ('T 203 534', None, None),
        ('T 1002 63', 'reading', None),
    ]:
        proc.stdin.write((command + '\n').encode())
        proc.stdin.flush()
        if not command.startswith('L '):
            state = proc.stdout.readline()
            assert state.startswith(b'S 1 '), state
        if header is not None:
            line = proc.stdout.readline().rstrip()
            assert line == header, (line, header)
        line = proc.stdout.readline()
        assert line == b'R 2123520\n', line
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
        shutil.copyfile(ROOT / 'port/covers.lua', guest / 'covers.lua')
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
