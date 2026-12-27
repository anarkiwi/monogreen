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
RINGS, SPIRALS, PLASMA, CIRCUIT, SWELL, MIRROR = 0, 1, 2, 3, 4, 7
REFERENCE = "480p"
# periods each piece runs: Spirals form, and Plasma, Plume and Listing enter from an edge
RUN = (6, 30, 30, 6, 6, 30, 30, 6)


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
    regs = held(running(0))
    struck = (*regs[:6], regs[6] ^ STRIKE, regs[7])
    before = dots(picture(0, "480p"), "480p")
    after = dots(picture(0, "480p", tail=(struck,) * 2), "480p")
    changed = (before != after).reshape(25, 8, 80, 8).mean((1, 3))
    assert set(np.unique(changed)) == {0.0, 1.0}


def unstruck(piece, periods, fmt="480p", toggles=0, shape=0):
    """The dots of a piece run without strikes, then held."""
    regs = (PIECES[piece][0], 1023, shape, 1023, 0, 600, toggles, 1023)
    raw = simulate([regs] * periods + [held(regs)] * 2, fmt)
    return dots(np.frombuffer(raw, np.uint8).reshape(*SIZES[fmt][::-1], 3), fmt)


@pytest.mark.parametrize("shape", [0, 256, 512, 768])
def test_circuit_lines_join_across_cells(shape):
    cells = unstruck(CIRCUIT, 12, shape=shape)
    assert 0.02 < cells.mean() < 0.98
    np.testing.assert_array_equal(cells[:, 7:-1:8], cells[:, 8::8])
    np.testing.assert_array_equal(cells[7:-1:8], cells[8::8])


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
    """The dots some periods after S7 is set to ``toggles``.

    The default leaves a struck block of Rings half a pattern out of step; a whole pattern would hide it.
    """
    regs = (PIECES[piece][0], 1023, 512, 1023, 0, 600, 0, 1023)
    raw = simulate([regs] * 30 + [(*regs[:6], toggles, regs[7])] * periods, "480p")
    return dots(np.frombuffer(raw, np.uint8).reshape(480, 720, 3), "480p")


@pytest.mark.parametrize("piece", [RINGS, SPIRALS, PLASMA, CIRCUIT, SWELL])
def test_a_strike_changes_what_follows(piece):
    assert (after_strike(piece, 0) != after_strike(piece, STRIKE)).mean() > 0.02


@pytest.mark.parametrize("piece", [SPIRALS, PLASMA])
def test_new_pieces_keep_changing_and_fill_the_range(piece):
    early, late, later = (unstruck(piece, n) for n in (200, 456, 712))
    for a, b in ((early, late), (late, later), (early, later)):
        assert (a != b).mean() > 0.1
    assert 0.1 < later.mean() < 0.9
