"""
EE4322 Final Project - SilicioAI 16x16 version (feature/16x16)

Same idea as train.py, but the input is a 16x16 grid (256 pixels) and the
network is 256 -> 32 -> 10. Trained on USPS (9,298 real handwritten digits,
16x16), quantized with exactly the same integer model as train.py.

Run:   py train16.py            (full run: load, train, quantize, export to out16/)
       py train16.py --check    (only load USPS and print ASCII examples, no training)

Needs data/usps.bz2 and data/usps.t.bz2 (see load_usps for the links).
Outputs go to ./out16/   (./out/ of the 8x8 design is never touched)
"""
import bz2
import os
import sys
import time

import numpy as np
from scipy.ndimage import zoom
from sklearn.neural_network import MLPClassifier

# Reuse the 8x8 code: same quantization, same integer model, same .mif writer
from train import quantize_model, int_inference, check_ranges, write_mif, shift_image, SHIFT

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(HERE, "data")
OUT = os.path.join(HERE, "out16")

SEED = 42
N_SIDE = 16
N_IN = N_SIDE * N_SIDE        # 256
HIDDEN = 32
N_OUT = 10
THRESHOLD16 = 0.0             # USPS values go -1 (background) .. +1 (ink); v > THRESHOLD16 -> 1
N_TEST_VECTORS = 50
N_SHIFTED_COPIES = 4          # random shifts of +-1 / +-2 cells per training image
SMALL_SIZES = (11, 12, 13)    # people draw smaller than USPS: shrink the digit to this many cells
USPS_URL = "https://www.csie.ntu.edu.tw/~cjlin/libsvmtools/datasets/multiclass/"


# ---------------------------------------------------------------- data
def read_libsvm(path):
    """
    LIBSVM lines: 'label i:v i:v ...'. A missing index means 0, so start from
    256 zeros and only fill what is there. Labels are 1..10, digit = label - 1.
    Returns grey images (N, 16, 16) in -1..+1, row 0 on top, and the digits.
    """
    X, y = [], []
    with bz2.open(path, "rt") as f:
        for line in f:
            parts = line.split()
            if not parts:
                continue
            v = np.zeros(N_IN)
            for tok in parts[1:]:
                i, val = tok.split(":")
                i = int(i)
                if 1 <= i <= N_IN:
                    v[i - 1] = float(val)
            X.append(v.reshape(N_SIDE, N_SIDE))
            y.append(int(float(parts[0])) - 1)
    return np.array(X), np.array(y, dtype=np.int64)


def load_usps(path=DATA):
    """Official USPS split: 7,291 train and 2,007 test. Returns grey images (-1..+1)."""
    files = [os.path.join(path, "usps.bz2"), os.path.join(path, "usps.t.bz2")]
    missing = [f for f in files if not os.path.exists(f)]
    if missing:
        sys.exit("Missing USPS files:\n  " + "\n  ".join(missing) +
                 f"\nDownload them into {path}:\n  {USPS_URL}usps.bz2\n  {USPS_URL}usps.t.bz2")
    Xtr, ytr = read_libsvm(files[0])
    Xte, yte = read_libsvm(files[1])
    return Xtr, ytr, Xte, yte


def binarize(grey):
    return (grey > THRESHOLD16).astype(np.int64)


def load_own(path=os.path.join(DATA, "own16.txt")):
    """
    Optional: our own drawings from the resolution tester ('Bits para train.py', 16).
    Line: 256 bits (row 0 first) label id. Returns None if the file does not exist.
    """
    if not os.path.exists(path):
        return None
    X, y, ids = [], [], []
    with open(path) as f:
        for line in f:
            parts = line.split()
            if len(parts) < 2 or line.startswith("#") or len(parts[0]) != N_IN:
                continue
            X.append(np.array([int(c) for c in parts[0]]).reshape(N_SIDE, N_SIDE))
            y.append(int(parts[1]))
            ids.append(parts[2] if len(parts) > 2 else str(len(ids)))
    return np.array(X), np.array(y), np.array(ids)


# ---------------------------------------------------------------- augmentation
def thin_batch(imgs):
    """
    Zhang-Suen thinning, the same algorithm as thin() in train.py, but on a
    whole batch at once with numpy (the train.py loop is too slow for 7k images
    of 16x16). Gives the same result as thin() image by image.
    """
    im = np.pad(imgs.astype(np.int64), ((0, 0), (1, 1), (1, 1)))
    H, W = im.shape[1:]

    def nb(a, dr, dc):
        return a[:, 1 + dr:H - 1 + dr, 1 + dc:W - 1 + dc]

    while True:
        changed = False
        for step in (0, 1):
            c = im[:, 1:-1, 1:-1]
            # 8 neighbours, clockwise from the top (same order as thin())
            p = [nb(im, -1, 0), nb(im, -1, 1), nb(im, 0, 1), nb(im, 1, 1),
                 nb(im, 1, 0), nb(im, 1, -1), nb(im, 0, -1), nb(im, -1, -1)]
            B = sum(p)
            A = sum(((p[i] == 0) & (p[(i + 1) % 8] == 1)).astype(np.int64) for i in range(8))
            ok = (c == 1) & (B >= 2) & (B <= 6) & (A == 1)
            if step == 0:
                ok &= (p[0] * p[2] * p[4] == 0) & (p[2] * p[4] * p[6] == 0)
            else:
                ok &= (p[0] * p[2] * p[6] == 0) & (p[0] * p[4] * p[6] == 0)
            if ok.any():
                im[:, 1:-1, 1:-1] = np.where(ok, 0, c)
                changed = True
        if not changed:
            return im[:, 1:-1, 1:-1]


def random_shifts(imgs, rng, copies=N_SHIFTED_COPIES):
    """'copies' versions of each image moved by dy, dx in -2..2 (not both 0)."""
    moves = [(dy, dx) for dy in range(-2, 3) for dx in range(-2, 3) if (dy, dx) != (0, 0)]
    out = []
    for _ in range(copies):
        pick = rng.integers(len(moves), size=len(imgs))
        out.append(np.array([shift_image(im, *moves[k]) for im, k in zip(imgs, pick)]))
    return np.concatenate(out)


def small_versions(grey, rng):
    """
    Shrink each grey digit to 11-13 cells and paste it at a random place of the
    16x16 box, then binarize. USPS digits fill the whole box, people on the
    board draw smaller.
    """
    out = np.zeros(grey.shape, dtype=np.int64)
    for k, g in enumerate(grey):
        s = int(rng.choice(SMALL_SIZES))
        small = zoom((g + 1) / 2, s / N_SIDE, order=1)[:s, :s]        # 0..1, bilinear
        r0, c0 = rng.integers(0, N_SIDE - small.shape[0] + 1), rng.integers(0, N_SIDE - small.shape[1] + 1)
        out[k, r0:r0 + small.shape[0], c0:c0 + small.shape[1]] = small > 0.5
    return out


def augment(grey, X, y, rng):
    """Training set = originals + thin + shifted(originals and thin) + small + small thin."""
    X_thin = thin_batch(X)
    X_small = small_versions(grey, rng)
    X_small_thin = thin_batch(X_small)
    base = np.concatenate([X, X_thin])
    parts = [base, random_shifts(base, rng), X_small, X_small_thin]
    ys = [np.concatenate([y, y]), np.tile(y, 2 * N_SHIFTED_COPIES), y, y]
    return np.concatenate(parts), np.concatenate(ys)


# ---------------------------------------------------------------- printing
def show(img):
    return ["".join("#" if c else "." for c in row) for row in img]


def show_side_by_side(imgs, titles):
    rows = [show(im) for im in imgs]
    print("   ".join(f"{t:<16}" for t in titles))
    for r in range(N_SIDE):
        print("   ".join(rows[k][r] for k in range(len(imgs))))
    print()


def check_data():
    """Prompt 1: confirm the images are upright and the threshold leaves good strokes."""
    gtr, ytr, gte, yte = load_usps()
    Xtr = binarize(gtr)
    print(f"USPS train: {len(ytr)}   test: {len(yte)}   threshold: v > {THRESHOLD16}")
    print(f"Ink cells per image (train): mean {Xtr.sum((1, 2)).mean():.1f}, "
          f"min {Xtr.sum((1, 2)).min()}, max {Xtr.sum((1, 2)).max()}\n")
    print("digit   train   test")
    for d in range(10):
        print(f"  {d}     {np.sum(ytr == d):5d}   {np.sum(yte == d):4d}")
    print()
    for d in range(10):
        idx = np.flatnonzero(ytr == d)[:2]
        show_side_by_side([Xtr[i] for i in idx], [f"digit {d} (#{i})" for i in idx])


# ---------------------------------------------------------------- export
def write_hex(path, values, width):
    """Same values as the .mif, one hex word per line, for $readmemh in simulation."""
    mask = (1 << width) - 1
    with open(path, "w") as f:
        for v in values:
            f.write(f"{int(v) & mask:0{(width + 3) // 4}X}\n")


def bits(x):
    return "".join(str(int(b)) for b in x)


def export(q, X_test, y_test):
    os.makedirs(OUT, exist_ok=True)
    # Weight order: output neuron first, then input index -> addr = n*N_IN + i
    w1 = q["W1q"].T.flatten()            # 32*256 = 8192 words, addr = {n, i}
    w2 = q["W2q"].T.flatten()            # 10*32  = 320 words,  addr = d*32 + n
    assert len(w1) == HIDDEN * N_IN == 8192 and len(w2) == N_OUT * HIDDEN
    write_mif(os.path.join(OUT, "w1.mif"), w1, 8)
    write_mif(os.path.join(OUT, "w2.mif"), w2, 8)
    write_mif(os.path.join(OUT, "b1.mif"), q["b1q"], 32)
    write_mif(os.path.join(OUT, "b2.mif"), q["b2q"], 32)
    # same values, one hex word per line, for $readmemh in simulation
    write_hex(os.path.join(OUT, "w1.hex"), w1, 8)
    write_hex(os.path.join(OUT, "w2.hex"), w2, 8)          # also used by w2_learn_ram
    write_hex(os.path.join(OUT, "b1.hex"), q["b1q"], 32)
    write_hex(os.path.join(OUT, "b2.hex"), q["b2q"], 32)

    with open(os.path.join(OUT, "nn_params_pkg.sv"), "w") as f:
        f.write("// Generated by train16.py - do not edit by hand\n")
        f.write("package nn_params_pkg;\n")
        f.write(f"  localparam int N_IN     = {N_IN};\n")
        f.write(f"  localparam int N_SIDE   = {N_SIDE};\n")
        f.write(f"  localparam int N_HID    = {HIDDEN};\n")
        f.write(f"  localparam int N_OUT    = {N_OUT};\n")
        f.write(f"  localparam int M1       = {q['M1']};   // requant multiplier\n")
        f.write(f"  localparam int SHIFT    = {SHIFT};   // h_q = (relu(acc1) * M1) >>> SHIFT, clamp 0..127\n")
        f.write("endpackage\n")

    Xv, yv = X_test[:N_TEST_VECTORS], y_test[:N_TEST_VECTORS]
    acc1, h_q, acc2, pred = int_inference(Xv, q)
    with open(os.path.join(OUT, "test_vectors.txt"), "w") as f:
        f.write("# pixels(256 bits, row 0 first) label expected_digit logit0..logit9\n")
        for x, lab, p, lg in zip(Xv, yv, pred, acc2):
            f.write(f"{bits(x)} {lab} {p} " + " ".join(str(int(v)) for v in lg) + "\n")

    # Layer 1 reference for tb_neuron: every (image, neuron) pair -> 50 * 32 = 1600 lines
    with open(os.path.join(OUT, "neuron_vectors.txt"), "w") as f:
        f.write(f"# pixels(256 bits, row 0 first) image neuron acc1 h   -- layer 1 reference, "
                f"computed from w1.mif/b1.mif, M1={q['M1']}, SHIFT={SHIFT}\n")
        for k, x in enumerate(Xv):
            for n in range(HIDDEN):
                f.write(f"{bits(x)} {k} {n} {int(acc1[k, n])} {int(h_q[k, n])}\n")
    return pred


# ---------------------------------------------------------------- main
def split_own(own, rng):
    """1 of every 5 drawings of each digit goes to test, before any augmentation."""
    X, y, _ = own
    test = np.zeros(len(y), bool)
    for d in range(10):
        idx = rng.permutation(np.flatnonzero(y == d))
        test[idx[: (len(idx) + 4) // 5]] = True
    return X[~test], y[~test], X[test], y[test]


def build():
    rng = np.random.default_rng(SEED)
    gtr, ytr, gte, yte = load_usps()
    Xtr_img, Xte_img = binarize(gtr), binarize(gte)

    own = load_own()
    own_test = None
    if own is not None:
        oXtr, oytr, oXte, oyte = split_own(own, rng)
        own_test = (oXte, oyte)
        print(f"own16.txt: {len(own[1])} drawings -> {len(oytr)} train, {len(oyte)} test")
        # own drawings have no grey version: shrink them from their 0/1 image
        gtr = np.concatenate([gtr, oXtr * 2.0 - 1])
        Xtr_img, ytr = np.concatenate([Xtr_img, oXtr]), np.concatenate([ytr, oytr])

    Xaug, yaug = augment(gtr, Xtr_img, ytr, rng)
    print(f"Training images: {len(Xtr_img)} originals -> {len(Xaug)} after augmentation")

    Xtr = Xaug.reshape(len(Xaug), N_IN)
    Xte = Xte_img.reshape(len(Xte_img), N_IN)
    mlp = MLPClassifier(hidden_layer_sizes=(HIDDEN,), activation="relu", max_iter=200,
                        alpha=1e-3, early_stopping=True, n_iter_no_change=10,
                        random_state=SEED)
    t0 = time.time()
    mlp.fit(Xtr, yaug)
    print(f"Training took {time.time() - t0:.1f} s ({mlp.n_iter_} epochs)")
    q = quantize_model(mlp, Xtr.astype(float))
    return dict(mlp=mlp, q=q, Xtr=Xtr, Xte=Xte, yte=yte, Xte_img=Xte_img, own_test=own_test)


def main():
    if "--check" in sys.argv:
        check_data()
        return
    r = build()
    mlp, q, Xtr, Xte, yte = r["mlp"], r["q"], r["Xtr"], r["Xte"], r["yte"]

    Xte_thin = thin_batch(r["Xte_img"]).reshape(-1, N_IN)
    Xte_small = small_versions(load_usps()[2], np.random.default_rng(SEED + 1)).reshape(-1, N_IN)
    pred_int = int_inference(Xte, q)[3]
    max_acc1, max_acc2, worst = check_ranges(np.concatenate([Xtr, Xte]), q)

    print(f"\nFloat model, USPS test:         {mlp.score(Xte, yte):.3f}")
    print(f"Integer model, USPS test:       {(pred_int == yte).mean():.3f}")
    print(f"Integer, thin-stroke test:      {(int_inference(Xte_thin, q)[3] == yte).mean():.3f}"
          "   (test digits thinned to 1 cell)")
    print(f"Integer, small-digit test:      {(int_inference(Xte_small, q)[3] == yte).mean():.3f}"
          "   (test digits shrunk to 11-13 cells)")
    print(f"Integer vs float agreement:     {(pred_int == mlp.predict(Xte)).mean():.3f}")
    if r["own_test"] is not None:
        oX, oy = r["own_test"]
        print(f"Integer, own drawings (test):   {(int_inference(oX.reshape(-1, N_IN), q)[3] == oy).mean():.3f}"
              f"   ({len(oy)} drawings)")
    print(f"M1 = {q['M1']}, SHIFT = {SHIFT}")
    print(f"Largest |acc1| = {max_acc1}, |acc2| = {max_acc2}, largest acc1*M1 = {worst} (< 2^31 OK)")

    pred_vec = export(q, Xte, yte)
    print(f"\nWrote w1/w2/b1/b2 (.mif and .hex; w1 = 8192 words), nn_params_pkg.sv,")
    print(f"test_vectors.txt ({N_TEST_VECTORS}), neuron_vectors.txt ({N_TEST_VECTORS * HIDDEN}) to {OUT}")
    print(f"Test vectors: {(pred_vec == yte[:N_TEST_VECTORS]).sum()}/{N_TEST_VECTORS} match their label\n")
    for k in range(3):
        print(f"test vector {k}: label {yte[k]}, expected_digit {pred_vec[k]}")
        print("\n".join(show(r["Xte_img"][k])) + "\n")


if __name__ == "__main__":
    main()
