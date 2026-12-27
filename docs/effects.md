# Candidate pieces

Designs for evolving effects, prototyped with `tools/prototype.py` and not yet in the program. Each fits the
engine: one pass per step, a few neighbours read per cell, and the glyph code itself as the state, so a strike
edits the system and not only its picture. Code, tables and glyph orders are our own.

```sh
python3 tools/prototype.py captures/proto [STEPS] [SEED]   # needs numpy, numba and Pillow
```

## Results

Two runs share every random draw and differ by one strike at step 200. "Differs" is the share of cells that
differ after it; "by chance" is what two unrelated runs of the piece would give. Seeds 1 to 4 agree.

| Rule | Cells changing per step | Differs after 10, 200, 900 steps | By chance | Verdict |
| --- | --- | --- | --- | --- |
| Spirals | 40% | 46%, 84%, 88% | 85% | Build |
| Mirrors | 3% | 26%, 52%, 53% | 50% | Build |
| Topple | 50% | 54%, 74%, 72% | 74% | Build, after flash screening |
| Ember | 80% | 9%, 0%, 0% | | Drop: forgets strikes, looks like Plume |
| Loom | 48% | 40%, 27%, 16% | | Drop: settles to a flat texture |

These are cell-level prototypes without phosphor, scanlines or capture. They show whether a rule keeps evolving
and whether strikes matter, not whether people will find it interesting.

## Spirals

Each cell holds a phase from 0 to 7 and moves to the next when a neighbour is already there. Waves form, and
curl into spirals around defects. When every cell updates every step it falls into an exact 8-step loop, so
only the share of cells chosen by Density updates.

- Strike: moves blocks half a cycle on, which tears the waves and makes new defects.
- Shape: glyph order around the cycle. Input gate: waves run only where the picture is bright.
- Hardware: four neighbour reads. Cells above and left have already been updated in the same pass; their old
  value is the previous glyph when their age is zero, so no extra memory is needed.
- After: J. M. Greenberg and S. P. Hastings, "Spatial Patterns for Discrete Models of Diffusion in Excitable
  Media", SIAM J. Appl. Math. 34 (1978); D. Griffeath's cyclic cellular automaton, studied in R. Fisch,
  J. Gravner and D. Griffeath, Statistics and Computing 1 (1991).

## Mirrors

A maze of diagonal lines. Eight walkers cross it; each turns at the diagonal it meets and flips it, so every
path rewrites the maze for the next.

- Strike: flips the diagonals in its blocks, which sends every later path another way.
- Shape: diagonals, arcs, or mixed. Density: number of walkers. Rate: cells walked per step.
- Hardware: a position and direction per walker, about 14 bits each, moved between passes.
- After: the maze of `10 PRINT CHR$(205.5+RND(1)); : GOTO 10`, discussed in N. Montfort and others, *10 PRINT*
  (MIT Press, 2012); Th. W. Ruijgrok and E. G. D. Cohen's mirror model, Phys. Lett. A 133, 415 (1988), and
  later work on mirrors that flip.

## Topple

Grains fall at random. A cell with four or more topples, passing one to each neighbour, so quiet spells end in
avalanches of any size.

- Strike: loads its blocks with grains, which sets off avalanches.
- Density: how often grains fall. Input gate: grains fall only on bright areas.
- Hardware: three bits of grains and one saying "toppled". Each neighbour reads that bit exactly once, above and
  left in the next pass, below and right in this one, so one pass in place loses no grains.
- Large blocks turn on and off quickly. Run it slowly and screen it for flashing before use.
- After: P. Bak, C. Tang and K. Wiesenfeld, Phys. Rev. Lett. 59, 381 (1987).

## Tried and dropped

- **Ember**: heat rises from the row below, drifts and cools. After the PlayStation DOOM fire, reverse engineered
  by Samuel Villarreal and explained by [Fabien Sanglard](https://fabiensanglard.net/doom_fire_psx/).
  See also a [C64 character-mode fire](https://c0de517e.com/026_c64fire.htm).
- **Loom**: each cell combines two neighbours and writes the result a row down. After the visuals of
  [A Mind Is Born](https://linusakesson.net/scene/a-mind-is-born/) by Linus Åkesson, who calls it a "poor man's
  cellular automaton".

## Plasma

Under separate review. References: [4mat's sources](https://4mat.itch.io/music-drivers) for the Commodore PET
and C64, and Plascii Petsma by Cruzer/Camelot, explained in a
[TMS9918 port](https://hackaday.io/project/159057-game-boards-for-rc2014/log/183324-plasma-effect-for-tms9918).

## Strikes

Robert Henke [describes](https://roberthenke.com/technology/inside8032av.html) video routines in CBM 8032 AV where
"often notes are not replacing an image but modifying what is already there". Monogreen's strikes follow that
idea. He is not involved in this project.
