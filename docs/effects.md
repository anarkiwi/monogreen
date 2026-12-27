# Evolving pieces: designs and credits

Spirals, Forest, Maze, Lattice and Plasma are in the program. The others were prototyped with `tools/prototype.py`.
Each automaton makes one pass per step and reads four neighbours per cell. Everything is drawn with this project's
PETSCII-style characters. Code, tables and glyph orders are our own.

The pieces should not look like CBM 8032 AV, which inspired the program. Its
[published stills](https://roberthenke.com/concerts/cbm8032av.html) include concentric rings, right-angled line
mazes, vertical bars, solid blocks and screens of digits, so those are avoided here.

```sh
python3 tools/prototype.py captures/proto [STEPS] [SEED]   # needs numpy, numba and Pillow
```

## Results

Two runs share every random draw and differ by one strike at step 200. "Differs" is the share of cells that
differ after it; "by chance" is what two unrelated runs of the piece would give. Seeds 1 to 4 agree.

| Rule | Cells changing per step | Differs after 10, 200, 900 steps | By chance | Verdict |
| --- | --- | --- | --- | --- |
| Spirals | 40% | 46%, 84%, 88% | 85% | Built |
| Maze | 3% | 26%, 52%, 53% | 50% | Built, as a lattice gas |
| Forest | 4 to 5% | 18 to 61%, 22 to 37%, 0 to 32% | | Built |
| Lattice | 11 to 24% | 37 to 41%, 44 to 50%, 38 to 51% | 49% | Built, with renewal |
| Topple | 50% | 54%, 74%, 72% | 74% | Not built: solid blocks and thin lines, see above |
| Ember | 80% | 9%, 0%, 0% | | Drop: forgets strikes, looks like Plume |
| Loom | 48% | 40%, 27%, 16% | | Drop: settles to a flat texture |

These are cell-level prototypes without phosphor, scanlines or capture. They show whether a rule keeps evolving
and whether strikes matter, not whether people will find it interesting.

## Spirals

Each cell holds a phase from 0 to 7 and moves to the next when a neighbour is already there. Waves form, and
curl into spirals around defects. Left alone, two things go wrong, and each has a remedy in the program:

- At low Density the picture can freeze. A cell also steps on by itself, with a chance of 1 in 2048.
- Spirals wear out into plain waves. Every 128 steps one 16x8 patch starts again from random phases.

- Strike: moves blocks half a cycle on, which tears the waves and makes new defects.
- Shape: glyph order around the cycle. Input gate: waves run only where the picture is bright.
- Hardware: the phase is the low three bits of the glyph code, in a bank of 32 repeated glyphs. The row above is
  kept as it was before the pass, or waves would cross the screen in one step.
- After: J. M. Greenberg and S. P. Hastings, "Spatial Patterns for Discrete Models of Diffusion in Excitable
  Media", SIAM J. Appl. Math. 34 (1978); D. Griffeath's cyclic cellular automaton, studied in R. Fisch,
  J. Gravner and D. Griffeath, Statistics and Computing 1 (1991).

## Forest

Bare ground grows trees, which thicken through six ages. Now and then lightning sets one alight; a burning tree takes
the trees beside it and leaves bare ground.

- Strike: sets blocks alight. A large fire can sweep away the effect of an earlier strike.
- Shape: A and B are sparse, C and D dense; B and D use bars. Density: how fast trees grow. Input gate: the forest grows
  and burns only where the picture is bright.
- Hardware: the reads and the glyph bank of Spirals, so a fire can start from a Spirals picture. Ages are our addition.
- Over 20,000 steps the forest stays about half full, with at most 7% of cells burning at once.
- After: B. Drossel and F. Schwabl, "Self-organized critical forest-fire model", Phys. Rev. Lett. 69, 1629 (1992).

## Maze

A field of diagonals crossed by walkers. A walker turns at the diagonal it meets and flips it, so every path rewrites
the maze for the next. The characters fill in on the side a walker leaves from.

- Strike: flips the diagonals in its blocks, which sends later walkers another way.
- Shape: A mirrors that flip; B rotators that flip, which turn walkers left or right as Langton's ant does; C and D the
  same two without flipping, where walkers circle in closed loops. Density: number of walkers.
- Hardware: a lattice gas. Five bits in the glyph code hold the mirror and a walker leaving on each side, and each cell
  collects the walkers leaving its neighbours. The edges reflect. Cells are rarely refilled, which holds the
  number of walkers to Density.
- After: Th. W. Ruijgrok and E. G. D. Cohen, "Deterministic lattice gas models", Phys. Lett. A 133, 415 (1988);
  C. G. Langton, "Studying artificial life with cellular automata", Physica D 22, 120 (1986); and the maze of
  `10 PRINT CHR$(205.5+RND(1)); : GOTO 10`, discussed in N. Montfort and others, *10 PRINT* (MIT Press, 2012).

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

## Lattice

A cell is live or empty, and its next state depends on itself and on how many of its four neighbours are live.
Live cells are shaded by that number, so clusters show brighter inside than at their edges.

- Strike: swaps live and empty cells in its blocks. Density: share of cells updated; at 100% the rule is exact.
- Shape: Wolfram's codes 622, 314, 665 and 899.
- After: the two-dimensional cellular automata in Stephen Wolfram, *A New Kind of Science* (Wolfram Media, 2002),
  [pages 170](https://www.wolframscience.com/nks/p170/) to [173](https://www.wolframscience.com/nks/p173/), whose
  code numbers are used here.
- All 1024 rules of this kind were screened from random starts, for lasting change without a loop, few cells
  changing at once, and strikes that spread. Code 942, the book's example of intricate growth, fills in and stops.
- Left alone, most codes fall into loops within a few thousand steps. As in Spirals, a patch starts again from random
  cells every 128 steps, which kept all four codes changing for 20,000 steps.
- Also considered from the book: [rough-edged growth](https://www.wolframscience.com/nks/p177/) from eight neighbours,
  which only fills in; [two-dimensional Turing machines](https://www.wolframscience.com/nks/p184/), whose moving heads
  are close to Maze; and [block automata](https://www.wolframscience.com/nks/p459/) that conserve their cells, as
  Topple does its grains.

## Plasma

Two buffers, one value per column and one per row, are added in each cell and looked up in a ramp of characters.
Every step each buffer moves along by one and adds a pair of triangle waves, so the picture folds over its own past.
Every 128 steps the waves may change to another of four sets.

- Strike: adds a quarter turn to alternate groups of 16 columns. Shape: the characters, and which set of waves.
- After: the plasma and weave demos for the Commodore PET and C64 by Matt "4mat" Simmonds, who
  [publishes their sources](https://4mat.itch.io/music-drivers). The two buffers, feeding a buffer from its own
  neighbour, and changing presets are ideas from there; no code or data is. Also Plascii Petsma by Cruzer/Camelot,
  explained in a
  [TMS9918 port](https://hackaday.io/project/159057-game-boards-for-rc2014/log/183324-plasma-effect-for-tms9918).

## Strikes

Robert Henke [describes](https://roberthenke.com/technology/inside8032av.html) video routines in CBM 8032 AV where
"often notes are not replacing an image but modifying what is already there". Monogreen's strikes follow that
idea, piece by piece as listed in [design.md](design.md#strikes). He is not involved in this project.
