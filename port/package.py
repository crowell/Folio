"""Make the offline PW6 plugin from known local inputs, without a kernel or mounts."""
from pathlib import Path
import sys, zlib, hashlib, zipfile
src = Path(__file__).resolve().parent
work = Path(sys.argv[1]).resolve()
output = work / 'folio.koplugin'
output.mkdir(parents=True, exist_ok=True)
assets = src.parent / 'guest/usr/share/folio'
parts = {'enter-folio':work/'port/enter-folio',
         'rootfs/lib/ld-musl-armhf.so.1':work/'arm/libc.so',
         'rootfs/usr/local/bin/ink':work/'arm/ink-kindle',
         'rootfs/usr/share/folio/print.bin':assets/'print.bin'}
for book in sorted((assets/'library').glob('*.txt')):
    parts['rootfs/usr/share/folio/library/' + book.name] = book
assert len(parts)==10
rows=[]
with (output/'payload.bin').open('wb') as out:
    for i,(name,path) in enumerate(parts.items()):
        data=path.read_bytes()
        rows.append('    {"%s", %d, %d, %d},' % (name,len(data),zlib.crc32(data),493 if i<3 else 420))
        out.write(data)
plugin=(src/'main.lua').read_text().replace('-- MANIFEST', '\n'.join(rows))
for mod in ['catalog','handoff','covers','books']:
    marker='-- '+mod.upper()
    assert plugin.count(marker)==1
    plugin=plugin.replace(marker,(src/(mod+'.lua')).read_text())
(output/'main.lua').write_text(plugin)
(output/'_meta.lua').write_bytes((src/'_meta.lua').read_bytes())
pack=work/'Folio-PW6.zip'
with zipfile.ZipFile(pack,'w',zipfile.ZIP_DEFLATED) as z:
    for name in ['payload.bin','_meta.lua','main.lua']:
        z.write(output/name,'koreader/plugins/folio.koplugin/'+name)
print(pack.name, hashlib.sha256(pack.read_bytes()).hexdigest())
