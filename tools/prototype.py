#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Try a cell rule before writing it in VHDL.

prototype.py OUTDIR [STEPS] [SEED]

Each rule updates an 80x25 array of 4-bit states once per step, from what the engine can read in one pass.
Two runs share every random draw and differ by one strike. The report gives the share of cells changing per
step, the share that differs between the runs after the strike, and the zlib size of the picture over its
size.
"""

# pylint: disable=unused-argument

import sys
import zlib
from pathlib import Path

import numpy as np
from numba import njit
from PIL import Image

W, H = 80, 25
STRIKE_AT = 200
PICKED = 57344
TONES = [0, 16, 19, 32, 33, 34, 38, 35, 64, 66, 67, 71, 65, 8, 8, 8]
CYCLE = [0, 16, 32, 34, 64, 67, 65, 8, 65, 67, 64, 34, 33, 16, 0, 0]
GRAINS = [0, 0, 20, 19] + [66] * 4 + [8] * 8
LATTICE = 622
CROWD = [66, 34, 38, 64, 8]
TREES = [0, 16, 19, 34, 38, 64, 66, 8]
MAZE = [32, 33, 32 + 128, 33 + 128] * 4


@njit
def spirals(a, r, t):
    """Cyclic automaton: a cell that is picked steps on when a neighbour is already one step ahead."""
    b = a.copy()
    for y in range(H):
        for x in range(W):
            if r[y, x] >= PICKED:
                continue
            ahead = (a[y, x] + 1) % 8
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                if a[(y + dy) % H, (x + dx) % W] == ahead:
                    b[y, x] = ahead
    return b


@njit
def topple(a, r, t):
    """Sandpile in one in-place pass: bit 3 says the cell toppled, and each neighbour reads it once."""
    for y in range(H):
        for x in range(W):
            n = a[y, x] & 7
            n += (x > 0 and a[y, x - 1] > 7) + (y > 0 and a[y - 1, x] > 7)
            n += (x < W - 1 and a[y, x + 1] > 7) + (y < H - 1 and a[y + 1, x] > 7)
            n += r[y, x] < 256
            a[y, x] = n - 4 + 8 if n >= 4 else n
    return a


@njit
def ember(a, r, t):
    """Fire: heat comes from the row below, one column either way, and cools at random."""
    for y in range(H - 1):
        for x in range(W):
            bits = r[y, x]
            heat = a[y + 1, (x + (bits & 3) % 3 - 1) % W]
            a[y, x] = max(heat - (bits >> 2 & 1), 0)
    for x in range(W):
        if r[H - 1, x] < 8192:
            a[H - 1, x] = 15 if r[H - 1, x] & 3 else 4
    return a


@njit
def mirrors(a, r, t, walkers):
    """A maze of diagonals: each walker turns at the diagonal it meets, and flips it."""
    for y in range(H):
        for x in range(W):
            a[y, x] &= 1
    for w in range(walkers.shape[0]):
        for _ in range(4):
            x, y, dx, dy = walkers[w]
            back = a[y, x] & 1
            dx, dy = (dy, dx) if back else (-dy, -dx)
            a[y, x] = (a[y, x] & 1) ^ 1 | 2
            walkers[w] = ((x + dx) % W, (y + dy) % H, dx, dy)
    return a


@njit
def loom(a, r, t):
    """Each cell halves the sum of two cells above it, so carries weave down the screen."""
    for y in range(H - 1, 0, -1):
        for x in range(W):
            s = a[y - 1, x] + a[y - 1, (x + 1) % W] + (t >> 4 & 1)
            a[y, x] = (s >> 1 | (s & 1) << 3) & 15
    for x in range(W):
        s = a[H - 1, x] + a[H - 1, (x + 1) % W]
        a[0, x] = (s >> 1 | (s & 1) << 3) & 15
    return a


@njit
def lattice(a, r, t):
    """Five-neighbour outer totalistic automaton, numbered as in A New Kind of Science, page 173."""
    b = a.copy()
    for y in range(H):
        for x in range(W):
            n = (x > 0 and a[y, x - 1]) + (x < W - 1 and a[y, x + 1])
            n += (y > 0 and a[y - 1, x]) + (y < H - 1 and a[y + 1, x])
            b[y, x] = LATTICE >> (2 * n + a[y, x]) & 1
    return b


def crowded(a):
    """Lattice cells shaded by how many of their four neighbours are live."""
    p = np.pad(a, 1)
    near = p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, 2:] + p[1:-1, :-2]
    return np.where(a == 1, np.array(CROWD)[near], 0)


@njit
def forest(a, r, t):
    """Forest fire: 0 is bare, 1 to 6 a tree by age, 7 burning. Fire spreads to trees beside it."""
    b = a.copy()
    for y in range(H):
        for x in range(W):
            if a[y, x] == 7:
                b[y, x] = 0
            elif a[y, x] == 0:
                b[y, x] = r[y, x] < 1024
            else:
                fire = (x > 0 and a[y, x - 1] == 7) or (x < W - 1 and a[y, x + 1] == 7)
                fire |= (y > 0 and a[y - 1, x] == 7) or (y < H - 1 and a[y + 1, x] == 7)
                if fire or r[y, x] < 4:
                    b[y, x] = 7
                elif a[y, x] < 6 and r[y, x] >= 61440:
                    b[y, x] = a[y, x] + 1
    return b


RULES = {
    "spirals": (spirals, CYCLE[:8] * 2, 8, 4),
    "topple": (topple, GRAINS, 4, 3),
    "ember": (ember, TONES, 1, 15),
    "mirrors": (mirrors, MAZE, 2, 1),
    "loom": (loom, TONES, 16, 8),
    "forest": (forest, TREES, 7, 7),
    "lattice": (lattice, None, 2, 1),
}


def strike(name, a):
    """Edit every fourth 8x8 block, in the way that suits the rule."""
    y, x = np.mgrid[:H, :W]
    where = ((x >> 3) + (y >> 3)) % 4 == 0
    if name in ("topple", "ember", "forest"):
        a[where] = RULES[name][3]
    elif name == "spirals":
        a[where] = (a[where] + 4) % 8
    else:
        a[where] ^= RULES[name][3]


def run(name, steps, seed, struck):
    """All states of one run, as (steps, H, W)."""
    rule, _, states, _ = RULES[name]
    rng = np.random.default_rng(seed)
    a = rng.integers(0, states, (H, W)).astype(np.int64)
    extra = ()
    if name == "mirrors":
        go = np.array([[1, 0], [0, 1], [-1, 0], [0, -1]])[np.arange(8) % 4]
        extra = (np.c_[rng.integers(0, W, 8), rng.integers(0, H, 8), go],)
    out = []
    for t in range(steps):
        if struck and t == STRIKE_AT:
            strike(name, a)
        a = rule(a, rng.integers(0, 65536, (H, W)), t, *extra)
        out.append(a.copy())
    return np.stack(out)


def picture(name, a):
    """States drawn with the program's glyphs, two lines per dot."""
    sys.path.insert(
        0, str(Path(__file__).parent.parent / "programs/anarkiwi/monogreen")
    )
    from monogreen import G  # pylint: disable=import-outside-toplevel

    code = crowded(a) if name == "lattice" else np.array(RULES[name][1])[a]
    dots = np.unpackbits(np.array(G, np.uint8)[code & 127, :, None], axis=-1)
    dots ^= (code >> 7).astype(np.uint8)[..., None, None]
    return dots.transpose(0, 2, 1, 3).reshape(H * 8, W * 8).repeat(2, 0) * 255


def main(out, steps=1200, seed=1):
    """Report on every rule and save stills through the strike."""
    steps, out = int(steps), Path(out)
    out.mkdir(parents=True, exist_ok=True)
    after = [STRIKE_AT + d for d in (0, 10, 50, 200, 900) if STRIKE_AT + d < steps]
    for name in RULES:
        plain, hit = (run(name, steps, int(seed), s) for s in (False, True))
        change = [(plain[t] != plain[t - 1]).mean() for t in (10, 100, 300, steps - 1)]
        spread = [(plain[t] != hit[t]).mean() for t in after]
        size = [
            len(zlib.compress(plain[t].astype(np.uint8).tobytes(), 9)) / (W * H)
            for t in (0, 100, steps - 1)
        ]
        period = [p for p in range(1, 257) if (plain[-1] == plain[-1 - p]).all()][:1]
        print(
            f"{name:8} change {np.round(change, 3)} strike {np.round(spread, 3)} "
            f"zlib {np.round(size, 2)} repeats after {period or 'none to 256'}"
        )
        for i, t in enumerate(
            (100, STRIKE_AT, STRIKE_AT + 10, STRIKE_AT + 50, steps - 1)
        ):
            Image.fromarray(picture(name, hit[t])).save(out / f"{name}-{i}.png")


if __name__ == "__main__":
    main(*sys.argv[1:])
