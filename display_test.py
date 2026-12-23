"""Boot Folio headlessly and save one PNG for each guest display update.

Example: python3 -B display_test.py --out frames --small 'K library' 'K back'
"""
import argparse
import os
from pathlib import Path
import select
import struct
import subprocess
import tempfile
import time
import zlib

import folio

WIDTH, HEIGHT = 1264, 1680
PIXELS = WIDTH * HEIGHT
TIMEOUT = 20


def unpack_frame(data):
    """Decode literal and repeated grayscale runs into a complete panel."""
    pixels = bytearray()
    i = 0
    while i < len(data):
        control = data[i]
        i += 1
        count = (control & 127) + 1
        end = i + (1 if control >= 128 else count)
        if end > len(data) or len(pixels) + count > PIXELS // 2:
            raise ValueError('Invalid run in guest frame')
        if control >= 128:
            pixels.extend(data[i:end] * count)
        else:
            pixels.extend(data[i:end])
        i = end
    if len(pixels) != PIXELS // 2:
        raise ValueError(f'Incomplete guest frame, decoded {len(pixels)} pixels')
    for i in range(2, len(pixels)):
        pixels[i] ^= pixels[i-2]
    result = bytearray(PIXELS)
    result[::2] = pixels.translate(bytes((i >> 4) * 17 for i in range(256)))
    result[1::2] = pixels.translate(bytes((i & 15) * 17 for i in range(256)))
    return result


def half_size(pixels):
    result = bytearray()
    for i in range(0, PIXELS, 2 * WIDTH):
        top = pixels[i:i + WIDTH]
        bottom = pixels[i + WIDTH:i + 2 * WIDTH]
        blocks = zip(top[::2], top[1::2], bottom[::2], bottom[1::2])
        result.extend((a + b + c + d + 2) // 4 for a, b, c, d in blocks)
    return result


def png(pixels, width, height):
    """Encode an 8-bit grayscale PNG with unfiltered scanlines."""
    def chunk(kind, payload):
        return (struct.pack('>I', len(payload)) + kind + payload +
                struct.pack('>I', zlib.crc32(kind + payload)))

    header = struct.pack('>IIBBBBB', width, height, 8, 0, 0, 0, 0)
    rows = b''.join(b'\0' + pixels[i:i + width] for i in range(0, len(pixels), width))
    return (b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', header) +
            chunk(b'IDAT', zlib.compress(rows, 3)) + chunk(b'IEND', b''))


class Display:
    def __init__(self, process):
        self.process = process
        self.pending = bytearray()
        self.state = None
        deadline = time.monotonic() + TIMEOUT
        while not self.line(deadline).endswith(b'FOLIO/1'):
            pass

    def receive(self, deadline):
        remaining = deadline - time.monotonic()
        if remaining <= 0 or not select.select([self.process.stdout], [], [], remaining)[0]:
            raise TimeoutError(f'No guest response within {TIMEOUT}s')
        data = os.read(self.process.stdout.fileno(), 65536)
        if not data:
            raise EOFError('Guest display stream closed unexpectedly')
        self.pending.extend(data)

    def line(self, deadline):
        while b'\n' not in self.pending:
            if len(self.pending) > 65536:
                raise ValueError('Oversized guest header')
            self.receive(deadline)
        end = self.pending.index(10)
        value = bytes(self.pending[:end]).rstrip(b'\r')
        del self.pending[:end + 1]
        return value

    def send(self, command):
        if '\n' in command or '\r' in command or len(command) > 2048:
            raise ValueError('Each command must be one line of up to 2048 characters')
        self.process.stdin.write(command.encode('ascii') + b'\n')
        self.process.stdin.flush()

    def capture(self, command):
        self.send(command)
        deadline = time.monotonic() + TIMEOUT
        while True:
            header = self.line(deadline)
            if header.startswith(b'S '):
                self.state = header[2:].decode('ascii')
            elif header.startswith(b'P '):
                size = int(header[2:])
                if not 0 < size <= PIXELS * 2:
                    raise ValueError(f'Invalid guest frame byte count {size}')
                while len(self.pending) < size:
                    self.receive(deadline)
                frame = self.pending[:size]
                del self.pending[:size]
                return unpack_frame(frame)
            elif header:
                raise ValueError(f'Unexpected display header {header[:100]!r}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True, help='directory for numbered PNGs')
    parser.add_argument('--small', action='store_true', help='also save 632 by 840 previews')
    parser.add_argument('--load-state', type=Path, help='restore guest state before the first frame')
    parser.add_argument('--save-state', type=Path, help='write the latest guest state')
    parser.add_argument('commands', nargs='*', help='one quoted argument per gesture or key')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='folio-test-') as scratch:
        archive = Path(scratch) / 'root.cpio.gz'
        archive.write_bytes(folio.initramfs())
        with subprocess.Popen(folio.display_command(archive), stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as guest:
            try:
                display = Display(guest)
                if args.load_state:
                    display.state = args.load_state.read_text('ascii').rstrip('\r\n')
                    display.send('S ' + display.state)
                for i, command in enumerate(['D 1797957360', *args.commands]):
                    pixels = display.capture(command)
                    target = args.out / f'{i:02d}.png'
                    target.write_bytes(png(pixels, WIDTH, HEIGHT))
                    if args.small:
                        preview = args.out / f'{i:02d}-small.png'
                        preview.write_bytes(png(half_size(pixels), WIDTH // 2, HEIGHT // 2))
                    print(f'{target}  {command}', flush=True)
                if args.save_state:
                    if display.state is None:
                        raise RuntimeError('Guest returned no save state')
                    args.save_state.write_text(display.state + '\n', encoding='ascii')
            finally:
                if guest.poll() is None:
                    guest.terminate()
                    try:
                        guest.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        guest.kill()
                        guest.wait()


if __name__ == '__main__':
    main()
