# Building Folio

Use macOS with the Xcode Command Line Tools, Python 3.9 or newer, and LLVM’s `lld`. If you use Homebrew, `brew install lld` provides the linker. The build can also use the `rust-lld` included with a Rust toolchain installed via rustup. Set `LLD` to the path of either executable to choose it explicitly.

## Kindle

```sh
git clone git@github.com:crowell/Folio.git
cd Folio
make kindle
```

The first build downloads the Alpine ARMv7 root filesystem and musl development files, verifies their checksums, and generates the type and icon sheets locally with AppKit. The build uses Iowan Old Style and Menlo. If Iowan Old Style is missing, install it in Font Book.

Copy `build/folio.koplugin` to the Kindle’s `koreader/plugins/` directory. The same folder is packaged in `build/Folio-PW6.zip`. Use the generated plugin. The Lua files under [port](../port/) are source templates.

## Mac demo

Install QEMU with `qemu-system-arm` on your path, then run the following commands.

```sh
make mac
open build/Folio.app
```

The Mac demo boots Alpine Linux in QEMU and includes the six sample stories. It has no access to the Kindle library. Use the arrow keys to turn pages, **⌘B** to bookmark, and **Esc** to go back.

## Tests and screenshots

With QEMU installed, `make test` checks the temporary chroot, touchscreen controls, cover rendering and fallbacks, library filters, and exit paths. The tests use a synthetic catalog and stand-ins for KOReader and the Kindle reader. After `make mac`, run `python3 -B test_reader.py` to test the Mac bundle or `./Run.command --test` for the text console.

`make screenshots` captures the Kindle renderer in QEMU. The [preview](../tools/preview.lua) supplies four example books with jackets made from Folio’s illustrations. It uses local fonts in place of KOReader’s text widgets. These books appear only in the screenshots. The plugin reads the device library. Full-size PNGs live in [docs/screenshots](screenshots/).

The [download script](../tools/prepare.py) lists the Alpine packages. The [emulator](../folio.py) pins the kernel and root filesystem. The kernel is for QEMU only.
