#!/bin/sh
# Package the ARM guest, native viewer and boot assets in a relocatable Mac app.
set -eu
d=$(cd "$1" && pwd)
cd "$(dirname "$0")/.."
app="$d/Folio.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$d/Folio.iconset"
swiftc -swift-version 5 -module-cache-path "$d/module-cache" mac/Icon.swift -o "$d/icon"
"$d/icon" "$d/Folio.iconset"
python3 - "$d/Folio.iconset" "$app/Resources/Folio.icns" <<'PY'
from pathlib import Path
import struct, sys
def block(key, data):
    return struct.pack('>4sI',key.encode(),len(data)+8)+data
icons = b''
for size,key,retina in [(16,'icp4','ic11'),(32,'icp5','ic12'),(128,'ic07','ic13'),
                       (256,'ic08','ic14'),(512,'ic09','ic10')]:
    for scale,tag in [('',key),('@2x',retina)]:
        data = (Path(sys.argv[1])/f'icon_{size}x{size}{scale}.png').read_bytes()
        icons += block(tag,data)
Path(sys.argv[2]).write_bytes(block('icns',icons))
PY
cp mac/Info.plist "$app/"
cp base/vmlinuz-lts "$app/Resources/"
python3 -B -c 'import folio,sys,hashlib; assert all(hashlib.sha256(p.read_bytes()).hexdigest()==d for p,d in folio.PINNED.items()); open(sys.argv[1],"wb").write(folio.initramfs())' "$app/Resources/folio.cpio.gz"
swiftc -swift-version 5 -O -warnings-as-errors -module-cache-path "$d/module-cache" mac/Display.swift -o "$app/MacOS/Folio"
codesign --force --sign - --identifier local.folio.reader "$d/Folio.app"
codesign --verify --strict "$d/Folio.app"
