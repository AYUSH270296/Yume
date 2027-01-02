#!/usr/bin/env python3
"""Turns mpv's program for the Mac into a library, so that Yume can load it into its own window.
The official download has everything Yume needs, but only as a program. A program and a library hold the same code
and the same list of functions; they differ in a few entries at the start of the file, which are rewritten here.
usage: player-library.py mpv libmpv.dylib"""
import struct, sys
src, dst = sys.argv[1:3]
d = bytearray(open(src, "rb").read())
magic, cpu, sub, kind, n, size, flags, _ = struct.unpack_from("<8I", d)
assert magic == 0xFEEDFACF and kind == 2, "not a 64-bit Mac program"
SEGMENT, LOAD_DYLINKER, CODE_SIGNATURE, MAIN, RPATH, ID_DYLIB = 0x19, 0xE, 0x1D, 0x80000028, 0x8000001C, 0xD
commands, at, first = [], 32, len(d)
for _ in range(n):
    c, s = struct.unpack_from("<2I", d, at)
    b = bytearray(d[at:at + s]); at += s
    if c == SEGMENT:
        if b[8:24].rstrip(b"\0") == b"__PAGEZERO":  # 4 GB of nothing below a program; a library may not have that
            struct.pack_into("<2Q", b, 24, 0xFFFFC000, 0x4000)
        for i in range(struct.unpack_from("<I", b, 64)[0]):
            offset = struct.unpack_from("<I", b, 72 + i * 80 + 48)[0]
            if offset: first = min(first, offset)
    if c in (LOAD_DYLINKER, MAIN, CODE_SIGNATURE) or c == RPATH and b"/usr/local" in b or c == RPATH and b"/opt/" in b: continue
    commands.append(bytes(b))
name = b"@rpath/libmpv.dylib\0"; name += b"\0" * (-len(name) % 8)
commands.insert(next(i for i, c in enumerate(commands) if struct.unpack_from("<I", c)[0] != SEGMENT), struct.pack("<6I", ID_DYLIB, 24 + len(name), 24, 1, 0x10000, 0x10000) + name)
body = b"".join(commands)
assert 32 + len(body) <= first, "no room at the start of the file"
struct.pack_into("<8I", d, 0, magic, cpu, sub, 6, len(commands), len(body), flags & ~0x200000 | 0x100000, 0)
d[32:first] = body + b"\0" * (first - 32 - len(body))
open(dst, "wb").write(d)
print(f"{dst}: {len(commands)} entries, {first - 32 - len(body)} bytes to spare")
