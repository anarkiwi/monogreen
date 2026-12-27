-- Copyright (C) 2026 anarkiwi
-- SPDX-License-Identifier: GPL-3.0-only
--
-- This program is free software: you can redistribute it and/or modify it under
-- the terms of the GNU General Public License version 3 as published by the Free
-- Software Foundation. It is distributed WITHOUT ANY WARRANTY. See LICENSE or
-- <https://www.gnu.org/licenses/>.
--
-- monogreen.vhd - 80x25 character screen for Videomancer
-- 640x200 dots, scaled by whole pixels to each format (raster_of) with black borders. Cells are
-- updated below the picture, so no character ever tears.
-- P1 piece  P2 step rate  P3 shape  P4 density  P5 phosphor  P6 scanline gap
-- S7 strike (either edge)  S8 auto strike  S9 hold  S10 input gate  S11 clear  P12 level
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
library work;
use work.core_pkg.all;
use work.video_stream_pkg.all;
use work.video_timing_pkg.all;
use work.monogreen_rom_pkg.all;

architecture monogreen of program_top is
  constant C_PROCESSING_DELAY_CLKS : integer := 32;
  -- The hardware takes Cr on .u and Cb on .v; see docs/hardware.md.
  constant C_SWAP_UV : boolean := true;
  subtype byte is std_logic_vector(7 downto 0);
  type t_ram8 is array (0 to 2047) of byte;
  type t_ram4 is array (0 to 2047) of std_logic_vector(3 downto 0);
  signal m_cur, m_prev : t_ram8 := (others => (others => '0'));
  signal m_age : t_ram4 := (others => (others => '1'));
  signal m_luma : t_ram4 := (others => (others => '0'));
  signal rom : t_rom := C_ROM;
  signal q_cur, q_prev, q_rom, w_cur, w_prev : byte := (others => '0');
  signal q_luma, q_age, w_age : std_logic_vector(3 downto 0) := (others => '0');
  signal r_addr, w_addr, e_addr : unsigned(10 downto 0) := (others => '0');
  signal rom_addr : unsigned(9 downto 0) := (others => '0');
  signal we : std_logic := '0';
  -- raster
  type t_raster is record
    xw    : integer range 1 to 3;    -- pixels per dot
    yh    : integer range 1 to 5;    -- frame lines per dot
    inc   : integer range 1 to 2;    -- frame lines per line of the field
    lit   : integer range 1 to 5;    -- lines of a dot above its scanline gap
    top   : integer range 0 to 127;  -- lines of the field above the picture
    delay : integer range 0 to 63;   -- clocks from the first active pixel to the first fetch
  end record;
  -- A cell is fetched while the one before it is shown. Narrower dots leave less time for that, so
  -- their fetch starts later in the line, after any left border, to keep one latency for all formats.
  function raster_of(id : std_logic_vector(3 downto 0)) return t_raster is
  begin
    case id is
      when C_NTSC                             => return (1, 1, 1, 1, 20, 56);
      when C_PAL                              => return (1, 1, 1, 1, 44, 56);
      when C_480P                             => return (1, 2, 1, 1, 40, 56);
      when C_576P                             => return (1, 2, 1, 1, 88, 56);
      when C_720P60 | C_720P5994 | C_720P50   => return (2, 3, 1, 2, 60, 8);
      when C_1080I60 | C_1080I5994 | C_1080I50 => return (3, 5, 2, 3, 20, 0);
      when others                             => return (3, 5, 1, 3, 40, 0);
    end case;
  end function;
  signal ras  : t_raster := (3, 5, 1, 3, 40, 0);
  signal r_av, r_vs, r_hs, run, bottom : std_logic := '0';
  signal hpos : unsigned(11 downto 0) := (others => '0');
  signal hold_off : integer range 0 to 63 := 0;
  signal ph   : integer range 0 to 23 := 0;
  signal col  : unsigned(6 downto 0) := (others => '0');
  signal line : unsigned(10 downto 0) := (others => '0');
  signal vsub, vsub_q : integer range 0 to 4 := 0;
  signal rowpix : unsigned(2 downto 0) := (others => '0');
  signal base : unsigned(10 downto 0) := (others => '0');
  signal win, start : std_logic := '0';
  -- pixels
  signal b_cur, b_prev, sh_cur, sh_prev : byte := (others => '0');
  signal ghost, ghost_q, l0, l1, l2 : unsigned(4 downto 0) := (others => '0');
  signal osub : integer range 0 to 2 := 0;
  signal fade : unsigned(5 downto 0) := (others => '0');
  signal y0, u0, v0, y1, u1, v1, y2, u2, v2 : std_logic_vector(9 downto 0) := (others => '0');
  type t_sync is array (0 to C_PROCESSING_DELAY_CLKS - 1) of std_logic_vector(3 downto 0);
  signal sync : t_sync := (others => (others => '1'));
  -- engine
  constant SPIRALS : natural := 0;
  constant FOREST  : natural := 1;
  constant PLASMA  : natural := 2;
  constant MAZE    : natural := 3;
  constant SWELL   : natural := 4;
  constant PLUME   : natural := 5;
  constant LATTICE : natural := 6;
  constant MIRROR  : natural := 7;
  signal busy, step, strike, s7_d, hit, rare, gate : std_logic := '0';
  signal st : integer range 0 to 12 := 0;
  signal n : unsigned(10 downto 0) := (others => '0');
  signal x : unsigned(6 downto 0) := (others => '0');
  signal y : unsigned(4 downto 0) := (others => '0');
  signal t : unsigned(7 downto 0) := (others => '0');
  signal fcnt : unsigned(3 downto 0) := (others => '0');
  signal agediv : unsigned(2 downto 0) := (others => '0');
  signal age_en, inv, side : std_logic := '0';
  signal c_cur, c_prev, g_spiral, g_forest, g_maze, g_lattice, g_swell, g_plume, g_tone, g_new : byte
    := (others => '0');
  signal left_old : byte := (others => '0');  -- the cell to the left, before this pass
  -- What an automaton sees: its four neighbours before this pass, blank beyond the edges
  signal automaton : std_logic := '0';
  signal above_c, below_c, left_c, right_c : byte := (others => '0');
  signal nb : byte := (others => '0');  -- the cell Plume reads
  signal c_age : unsigned(3 downto 0) := (others => '0');
  signal lfsr : std_logic_vector(15 downto 0) := x"ACE1";
  signal rnd : std_logic_vector(15 downto 0) := (others => '0');
  -- Strikes, and the patches that restart an automaton, fall where three slanting waves add up high
  type t_slants is array (0 to 2) of unsigned(7 downto 0);
  signal seeds, slant : t_slants := (others => (others => '0'));
  signal blob : unsigned(8 downto 0) := (others => '0');
  signal piece : unsigned(2 downto 0) := (others => '0');
  signal shape : unsigned(1 downto 0) := (others => '0');
  signal wave1, wave2, height : unsigned(7 downto 0) := (others => '0');
  signal above : signed(9 downto 0) := (others => '0');  -- dots from the foot of the cell up to the wave
  signal c_luma : std_logic_vector(3 downto 0) := (others => '0');
  -- Working memory. Each piece uses its own part:
  --   0 to 79   automata: the row above before this pass.  Plasma: the column buffer
  --   128..152  Plasma: the row buffer
  --   160..239  Swell: how far strikes have moved each column in time
  type t_aux is array (0 to 255) of byte;
  signal m_aux : t_aux := (others => (others => '0'));
  signal a_addr, a_waddr : unsigned(7 downto 0) := (others => '0');
  signal a_we : std_logic := '0';
  signal q_aux, a_wdata : byte := (others => '0');
  signal tb, moved : unsigned(7 downto 0) := (others => '0');  -- column time, and its offset from t
  signal nucleus, bolt, renew, patch : std_logic := '0';
  -- Plasma: wave phases for this cell, this row and this step, and the buffers' values
  type t_phase is array (0 to 3) of unsigned(7 downto 0);
  signal px, py, pt : t_phase := (others => (others => '0'));
  signal bx, by, wx, wy : unsigned(7 downto 0) := (others => '0');
  signal phrase, preset : unsigned(1 downto 0) := (others => '0');
  signal tone_in : unsigned(3 downto 0) := (others => '0');
  -- Per preset: two steps per column, two per row, and four per step of the piece
  type t_steps is array (0 to 3, 0 to 7) of natural range 0 to 15;
  constant C_WAVES : t_steps := (
    (2, 3, 6, 5, 2, 1, 3, 1), (4, 1, 9, 4, 1, 2, 2, 3), (5, 2, 7, 10, 3, 1, 1, 2), (3, 7, 4, 11, 1, 3, 2, 1));
  -- input luma, sampled once per cell
  signal l_run : std_logic := '0';
  signal l_ph : integer range 0 to 23 := 0;
  signal l_col : unsigned(6 downto 0) := (others => '0');
  signal l_avg : unsigned(9 downto 0) := (others => '0');

  -- Spirals, Forest and Lattice glyphs carry a shape, then a phase, in the low bits.
  constant C_CYCLE : std_logic_vector(1 downto 0) := "11";
  constant BURNING : unsigned(2 downto 0) := "111";
  function in_cycle(g : byte) return boolean is
  begin
    return g(6 downto 5) = C_CYCLE;
  end function;
  function at_phase(g : byte; p : unsigned(2 downto 0)) return boolean is
  begin
    return in_cycle(g) and unsigned(g(2 downto 0)) = p;
  end function;
  -- Lattice cells are live from phase 3 up.
  function live(g : byte) return natural is
  begin
    if in_cycle(g) and unsigned(g(2 downto 0)) >= 3 then return 1; else return 0; end if;
  end function;
  -- By shape, in Wolfram's numbering: bit 2n + c is the next state of a cell in state c with n live neighbours.
  type t_codes is array (0 to 3) of std_logic_vector(9 downto 0);
  constant C_CODES : t_codes := (
    std_logic_vector(to_unsigned(622, 10)), std_logic_vector(to_unsigned(314, 10)),
    std_logic_vector(to_unsigned(665, 10)), std_logic_vector(to_unsigned(899, 10)));

  -- Maze glyphs carry which way the mirror leans, then a walker leaving on each side, in the low bits.
  constant C_MAZE : std_logic_vector(1 downto 0) := "10";
  constant LEAN  : natural := 4;
  constant NORTH : natural := 3;
  constant SOUTH : natural := 2;
  constant EAST  : natural := 1;
  constant WEST  : natural := 0;
  function leaves(g : byte; side : natural) return std_logic is
  begin
    if g(6 downto 5) = C_MAZE then return g(side); else return '0'; end if;
  end function;

  function triangle(a : unsigned(7 downto 0)) return unsigned is
  begin
    if a(7) = '1' then return '0' & not a(6 downto 0); else return '0' & a(6 downto 0); end if;
  end function;

  -- Glyphs from dark to bright, 16 per shape.
  type t_tone is array (0 to 63) of integer range 0 to 127;
  constant C_TONE : t_tone := (
    0, 0, 16, 19, 32, 33, 34, 38, 35, 40, 42, 43, 47, 41, 8, 8,
    0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8,
    48, 49, 50, 52, 56, 51, 60, 53, 58, 54, 57, 55, 59, 61, 62, 63,
    0, 0, 24, 36, 39, 37, 38, 33, 42, 34, 44, 45, 46, 47, 41, 8);

  type t_lvl is array (0 to 15) of integer range 0 to 31;
  constant C_DECAY : t_lvl := (20, 15, 12, 10, 8, 7, 6, 5, 4, 4, 3, 3, 2, 2, 1, 0);
  type t_10 is array (0 to 31) of std_logic_vector(9 downto 0);
  function ramp(a, b : integer) return t_10 is
    variable r : t_10;
  begin
    for i in 0 to 31 loop r(i) := std_logic_vector(to_unsigned(a + (b - a) * i / 31, 10)); end loop;
    return r;
  end function;
  constant C_Y : t_10 := ramp(0, 720);
  constant C_U : t_10 := ramp(512, 330);
  constant C_V : t_10 := ramp(512, 140);
begin
  p_mem : process(clk) begin
    if rising_edge(clk) then
      if we = '1' then
        m_cur(to_integer(w_addr)) <= w_cur;
        m_prev(to_integer(w_addr)) <= w_prev;
        m_age(to_integer(w_addr)) <= w_age;
      end if;
      q_cur <= m_cur(to_integer(r_addr));
      q_prev <= m_prev(to_integer(r_addr));
      q_age <= m_age(to_integer(r_addr));
      q_luma <= m_luma(to_integer(r_addr));
      q_rom <= rom(to_integer(rom_addr));
      if a_we = '1' then m_aux(to_integer(a_waddr)) <= a_wdata; end if;
      q_aux <= m_aux(to_integer(a_addr));
    end if;
  end process;

  p_raster : process(clk)
    variable sol : boolean;
  begin
    if rising_edge(clk) then
      ras <= raster_of(registers_in(8)(3 downto 0));
      r_av <= data_in.avid; r_vs <= data_in.vsync_n; r_hs <= data_in.hsync_n;
      sol := data_in.avid = '1' and r_av = '0';
      start <= '0';
      if data_in.hsync_n = '1' and r_hs = '0' then hpos <= (others => '0'); else hpos <= hpos + 1; end if;

      -- horizontal: 80 cells per line, running past the end of active video where the fetch starts late
      if sol then
        ph <= 0; col <= (others => '0'); hold_off <= ras.delay;
        if ras.delay = 0 then run <= '1'; else run <= '0'; end if;
      elsif hold_off /= 0 then
        hold_off <= hold_off - 1;
        if hold_off = 1 then run <= '1'; end if;
      elsif run = '1' then
        if ph = 8 * ras.xw - 1 then
          ph <= 0; col <= col + 1;
          if col = 79 then run <= '0'; end if;
        else ph <= ph + 1; end if;
      end if;

      -- input luma: one low-passed sample near the middle of each cell, over the cell's own pixels
      l_avg <= l_avg - shift_right(l_avg, 2) + shift_right(unsigned(data_in.y), 2);
      if (sol and ras.delay = 0) or (hold_off /= 0 and hold_off = 8 * (3 - ras.xw)) then
        l_run <= '1'; l_ph <= 0; l_col <= (others => '0');
      elsif sol then
        l_run <= '0';
      elsif l_run = '1' then
        if l_ph = 8 * ras.xw - 1 then
          l_ph <= 0; l_col <= l_col + 1;
          if l_col = 79 then l_run <= '0'; end if;
        else l_ph <= l_ph + 1; end if;
      end if;
      if l_run = '1' and l_ph = 4 * ras.xw + 2 and win = '1' and rowpix = 4 and vsub < ras.inc then
        m_luma(to_integer(base + l_col)) <= std_logic_vector(l_avg(9 downto 6));
      end if;

      -- vertical: either edge of vsync restarts the raster, because its polarity follows the source and
      -- both edges fall in blanking. A vsync half a line away from hsync opens the bottom field.
      if r_vs /= data_in.vsync_n then
        line <= (others => '0'); win <= '0';
        if hpos >= 512 and hpos < 2048 then bottom <= '1'; else bottom <= '0'; end if;
      elsif sol then
        line <= line + 1;
        if line = ras.top then
          win <= '1'; base <= (others => '0'); rowpix <= "000"; vsub <= 0;
          if ras.inc = 2 and bottom = '1' then vsub <= 1; end if;
        elsif win = '1' then
          if vsub + ras.inc >= ras.yh then
            vsub <= vsub + ras.inc - ras.yh; rowpix <= rowpix + 1;
            if rowpix = 7 then
              base <= base + 80;
              if base = 24 * 80 then win <= '0'; start <= '1'; end if;
            end if;
          else vsub <= vsub + ras.inc; end if;
        end if;
      end if;

      -- one read port: the engine owns it below the picture, the display otherwise
      if busy = '1' then r_addr <= e_addr;
      elsif ph = 0 then r_addr <= base + col; end if;
      if ph = 2 then rom_addr <= unsigned(q_cur(6 downto 0)) & rowpix; end if;
      if ph = 4 then b_cur <= q_rom xor (7 downto 0 => q_cur(7)); rom_addr <= unsigned(q_prev(6 downto 0)) & rowpix; end if;
      if ph = 6 then b_prev <= q_rom xor (7 downto 0 => q_prev(7)); ghost <= to_unsigned(C_DECAY(to_integer(unsigned(q_age))), 5); end if;
      if run = '1' and ph = 8 * ras.xw - 1 then
        osub <= 0; ghost_q <= ghost; vsub_q <= vsub;
        if win = '1' then sh_cur <= b_cur; sh_prev <= b_prev;
        else sh_cur <= (others => '0'); sh_prev <= (others => '0'); end if;
      elsif osub = ras.xw - 1 then
        osub <= 0; sh_cur <= sh_cur(6 downto 0) & '0'; sh_prev <= sh_prev(6 downto 0) & '0';
      else osub <= osub + 1; end if;
      if sh_cur(7) = '1' then l0 <= to_unsigned(31, 5);
      elsif sh_prev(7) = '1' then l0 <= ghost_q; else l0 <= (others => '0'); end if;
      if vsub_q >= ras.lit then
        case registers_in(5)(9 downto 8) is
          when "00" => l1 <= l0; when "01" => l1 <= '0' & l0(4 downto 1);
          when "10" => l1 <= "000" & l0(4 downto 3); when others => l1 <= (others => '0');
        end case;
      else l1 <= l0; end if;
      fade <= to_unsigned(32, 6) - ('0' & unsigned(registers_in(7)(9 downto 5)));
      if l1 >= fade - 1 then l2 <= resize(l1 - (fade - 1), 5); else l2 <= (others => '0'); end if;
      y0 <= C_Y(to_integer(l2)); u0 <= C_U(to_integer(l2)); v0 <= C_V(to_integer(l2));
      y1 <= y0; u1 <= u0; v1 <= v0;
      y2 <= y1; u2 <= u1; v2 <= v1;
      data_out.y <= y2;
      if C_SWAP_UV then data_out.u <= v2; data_out.v <= u2;
      else data_out.u <= u2; data_out.v <= v2; end if;
      sync(0) <= data_in.avid & data_in.hsync_n & data_in.vsync_n & data_in.field_n;
      for i in 1 to C_PROCESSING_DELAY_CLKS - 1 loop sync(i) <= sync(i - 1); end loop;
    end if;
  end process;
  data_out.avid <= sync(C_PROCESSING_DELAY_CLKS - 1)(3);
  data_out.hsync_n <= sync(C_PROCESSING_DELAY_CLKS - 1)(2);
  data_out.vsync_n <= sync(C_PROCESSING_DELAY_CLKS - 1)(1);
  data_out.field_n <= sync(C_PROCESSING_DELAY_CLKS - 1)(0);

  p_engine : process(clk)
    variable sum : unsigned(8 downto 0);
    variable to_n, to_s, to_e, to_w, m : std_logic;
    variable near : natural range 0 to 4;
    variable xw, tw : unsigned(7 downto 0);
    variable final : byte;
    variable ahead : unsigned(2 downto 0);
    variable both : unsigned(7 downto 0);
  begin
    if rising_edge(clk) then
      we <= '0'; a_we <= '0';
      if start = '1' then
        busy <= '1'; st <= 0; n <= (others => '0'); x <= (others => '0'); y <= (others => '0');
        piece <= unsigned(registers_in(0)(9 downto 7));
        case to_integer(unsigned(registers_in(0)(9 downto 7))) is
          when SPIRALS | FOREST | MAZE | LATTICE => automaton <= '1';
          when others => automaton <= '0';
        end case;
        shape <= unsigned(registers_in(2)(9 downto 8));
        preset <= unsigned(registers_in(2)(9 downto 8)) xor phrase;
        step <= '0'; strike <= '0'; renew <= '0';
        seeds <= (unsigned(lfsr(7 downto 0)), unsigned(lfsr(15 downto 8)), unsigned(lfsr(11 downto 4)));
        s7_d <= registers_in(6)(0);
        if s7_d /= registers_in(6)(0) then strike <= '1'; end if;
        if registers_in(6)(2) = '0' then
          if fcnt >= not unsigned(registers_in(1)(9 downto 6)) then
            fcnt <= (others => '0'); step <= '1'; t <= t + 1;
            for i in 0 to 3 loop
              if i mod 2 = 0 then pt(i) <= pt(i) + C_WAVES(to_integer(preset), 4 + i);
              else pt(i) <= pt(i) - C_WAVES(to_integer(preset), 4 + i); end if;
            end loop;
            if t(6 downto 0) = 127 then
              phrase <= unsigned(lfsr(1 downto 0)); renew <= '1';
            end if;
            if registers_in(6)(1) = '1' and t(3 downto 0) = 15 then strike <= '1'; end if;
          else fcnt <= fcnt + 1; end if;
        end if;
        agediv <= agediv + 1;
        case registers_in(4)(9 downto 8) is
          when "00" => age_en <= '1'; when "01" => age_en <= agediv(0);
          when "10" => age_en <= agediv(0) and agediv(1); when others => age_en <= agediv(0) and agediv(1) and agediv(2);
        end case;
      elsif busy = '1' then
        lfsr <= lfsr(14 downto 0) & (lfsr(15) xor lfsr(13) xor lfsr(12) xor lfsr(10));
        if st = 12 then st <= 0; else st <= st + 1; end if;
        case st is
          when 0 => e_addr <= n;
            if automaton = '1' then a_addr <= '0' & x;
            elsif piece = PLASMA then
              if y = 0 and step = '1' then a_addr <= '0' & (x + 1); else a_addr <= '0' & x; end if;
            else a_addr <= ('0' & x) + 160; end if;
            if x = 0 then
              if y = 0 then py <= (pt(2), pt(3), others => (others => '0')); end if;
              px <= (pt(0), pt(1), others => (others => '0'));
            end if;
          when 1 =>
            slant(0) <= (x(4 downto 0) & "000") + ('0' & y & "00") + seeds(0);
            slant(1) <= (y(3 downto 0) & "0000") - (x(5 downto 0) & "00") + seeds(1);
            slant(2) <= (x(5 downto 0) & "00") + (x & '0') + (y & "000") + ("00" & y & '0') + seeds(2);
            wx <= (triangle(px(0)) + triangle(px(1))) srl 4;
            wy <= (triangle(py(0)) + triangle(py(1))) srl 4;
          when 2 =>
            rnd <= lfsr;
            moved <= unsigned(q_aux); tb <= t + unsigned(q_aux);
            if y = 0 and step = '1' then
              if x = 79 then bx <= wx; else bx <= unsigned(q_aux) + wx; end if;
            else bx <= unsigned(q_aux); end if;
            if step = '1' then a_addr <= "100" & (y + 1); else a_addr <= "100" & y; end if;
          when 3 =>
            if y = 0 then above_c <= x"00"; else above_c <= std_logic_vector(moved); end if;
            if x = 0 then left_c <= x"00"; else left_c <= left_old; end if;
            xw := '0' & x; tw := tb(6 downto 0) & '0';
            case shape is
              when "00" => wave1 <= shift_left(xw, 1) + tw; wave2 <= shift_left(xw, 1) + xw - tb;
              when "01" => wave1 <= shift_left(xw, 2) + tw; wave2 <= xw - tb;
              when "10" => wave1 <= shift_left(xw, 2) + xw + tw; wave2 <= shift_left(xw, 1) - tb;
              when others => wave1 <= shift_left(xw, 3) + tw; wave2 <= shift_left(xw, 1) + xw - tb;
            end case;
            blob <= resize(triangle(slant(0)), 9) + triangle(slant(1)) + triangle(slant(2)) + unsigned(rnd(12 downto 8));
            -- a strike bends the column buffer along the first wave
            if piece = PLASMA and y = 0 and strike = '1' then bx <= bx + shift_right(triangle(slant(0)), 1); end if;
            -- Plume spreads sideways away from the centre, or rises
            case shape is
              when "00" => side <= rnd(8) and rnd(10);
              when "01" => side <= rnd(8);
              when "10" => side <= rnd(8) or rnd(10);
              when others => side <= rnd(8) and rnd(10) and rnd(12);
            end case;
            if automaton = '1' then e_addr <= n + 1;
            elsif piece = PLUME and x < 40 and (y = 24 or (rnd(8) and (rnd(10) or shape(0))) = '1') then e_addr <= n + 1;
            else e_addr <= n + 80; end if;
          when 4 => e_addr <= n + 80; c_cur <= q_cur; c_prev <= q_prev; c_age <= unsigned(q_age);
            if unsigned(rnd(7 downto 0)) <= unsigned(registers_in(3)(9 downto 2)) then hit <= '1'; else hit <= '0'; end if;
            if rnd(15 downto 13) = "000" then rare <= '1'; else rare <= '0'; end if;
            c_luma <= q_luma;
            sum := ('0' & triangle(wave1)) + ('0' & triangle(wave2));
            height <= resize(sum - shift_right(sum, 2), 8);
          when 5 =>
            if x = 0 then
              if step = '0' then by <= unsigned(q_aux);
              elsif y = 24 then by <= wy;
              else by <= unsigned(q_aux) + wy; end if;
            end if;
            above <= signed(resize(height, 10)) - signed(shift_left(resize(24 - y, 10), 3));
          when 6 => nb <= q_cur;
            if x = 79 then right_c <= x"00"; else right_c <= q_cur; end if;
            both := bx + by;
            if both(7) = '1' then both := not both; end if;
            if piece = PLASMA then tone_in <= both(6 downto 3); else tone_in <= unsigned(c_luma); end if;
            if lfsr(10 downto 0) = "00000000000" then nucleus <= '1'; else nucleus <= '0'; end if;
            if lfsr(13 downto 0) = "00000000000000" then bolt <= '1'; else bolt <= '0'; end if;
          when 7 =>
            if y = 24 then below_c <= x"00"; else below_c <= q_cur; end if;
            if renew = '1' and blob >= 288 then patch <= '1'; else patch <= '0'; end if;
            g_tone <= std_logic_vector(to_unsigned(C_TONE(to_integer(shape & tone_in)), 8));
          when 8 =>
            -- Spirals: a cell takes the next phase when a neighbour is already there, or rarely by itself.
            -- It must see its neighbours as they were before this pass, or waves would cross the screen at once.
            -- Spirals wear out into plain waves, so now and then one patch starts again from random phases.
            g_spiral <= '0' & C_CYCLE & std_logic_vector(shape) & c_cur(2 downto 0);
            ahead := unsigned(c_cur(2 downto 0)) + 1;
            if not in_cycle(c_cur) or patch = '1' then g_spiral(2 downto 0) <= rnd(11 downto 9);
            elsif nucleus = '1' or at_phase(left_c, ahead) or at_phase(right_c, ahead)
              or at_phase(above_c, ahead) or at_phase(below_c, ahead) then
              g_spiral(2 downto 0) <= std_logic_vector(ahead);
            end if;

            -- Forest: bare ground, trees of six ages, then fire, which burns one step and takes the trees beside it
            g_forest <= '0' & C_CYCLE & '0' & shape(0) & c_cur(2 downto 0);
            if not in_cycle(c_cur) then
              if unsigned(rnd(11 downto 9)) = BURNING then g_forest(2 downto 0) <= "000";
              else g_forest(2 downto 0) <= rnd(11 downto 9); end if;
            elsif unsigned(c_cur(2 downto 0)) = BURNING then g_forest(2 downto 0) <= "000";
            elsif c_cur(2 downto 0) = "000" then
              g_forest(0) <= hit and rare and not rnd(12) and (shape(1) or not (rnd(11) or rnd(10)));
            elsif bolt = '1' or at_phase(left_c, BURNING) or at_phase(right_c, BURNING)
              or at_phase(above_c, BURNING) or at_phase(below_c, BURNING) then
              g_forest(2 downto 0) <= std_logic_vector(BURNING);
            elsif hit = '1' and rnd(12 downto 9) = "0000" and c_cur(2 downto 0) /= "110" then
              g_forest(2 downto 0) <= std_logic_vector(ahead);
            end if;

            -- Lattice: the next state follows from the cell and how many of its neighbours are live
            near := live(left_c) + live(right_c) + live(above_c) + live(below_c);
            m := C_CODES(to_integer(shape))(2 * near + live(c_cur));
            if not in_cycle(c_cur) or patch = '1' then m := rnd(9); end if;
            g_lattice <= '0' & C_CYCLE & "00000";
            if m = '1' then g_lattice(2 downto 0) <= std_logic_vector(to_unsigned(3 + near, 3)); end if;

            -- Maze: walkers enter from the sides, turn at the cell's mirror or rotator, and leave it leaning the
            -- other way. The edges send them back. Rarely, a cell's walkers are replaced by one or none.
            m := c_cur(LEAN);
            to_e := leaves(left_c, EAST); to_w := leaves(right_c, WEST);
            to_s := leaves(above_c, SOUTH); to_n := leaves(below_c, NORTH);
            if x = 0 then to_e := leaves(c_cur, WEST); end if;
            if x = 79 then to_w := leaves(c_cur, EAST); end if;
            if y = 0 then to_s := leaves(c_cur, NORTH); end if;
            if y = 24 then to_n := leaves(c_cur, SOUTH); end if;
            g_maze <= '0' & C_MAZE & (m xor (not shape(1) and (to_e xor to_w xor to_s xor to_n))) & "0000";
            if (shape(0) xor m) = '0' then g_maze(NORTH) <= to_e; g_maze(SOUTH) <= to_w;
            else g_maze(NORTH) <= to_w; g_maze(SOUTH) <= to_e; end if;
            if m = '0' then g_maze(EAST) <= to_n; g_maze(WEST) <= to_s;
            else g_maze(EAST) <= to_s; g_maze(WEST) <= to_n; end if;
            if nucleus = '1' or c_cur(6 downto 5) /= C_MAZE then
              g_maze <= '0' & C_MAZE & m & "0000";
              if c_cur(6 downto 5) /= C_MAZE then g_maze(LEAN) <= rnd(9); end if;
              g_maze(to_integer(unsigned(rnd(11 downto 10)))) <= hit and rare;
            end if;

            -- Swell: bars of eighths at the surface, thinner textures with depth
            if above <= 0 then g_swell <= x"00";
            elsif above < 8 then g_swell <= "00000" & std_logic_vector(above(2 downto 0));
            elsif above < 24 then g_swell <= x"08";
            elsif above < 56 then g_swell <= x"28";
            elsif above < 104 then g_swell <= "00010" & std_logic_vector(wave1(4 downto 2));
            else g_swell <= x"10"; end if;

            -- Plume: glyphs leave a vent at the bottom centre, and thin out as they travel
            if y = 24 and x >= 38 and x < 42 then g_plume <= t(4) & "0101" & std_logic_vector(t(3 downto 1));
            elsif (rare and not hit) = '1' then g_plume <= x"00";
            elsif x >= 40 and (side = '1' or y = 24) then g_plume <= left_old;
            else g_plume <= nb; end if;
          when 9 =>
            gate <= step and (not registers_in(6)(3) or c_luma(3));
            inv <= strike and blob(8);
          when 10 =>
            g_new <= c_cur;
            if gate = '1' then
              case to_integer(piece) is
                when SPIRALS => if (hit = '1' and rare = '0') or patch = '1' then g_new <= g_spiral; end if;
                when FOREST => g_new <= g_forest;
                when MAZE => g_new <= g_maze;
                when LATTICE => if hit = '1' or patch = '1' then g_new <= g_lattice; end if;
                when SWELL => if hit = '1' then g_new <= g_swell; end if;
                when PLUME => g_new <= g_plume;
                when others => if hit = '1' then g_new <= g_tone; end if;  -- Plasma and Mirror
              end case;
            end if;
          when 11 =>
            w_addr <= n; we <= '1'; left_old <= c_cur;
            -- a strike changes what the piece works from, not only how the cell looks
            final := (g_new(7) xor inv) & g_new(6 downto 0);
            if automaton = '1' then
              final(7) := g_new(7);
              if piece = MAZE then final(LEAN) := g_new(LEAN) xor inv;
              elsif piece = SPIRALS then final(2) := g_new(2) xor inv;
              elsif inv = '1' then
                final(6 downto 0) := C_CYCLE & "00000";
                if piece = FOREST then final(2 downto 0) := std_logic_vector(BURNING);
                elsif live(g_new) = 0 then final(1 downto 0) := "11"; end if;
              end if;
            end if;
            if registers_in(6)(4) = '1' then final := x"00"; end if;
            w_cur <= final;
            if final /= c_cur then
              w_prev <= c_cur; w_age <= x"0";
            else
              w_prev <= c_prev;
              if age_en = '1' and c_age /= 15 then w_age <= std_logic_vector(c_age + 1); else w_age <= std_logic_vector(c_age); end if;
            end if;
            case to_integer(piece) is
              when SPIRALS | FOREST | MAZE | LATTICE => a_we <= '1'; a_waddr <= '0' & x; a_wdata <= c_cur;
              when PLASMA => a_we <= '1';
                if y = 0 then a_waddr <= '0' & x; a_wdata <= std_logic_vector(bx);
                else a_waddr <= "100" & y; a_wdata <= std_logic_vector(by); end if;
              when others => -- once per column, in the last row
                a_waddr <= ('0' & x) + 160; a_wdata <= std_logic_vector(moved);
                if y = 24 then a_we <= '1'; end if;
                if strike = '1' then
                  if moved < shift_right(triangle(slant(0)), 1) then a_wdata <= std_logic_vector(shift_right(triangle(slant(0)), 1)); end if;
                elsif step = '1' and t(0) = '1' and moved /= 0 then a_wdata <= std_logic_vector(moved - 1); end if;
            end case;
            if registers_in(6)(4) = '1' then a_wdata <= x"00"; end if;
          when 12 =>
            px(0) <= px(0) + C_WAVES(to_integer(preset), 0); px(1) <= px(1) + C_WAVES(to_integer(preset), 1);
            if x = 79 then
              py(0) <= py(0) + C_WAVES(to_integer(preset), 2); py(1) <= py(1) + C_WAVES(to_integer(preset), 3);
            end if;
            n <= n + 1;
            if x = 79 then x <= (others => '0'); y <= y + 1; if y = 24 then busy <= '0'; end if;
            else x <= x + 1; end if;
          when others => null;
        end case;
      end if;
    end if;
  end process;
end architecture;
