// SPDX-License-Identifier: GPL-3.0-only
// Raster driver: Vsimtop FORMAT [vsync-high]
// stdin: one line per vertical period (frame, or field when interlaced), "save
// r0..r7"; stdout: the rgb24 picture after each saved one. Interlaced fields
// are woven. The input is a luma ramp across the character screen, black at the
// left.
#include "Vsimtop.h"
#include "verilated.h"
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <vector>

struct Format {
  const char *name;
  int id, w, h, htotal, hsync, hstart, vtotal, vsync, vstart;
  bool interlaced;
};
// CEA-861 timings; vstart and vsync count lines of a field from its vsync.
static const Format FORMATS[] = {
    {"1080p", 7, 1920, 1080, 2200, 44, 192, 1125, 5, 41, false},
    {"1080i", 10, 1920, 1080, 2200, 44, 192, 1125, 5, 20, true},
    {"720p", 14, 1280, 720, 1650, 40, 260, 750, 5, 25, false},
    {"576p", 12, 720, 576, 864, 64, 132, 625, 5, 44, false},
    {"480p", 4, 720, 480, 858, 62, 122, 525, 6, 36, false},
    {"576i", 8, 720, 576, 864, 63, 132, 625, 3, 22, true},
    {"480i", 0, 720, 480, 858, 62, 119, 525, 3, 18, true},
};

static unsigned char quantise(float x) {
  return (unsigned char)std::min(255.f, std::max(0.f, x + .5f));
}

int main(int argc, char **argv) {
  const Format *f = nullptr;
  for (const Format &g : FORMATS)
    if (argc > 1 && !strcmp(argv[1], g.name))
      f = &g;
  if (!f) {
    fprintf(stderr, "usage: Vsimtop FORMAT [vsync-high]\n");
    return 2;
  }
  const bool vsync_high = argc > 2 && !strcmp(argv[2], "vsync-high");
  Vsimtop t;
  std::vector<unsigned char> out(f->w * f->h * 3);
  const int fields = f->interlaced ? 2 : 1, lines = f->h / fields;
  int save, r[8], status = 0;
  long period = 0;
  t.vs = !vsync_high, t.hs = 1, t.av = 0;
  for (int i = 0; i < 64; i++) // flush the power-up state of the delay line
    t.clk = 0, t.eval(), t.clk = 1, t.eval();
  while (scanf("%d %d %d %d %d %d %d %d %d", &save, r, r + 1, r + 2, r + 3,
               r + 4, r + 5, r + 6, r + 7) == 9) {
    t.r0 = r[0], t.r1 = r[1], t.r2 = r[2], t.r3 = r[3];
    t.r4 = r[4], t.r5 = r[5], t.r6 = r[6], t.r7 = r[7], t.r8 = f->id;
    // The bottom field's vsync opens half a line in; its lines follow it.
    const int field = period % fields;
    const long half = field * (f->htotal / 2);
    const long clocks = (long)f->htotal * f->vtotal / fields;
    int row = 0, x = 0;
    bool was = false;
    for (long n = 0; n < clocks; n++) {
      const long at = n + half;
      const int l = at / f->htotal, c = at % f->htotal;
      const int first = f->vstart + field;
      t.vs = (n < (long)f->vsync * f->htotal) == vsync_high;
      t.hs = !(c < f->hsync);
      t.av = l >= first && l < first + lines && c >= f->hstart &&
             c < f->hstart + f->w;
      t.yi = t.av ? std::clamp((c - f->hstart - f->w % 640 / 2) * 1024 /
                                   (f->w - f->w % 640),
                               0, 1023)
                  : 0;
      t.clk = 0, t.eval(), t.clk = 1, t.eval();
      if (t.avo && x < f->w && row < lines) {
        const float Y = t.yo / 4.f, U = t.vo / 4.f - 128, V = t.uo / 4.f - 128;
        unsigned char *p = &out[((row * fields + field) * f->w + x) * 3];
        p[0] = quantise(Y + 1.402f * V);
        p[1] = quantise(Y - .344f * U - .714f * V);
        p[2] = quantise(Y + 1.772f * U);
      }
      if (t.avo)
        x++;
      else if (was) {
        if (x != f->w)
          status = 1,
          fprintf(stderr, "period %ld row %d: %d pixels\n", period, row, x);
        row++, x = 0;
      }
      was = t.avo;
    }
    if (row != lines)
      status = 1, fprintf(stderr, "period %ld: %d rows\n", period, row);
    if (save)
      fwrite(out.data(), 1, out.size(), stdout);
    period++;
  }
  return status;
}
