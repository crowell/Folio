"""Boot the Folio reader in a temporary RAM chroot on the ARMv7 virtual machine."""
from contextlib import contextmanager
import hashlib
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

SRC = Path(__file__).resolve().parent
sys.path.insert(0, str(SRC.parent))
import folio
import display_test


@contextmanager
def session(build):
    for path, digest in folio.PINNED.items():
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise SystemExit(f"Missing or modified base file: {path.name}")
    with tempfile.TemporaryDirectory(prefix="check-", dir=build) as tmp:
        tmp = Path(tmp)
        guest = tmp / 'guest'
        old = folio.GUEST
        try:
            shutil.copytree(old, guest)
            shutil.copyfile(SRC/'check.sh', guest/'init')
            for name in ('enter-folio', 'probe'):
                shutil.copyfile(build/name, guest/'usr/local/bin'/name)
            folio.GUEST = guest
            archive = tmp / "test.cpio.gz"
            archive.write_bytes(folio.initramfs())
        finally:
            folio.GUEST = old
        with subprocess.Popen(folio.display_command(archive), stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE) as proc:
            try:
                yield proc
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()


class Trace(display_test.Display):
    def line(self, deadline):
        line = super().line(deadline)
        if not line.startswith((b'P ', b'S ')):
            print(line.decode(errors='replace'), flush=True)
        return line


def main(build):
    with session(build) as proc:
        d = Trace(proc)
        home = d.capture("D 1797957360")
        assert len(set(home)) == 16
        first = d.capture("K enter")
        second = d.capture("K next")
        assert first != second != home
        assert d.capture("K prev") == first
        print("PASS  Folio rendered a 1264 × 1680 home screen and turned pages in both directions")
        proc.stdin.write(b'\x04')  # EOF on a guest canonical terminal.
        proc.stdin.flush()
        assert d.line(time.monotonic()+5).startswith(b'PASS  Folio exited')
        assert proc.wait(timeout=8) == 0
        print("PASS  Test machine powered off cleanly")


if __name__ == '__main__':
    main(Path(sys.argv[1]).resolve())
