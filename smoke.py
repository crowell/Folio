"""Drive the real guest like a keyboard user, checking each serial response."""
import os
import select
import subprocess
import time


def test(command):
    guest = subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, bufsize=0)
    buf = bytearray()

    def expect(marker, timeout=20):
        until = time.monotonic() + timeout
        while marker.encode() not in buf:
            ready, _, _ = select.select([guest.stdout], [], [], max(0, until - time.monotonic()))
            block = os.read(guest.stdout.fileno(), 8192) if ready else b''
            if not block:
                raise RuntimeError(f'Expected {marker!r}, got {buf.decode(errors="replace")!r}')
            buf.extend(block)
        end = buf.index(marker.encode()) + len(marker)
        result = bytes(buf[:end]).decode(errors='replace')
        del buf[:end]
        return result

    def send(keys):
        guest.stdin.write((keys + '\n').encode())

    def screen(keys, wanted):
        send(keys)
        expect(wanted)
        expect('  > ')

    try:
        print(expect('Custom init running as PID 1 on linux,dummy-virt').strip())
        expect('  > ')
        screen('r', 'Page 1 of 3')
        screen('n', 'Page 2 of 3')
        screen('n', 'Page 3 of 3')
        screen('p', 'Page 2 of 3')
        screen('h', 'Page 2 of 3')
        screen('r', 'Page 2 of 3')
        screen('h', '[s] Shell')
        print('PASS  Three pages, forward, back and resume in RAM')
        screen('i', 'Alpine Linux 3.23.8')
        screen('', '[s] Shell')
        print('PASS  Live system information')
        send('s')
        expect('folio # ')
        send('uname -m && cat /etc/alpine-release && echo $((6144 + 7))')
        expect('armv7l')
        expect('3.23.8')
        expect('6151')
        expect('folio # ')
        screen('exit', 'Page 2 of 3')
        print('PASS  ARMv7 shell, arithmetic and return to reader')
        send('q')
        expect('Folio is shutting down.')
        if guest.wait(timeout=8) != 0:
            raise RuntimeError('Unclean exit from QEMU')
        print('PASS  Guest powered off and QEMU exited')
    finally:
        if guest.poll() is None:
            guest.kill()
            guest.wait()
        guest.stdin.close()
        guest.stdout.close()
