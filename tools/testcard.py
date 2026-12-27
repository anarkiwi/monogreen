#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Write a 1920x1080 RGB565 chroma test card to stdout, for the playout Pi's /dev/fb0.

testcard.py [ribbon]   With "ribbon": a soft white ribbon on black, for the parts that follow input luma. Otherwise:

Top half: eight solid patches, PATCHES left to right. Bottom half: mid luma, Cb rising along x and
Cr rising along y.
"""

import sys

import numpy as np

PATCHES = [
    (255, 0, 0),
    (0, 255, 0),
    (0, 0, 255),
    (0, 255, 255),
    (255, 0, 255),
    (255, 255, 0),
    (48, 250, 100),
    (128, 128, 128),
]
W, H = 1920, 1080


def card():
    """The test card as (H, W, 3) uint8 RGB."""
    img = np.repeat(
        np.repeat(np.array(PATCHES, np.float64)[None], W // len(PATCHES), 1), H // 2, 0
    )
    cb, cr = np.meshgrid(np.linspace(-70, 70, W), np.linspace(-70, 70, H - H // 2))
    field = 128 + np.stack([1.5748 * cr, -0.1873 * cb - 0.4681 * cr, 1.8556 * cb], -1)
    return np.rint(np.concatenate([img, field])).clip(0, 255).astype(np.uint8)


def ribbon():
    """A soft white ribbon, one wave across the picture, as (H, W, 3) uint8 RGB."""
    y, x = np.ogrid[:H, :W]
    middle = H / 2 + H / 5 * np.sin(2 * np.pi * x / W)
    luma = 255 * (1.15 - np.abs(y - middle) / 330)
    return np.repeat(luma.clip(0, 255).astype(np.uint8)[..., None], 3, -1)


if __name__ == "__main__":
    r, g, b = np.moveaxis(
        (ribbon() if sys.argv[1:] == ["ribbon"] else card()).astype(np.uint16), -1, 0
    )
    sys.stdout.buffer.write(
        ((r >> 3) << 11 | (g >> 2) << 5 | b >> 3).astype("<u2").tobytes()
    )
