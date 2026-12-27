// SPDX-License-Identifier: GPL-3.0-only
// 1080p raster driver. stdin: one line per frame "save r0..r7"; stdout: rgb24
// of saved frames
#include "Vsimtop.h"
#include "verilated.h"
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <vector>
int main(int argc, char **argv) {
  bool swap = false, vsync_high = false;
  for (int i = 1; i < argc; i++) {
    swap |= !strcmp(argv[i], "swap");
    vsync_high |= !strcmp(argv[i], "vsync-high");
  }
  Vsimtop t;
  int s, r[8];
  std::vector<unsigned char> f(1920 * 1080 * 3);
  long fr = 0;
  while (scanf("%d %d %d %d %d %d %d %d %d", &s, r, r + 1, r + 2, r + 3, r + 4,
               r + 5, r + 6, r + 7) == 9) {
    t.r0 = r[0];
    t.r1 = r[1];
    t.r2 = r[2];
    t.r3 = r[3];
    t.r4 = r[4];
    t.r5 = r[5];
    t.r6 = r[6];
    t.r7 = r[7];
    size_t p = 0;
    for (int l = 0; l < 1125; l++)
      for (int c = 0; c < 2200; c++) {
        t.vs = (l < 5) == vsync_high;
        t.hs = !(c < 44);
        t.av = (l >= 41 && l < 1121 && c >= 192 && c < 2112);
        t.clk = 0;
        t.eval();
        t.clk = 1;
        t.eval();
        if (t.avo) {
          if (s && p < f.size()) {
            float Y = t.yo / 4.f, U = t.uo / 4.f - 128, V = t.vo / 4.f - 128;
            if (swap)
              std::swap(U, V);
            auto q = [](float x) {
              return (unsigned char)std::min(255.f, std::max(0.f, x + .5f));
            };
            f[p] = q(Y + 1.402f * V);
            f[p + 1] = q(Y - .344f * U - .714f * V);
            f[p + 2] = q(Y + 1.772f * U);
          }
          p += 3;
        }
      }
    if (p != f.size())
      fprintf(stderr, "frame %ld: %zu active bytes\n", fr, p);
    if (s)
      fwrite(f.data(), 1, f.size(), stdout);
    fr++;
  }
}
