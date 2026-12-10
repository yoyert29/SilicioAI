"""ARGMAX GUI: converts the P3 .ppm frame from tb_frame.sv to a .png (no PIL needed).
Run:  py ppm_to_png.py vga_frame_argmax.ppm vga_frame_argmax.png
"""
import struct, sys, zlib

src, dst = sys.argv[1], sys.argv[2]
tok = open(src).read().split()
assert tok[0] == "P3"
w, h = int(tok[1]), int(tok[2])
vals = bytes(int(v) for v in tok[4:4 + w * h * 3])
raw = b"".join(b"\x00" + vals[y * w * 3:(y + 1) * w * 3] for y in range(h))

def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)

with open(dst, "wb") as f:
    f.write(b"\x89PNG\r\n\x1a\n")
    f.write(chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)))
    f.write(chunk(b"IDAT", zlib.compress(raw, 9)))
    f.write(chunk(b"IEND", b""))
print(f"saved {dst} ({w}x{h})")
