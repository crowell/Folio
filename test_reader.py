"""Exercise the bundled ARM reader with two fresh QEMU guests, without UI access."""
from pathlib import Path
from contextlib import contextmanager
import subprocess
import folio
from display_test import Display

bundle = Path(__file__).resolve().parent / 'build/Folio.app/Contents/Resources'

@contextmanager
def session():
    cmd = folio.display_command(bundle / 'folio.cpio.gz')
    cmd[cmd.index('-kernel') + 1] = str(bundle / 'vmlinuz-lts')
    with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as proc:
        try:
            yield Display(proc)
        finally:
            proc.terminate()
            proc.wait(timeout=5)

def check():
    with session() as d:
        frame = d.capture('D 1797957360')
        assert len(set(frame)) == 16
        assert frame != d.capture('T 200 49')
        assert frame == d.capture('K back')
        assert d.capture('T 1180 1357') != frame
        assert d.capture('T 97 1357') == frame
        desk = d.capture('T 108 158')
        assert frame != desk and d.capture('T 1090 260') == frame
        print('PASS  Menu, desktop, shelf scroll and 16 gray levels')
        library = d.capture('T 152 1525')
        assert library != frame and d.capture('K library') == library
        assert d.capture('T 1060 266') != library
        d.capture('T 620 260')
        for char in 'night':
            d.capture('C ' + str(ord(char)))
        first = d.capture('K enter')
        assert d.state.split()[1] == '2'
        second = d.capture('K next')
        assert second != first and d.capture('K prev') == first
        assert d.capture('T 1060 773') == second
        saved = d.capture('T 1150 62')
        assert saved != second
        pos = d.state.split()[10]
        assert int(pos) > 0 and d.state.split()[-3:] == ['1','2',pos]
        print('PASS  Library click, list mode, title search, paging and bookmark')
        d.capture('T 1008 67')
        d.capture('T 1097 705')
        d.capture('T 907 865')
        d.capture('T 1050 1050')
        d.capture('T 573 1229')
        adjusted = d.capture('T 610 1458')
        assert d.state.split()[2:6] == ['4','1','2','1']
        assert d.state.split()[10] == pos and adjusted != saved
        state = d.state
        print('PASS  Largest size, sans serif, wide spacing, dark mode and stable text anchor')
    with session() as d:
        d.send('S ' + state)
        home = d.capture('D 1797957360')
        assert d.state == state
        assert d.capture('T 1085 1512') != home
        assert d.capture('T 400 400') == home
        d.capture('T 482 1490')
        assert d.capture('T 400 412') == adjusted
        d.capture('K back')
        d.capture('T 1130 390')
        assert d.state.split()[-1] == '0'
        print('PASS  New boot, sleep screen, restored bookmark, identical page and removal')

if __name__ == '__main__':
    check()
