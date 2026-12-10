"""
16 MACs: w1 as a wide ROM, 16 weights per word.

Reads out16/w1.hex (8192 words, addr = n*256 + i) and writes
out16/w1_wide.mif and out16/w1_wide.hex: 512 words of 128 bits.
Word {n, b} (n = neuron 0..31, b = block of 16 pixels 0..15) holds the
weights of pixels b*16 + 0 .. b*16 + 15 of neuron n; lane k is bits [8k+7:8k].
Same weights, only reordered. train16.py calls write_w1_wide() after export().

Run:  py make_w1_wide.py
"""
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out16")
LANES = 16


def write_w1_wide(w1_bytes, out=OUT):
    """w1_bytes: 8192 ints 0..255 (two's complement bytes), addr = n*256 + i."""
    assert len(w1_bytes) == 8192
    words = []
    for a in range(len(w1_bytes) // LANES):            # a = n*16 + b
        lanes = w1_bytes[a * LANES:(a + 1) * LANES]       # pixels b*16 .. b*16+15
        words.append("".join(f"{v & 0xFF:02X}" for v in reversed(lanes)))   # lane 15 on the left
    with open(os.path.join(out, "w1_wide.mif"), "w") as f:
        f.write(f"WIDTH=128;\nDEPTH={len(words)};\n")
        f.write("ADDRESS_RADIX=UNS;\nDATA_RADIX=HEX;\n\nCONTENT BEGIN\n")
        for a, w in enumerate(words):
            f.write(f"    {a} : {w};\n")
        f.write("END;\n")
    with open(os.path.join(out, "w1_wide.hex"), "w") as f:
        f.write("\n".join(words) + "\n")
    return words


if __name__ == "__main__":
    w1 = [int(line, 16) for line in open(os.path.join(OUT, "w1.hex")) if line.strip()]
    words = write_w1_wide(w1)
    # check: lane k of word {n, b} must be w1[n*256 + b*16 + k]
    for a, w in enumerate(words):
        for k in range(LANES):
            assert int(w[(15 - k) * 2:(15 - k) * 2 + 2], 16) == w1[a * LANES + k]
    print(f"Wrote w1_wide.mif / w1_wide.hex: {len(words)} words x 128 bits (check OK)")
