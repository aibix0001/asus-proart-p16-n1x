#!/usr/bin/env python3
"""psf-double.py IN.psf[.gz] OUT.psf.gz: double a PSF2 console font in both directions.

Every pixel becomes a 2x2 block, so a 12x24 font becomes 24x48. The Unicode table is kept.
The largest packaged Terminus console font is 16x32; this makes a 24x48 one for the P16's
3840x2400 panel.
"""
import gzip
import struct
import sys

src, dst = sys.argv[1], sys.argv[2]
d = (gzip.open(src) if src.endswith(".gz") else open(src, "rb")).read()
assert d[:4] == b"\x72\xb5\x4a\x86", "not a PSF2 font"
version, hdr, flags, count, size, height, width = struct.unpack("<7I", d[4:32])
row = (width + 7) // 8
assert size == row * height
nrow = (2 * width + 7) // 8
out = bytearray()
for g in range(count):
    glyph = d[hdr + g * size:hdr + (g + 1) * size]
    for y in range(height):
        bits = int.from_bytes(glyph[y * row:(y + 1) * row], "big") >> (row * 8 - width)
        wide = 0
        for x in range(width):
            wide = (wide << 2) | (3 if bits >> (width - 1 - x) & 1 else 0)
        line = (wide << (nrow * 8 - 2 * width)).to_bytes(nrow, "big")
        out += line + line
head = d[:4] + struct.pack("<7I", version, 32, flags, count, nrow * 2 * height, 2 * height, 2 * width)
with gzip.open(dst, "wb") as f:
    f.write(head + bytes(out) + d[hdr + count * size:])
print(f"{width}x{height} -> {2 * width}x{2 * height}, {count} glyphs")
