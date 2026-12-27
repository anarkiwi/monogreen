# SPDX-License-Identifier: GPL-3.0-only
"""Simulated pictures: every format shows the same 640x200 dots, at either vsync polarity."""

import functools

import numpy as np
import pytest

from still import PIECES, SIZES, simulate

# format: pixels per dot, frame lines per dot, left border, top border
DOTS = {
    "1080p": (3, 5, 0, 40),
    "1080i": (3, 5, 0, 40),
    "720p": (2, 3, 0, 60),
    "576p": (1, 2, 40, 88),
    "480p": (1, 2, 40, 40),
    "576i": (1, 2, 40, 88),
    "480i": (1, 2, 40, 40),
}
STRIKE, HOLD, GATE, CLEAR = 1, 4, 8, 16
SPIRALS, FOREST, PLASMA, MAZE, SWELL, PLUME, LATTICE, MIRROR = range(8)
REFERENCE = "480p"
# periods each piece runs: Spirals form, and Plasma and Plume enter from an edge
RUN = (30, 30, 30, 6, 6, 30, 6, 6)


def running(piece):
    """A piece's registers at the fastest step rate, struck."""
    regs = PIECES[piece]
    return (regs[0], 1023, *regs[2:6], regs[6] | STRIKE, regs[7])


def held(regs):
    """The same registers with the picture held."""
    return (*regs[:6], regs[6] | HOLD, regs[7])


@functools.cache
def picture(piece, fmt, *flags, tail=()):
    """A piece stepping every period with one strike, two held periods to fill both fields, then ``tail``."""
    regs = running(piece)
    unstruck = (*regs[:6], regs[6] ^ STRIKE, regs[7])
    raw = simulate(
        [unstruck] * 2 + [regs] * RUN[piece] + [held(regs)] * 2 + list(tail),
        fmt,
        *flags
    )
    width, height = SIZES[fmt]
    return np.frombuffer(raw, np.uint8).reshape(height, width, 3)


def lit(img):
    """Mask of full-brightness green."""
    return img[..., 1] > 240


def dots(img, fmt):
    """The 640x200 lit mask, from the top left pixel of every dot."""
    across, down, left, top = DOTS[fmt]
    return lit(img)[top : top + 200 * down : down, left : left + 640 * across : across]


@pytest.mark.parametrize("piece", range(len(PIECES)))
@pytest.mark.parametrize("fmt", [f for f in DOTS if f != REFERENCE])
def test_every_format_shows_the_same_dots(piece, fmt):
    reference = dots(picture(piece, REFERENCE), REFERENCE)
    assert 0.02 < reference.mean() < 0.98
    np.testing.assert_array_equal(dots(picture(piece, fmt), fmt), reference)


@pytest.mark.parametrize("fmt", DOTS)
def test_dots_are_solid_and_borders_black(fmt):
    img = picture(0, fmt)
    across, down, left, top = DOTS[fmt]
    window = img[top : top + 200 * down, left : left + 640 * across]
    assert np.count_nonzero(img) == np.count_nonzero(window)
    np.testing.assert_array_equal(window, np.repeat(window[:, ::across], across, 1))


@pytest.mark.parametrize("fmt", DOTS)
def test_vsync_polarity_does_not_matter(fmt):
    np.testing.assert_array_equal(picture(0, fmt), picture(0, fmt, "vsync-high"))


@pytest.mark.parametrize("fmt", ["480p", "1080i"])
def test_clear_and_level_reach_black(fmt):
    regs = held(running(0))
    cleared = (*regs[:6], regs[6] | CLEAR, regs[7])
    dark = (*regs[:7], 0)
    assert not lit(picture(0, fmt, tail=(cleared,) * 3)).any()
    assert not picture(0, fmt, tail=(dark,) * 3).any()


def test_strike_inverts_whole_cells_under_hold():
    regs = held(running(SWELL))
    struck = (*regs[:6], regs[6] ^ STRIKE, regs[7])
    before = dots(picture(SWELL, "480p"), "480p")
    after = dots(picture(SWELL, "480p", tail=(struck,) * 2), "480p")
    changed = (before != after).reshape(25, 8, 80, 8).mean((1, 3))
    assert set(np.unique(changed)) == {0.0, 1.0}


@pytest.mark.parametrize("piece", [SPIRALS, SWELL])
def test_strikes_fall_in_irregular_patches(piece):
    regs = held(running(piece))
    struck = (*regs[:6], regs[6] ^ STRIKE, regs[7])
    before, after = (
        dots(picture(piece, "480p", tail=tail), "480p") for tail in ((), (struck,) * 2)
    )
    hit = (before != after).reshape(25, 8, 80, 8).any((1, 3))
    assert 0.1 < hit.mean() < 0.35
    assert len(np.unique(hit[hit.any(1)], axis=0)) > 10
    assert len(np.unique(hit[:, hit.any(0)], axis=1).T) > 10


def unstruck(piece, periods, fmt="480p", toggles=0, shape=0):
    """The dots of a piece run without strikes, then held."""
    regs = (PIECES[piece][0], 1023, shape, 1023, 0, 600, toggles, 1023)
    raw = simulate([regs] * periods + [held(regs)] * 2, fmt)
    return dots(np.frombuffer(raw, np.uint8).reshape(*SIZES[fmt][::-1], 3), fmt)


def cells(mask):
    """The 8x8 dots of each cell, as (25, 80, 8, 8)."""
    return mask.reshape(25, 8, 80, 8).transpose(0, 2, 1, 3)


def beside(mask):
    """How many of each cell's four neighbours are set; there are none beyond the edges."""
    p = np.pad(mask.astype(int), 1)
    return p[:-2, 1:-1] + p[2:, 1:-1] + p[1:-1, :-2] + p[1:-1, 2:]


@pytest.mark.parametrize("shape, code", enumerate((622, 314, 665, 899)))
def test_lattice_follows_wolframs_rule(shape, code):
    now, after = (
        cells(unstruck(LATTICE, n, shape=shape * 256)).any((2, 3)) for n in (20, 21)
    )
    assert (now != after).any()
    np.testing.assert_array_equal(after, code >> (2 * beside(now) + now) & 1)


def test_forest_fire_spreads_to_trees_and_burns_out():
    regs = (PIECES[FOREST][0], 1023, 256, 1023, 0, 600, 0, 1023)
    burnt = (*regs[:6], STRIKE, regs[7])
    now, after = (
        cells(
            dots(
                np.frombuffer(
                    simulate([regs] * 20 + [burnt] * n + [held(burnt)] * 2, "480p"),
                    np.uint8,
                ).reshape(480, 720, 3),
                "480p",
            )
        )[..., 0].sum(2)
        for n in (4, 5)
    )
    fire, tree = now == 8, (now > 0) & (now < 8)
    caught = tree & (beside(fire) > 0)
    assert fire.any() and caught.any()
    assert (after[fire] == 0).all()
    assert (after[caught] == 8).all()
    spared = tree & ~caught & (after != 8)
    assert set(np.unique(after[spared] - now[spared])) == {0, 1}
    assert (tree & ~caught & (after == 8)).sum() <= 2
    assert after[now == 0].max() == 1


def leaning(mask):
    """Which way each Maze cell leans (+1, -1, or 0 if it is solid), and whether a walker is in it."""
    c = cells(mask)
    rising, falling = (
        c[..., np.arange(8), d].all(-1) for d in (np.arange(8)[::-1], np.arange(8))
    )
    return rising.astype(int) - falling, c.sum((2, 3)) > 16


@pytest.mark.parametrize("shape, flips", [(0, True), (256, True), (512, False)])
def test_maze_mirrors_flip_only_where_walkers_pass(shape, flips):
    (now, _), (after, walker) = (
        leaning(unstruck(MAZE, n, shape=shape)) for n in (20, 21)
    )
    turned = now * after == -1
    assert walker.any() and not walker.all()
    assert turned.any() == flips
    assert not turned[~walker].any()


@pytest.mark.parametrize("fmt", ["1080p", "1080i", "720p", "576p", "480i"])
def test_mirror_follows_input_luma(fmt):
    columns = unstruck(MIRROR, 6, fmt, shape=256).reshape(25, 8, 80, 8).mean((0, 1, 3))
    assert columns[0] == 0 and columns[-1] == 1
    assert (np.diff(columns) >= 0).all()


@pytest.mark.parametrize("piece", range(len(PIECES)))
def test_input_gate_keeps_dark_input_unchanged(piece):
    gated = unstruck(piece, 30, toggles=GATE)
    assert not gated[:, :320].any()
    assert gated[:, 320:].any()


def after_strike(piece, toggles, periods=36):
    """The dots some periods after S7 is set to ``toggles``."""
    regs = (PIECES[piece][0], 1023, 512, 1023, 0, 600, 0, 1023)
    raw = simulate([regs] * 30 + [(*regs[:6], toggles, regs[7])] * periods, "480p")
    return dots(np.frombuffer(raw, np.uint8).reshape(480, 720, 3), "480p")


@pytest.mark.parametrize("piece", [SPIRALS, FOREST, PLASMA, MAZE, SWELL, LATTICE])
def test_a_strike_changes_what_follows(piece):
    assert (after_strike(piece, 0) != after_strike(piece, STRIKE)).mean() > 0.02


@pytest.mark.parametrize("piece", [SPIRALS, FOREST, PLASMA, MAZE, LATTICE])
def test_evolving_pieces_keep_changing_and_fill_the_range(piece):
    early, late, later = (unstruck(piece, n) for n in (200, 456, 712))
    for a, b in ((early, late), (late, later), (early, later)):
        assert (a != b).mean() > 0.1
    assert 0.1 < later.mean() < 0.9
