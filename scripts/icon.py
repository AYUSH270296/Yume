"""Puts Yume's icon into mpv.exe, so that the taskbar shows it. Usage: icon.py mpv.exe Yume.ico
The pictures are replaced where they are, and nothing else in the program changes."""
import io, struct, sys
from PIL import Image
exe, ico = sys.argv[1:]; b = bytearray(open(exe, "rb").read()); u = lambda f, at: struct.unpack_from("<" + f, b, at)
pe = u("I", 0x3C)[0]; sections, head = u("H", pe + 6)[0], u("H", pe + 20)[0]
S = [u("8sIIII", pe + 24 + head + 40 * i) for i in range(sections)]
at = lambda rva: next(rva - va + raw for _, size, va, n, raw in S if va <= rva < va + max(size, n))
root = at(u("I", pe + 24 + 112 + 16)[0]) # the third entry of the data directories: resources
def entries(d):
    named, ids = u("HH", d + 12)
    return [u("II", d + 16 + 8 * i) for i in range(named + ids)]
def leaves(d): # type -> id -> language -> data
    for name, off in entries(d):
        if off >> 31: yield from ((name, x) for _, x in leaves(root + (off & 0x7FFFFFFF)))
        else: yield name, root + off
icons = {}; source = Image.open(ico); biggest = max(source.ico.sizes()); source = source.ico.getimage(biggest).convert("RGBA"); changed = 0
for kind, off in entries(root):
    if kind != 3: continue
    for number, leaf in leaves(root + (off & 0x7FFFFFFF)):
        rva, size = u("II", leaf); p = at(rva); old = bytes(b[p:p + size])
        if old[:4] == b"\x89PNG":
            w, h = struct.unpack(">II", old[16:24])
            for side in (w, 192, 160, 128): # a smaller picture when this one needs more room
                out = io.BytesIO(); im = source.resize((side, side), Image.LANCZOS); im.save(out, "PNG", optimize=True); new = out.getvalue()
                if len(new) > size: out = io.BytesIO(); im.quantize(255, method=Image.Quantize.FASTOCTREE).save(out, "PNG", optimize=True); new = out.getvalue()
                if len(new) <= size: break
            else: sys.exit("the large icon does not fit")
            struct.pack_into("<I", b, leaf + 4, len(new)); new += bytes(size - len(new))
        else:
            hs, w, h2, planes, bits = struct.unpack("<IiiHH", old[:16]); h = h2 // 2; assert bits == 32, bits
            im = source.resize((w, h), Image.LANCZOS).transpose(Image.FLIP_TOP_BOTTOM); r, g, bl, a = im.split()
            new = old[:hs] + Image.merge("RGBA", (bl, g, r, a)).tobytes(); new += bytes(size - len(new)) # an empty mask: the picture has its own transparency
        assert len(new) == size; b[p:p + size] = new; changed += 1; print("icon", number, size, "bytes")
if not changed: sys.exit("no icons found")
open(exe, "wb").write(b)
