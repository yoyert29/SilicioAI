"""
Cross check for the 16x16 network: read ONLY out16/*.mif and out16/nn_params_pkg.sv
(no sklearn), redo the integer math, and compare with out16/test_vectors.txt.
If this fails, the weight order in the .mif files is wrong.

Run:  python mif_reference16.py
"""
import os
import re
import sys

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "out16")


def read_mif(name, width):
    vals = []
    for line in open(os.path.join(OUT, name)):
        m = re.match(r"\s*(\d+)\s*:\s*([0-9A-Fa-f]+);", line)
        if m:
            v = int(m.group(2), 16)
            if v >= 1 << (width - 1):
                v -= 1 << width
            vals.append(v)
    return vals


def read_param(name):
    text = open(os.path.join(OUT, "nn_params_pkg.sv")).read()
    return int(re.search(rf"{name}\s*=\s*(\d+)", text).group(1))


N_IN, N_HID, M1, SHIFT = read_param("N_IN"), read_param("N_HID"), read_param("M1"), read_param("SHIFT")
w1, w2 = read_mif("w1.mif", 8), read_mif("w2.mif", 8)
b1, b2 = read_mif("b1.mif", 32), read_mif("b2.mif", 32)
assert len(w1) == N_HID * N_IN and len(w2) == 10 * N_HID, "wrong .mif sizes"


def run(x):
    h = []
    for n in range(N_HID):
        acc = b1[n] + sum(w1[n * N_IN + i] * x[i] for i in range(N_IN))     # addr = {n, i}
        h.append(min(127, (acc * M1) >> SHIFT) if acc > 0 else 0)
    logits = [b2[d] + sum(w2[d * N_HID + n] * h[n] for n in range(N_HID)) for d in range(10)]
    best = 0
    for d in range(1, 10):
        if logits[d] > logits[best]:         # ties -> lowest index, like the hardware
            best = d
    return best, logits


ok = total = 0
for line in open(os.path.join(OUT, "test_vectors.txt")):
    if line.startswith("#") or not line.strip():
        continue
    p = line.split()
    x = [int(c) for c in p[0]]
    best, logits = run(x)
    want = [int(v) for v in p[3:13]]
    total += 1
    if best == int(p[2]) and logits == want:
        ok += 1
    else:
        print(f"MISMATCH line {total}: got {best} {logits}, want {p[2]} {want}")

print(f"{ok} / {total} match (digit and all 10 logits)")
sys.exit(0 if ok == total else 1)
