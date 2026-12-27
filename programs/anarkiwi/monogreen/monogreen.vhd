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
  -- Sources disagree on whether the hardware swaps the two chroma channels
  -- (see HANDOFF.md). true = drive .u with Cr and .v with Cb. Settle by capture.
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
  constant RINGS   : natural := 0;
  constant WEAVE   : natural := 1;
  constant DRIFT   : natural := 2;
  constant CIRCUIT : natural := 3;
  constant SWELL   : natural := 4;
  constant PLUME   : natural := 5;
  constant LISTING : natural := 6;
  constant MIRROR  : natural := 7;
  signal busy, step, strike, s7_d, hit, rare, gate : std_logic := '0';
  signal st : integer range 0 to 12 := 0;
  signal n : unsigned(10 downto 0) := (others => '0');
  signal x : unsigned(6 downto 0) := (others => '0');
  signal y : unsigned(4 downto 0) := (others => '0');
  signal dx, dy : unsigned(6 downto 0) := (others => '0');
  signal d, t, v, w : unsigned(7 downto 0) := (others => '0');
  signal fcnt : unsigned(3 downto 0) := (others => '0');
  signal agediv : unsigned(2 downto 0) := (others => '0');
  signal age_en, inv, side : std_logic := '0';
  signal c_cur, c_prev, nb, g_ring, g_weave, g_drift, g_circuit, g_swell, g_plume, g_list, g_mirror, g_new : byte
    := (others => '0');
  signal left_old, left_new : byte := (others => '0');  -- the cell to the left, before and after this pass
  signal c_age : unsigned(3 downto 0) := (others => '0');
  signal lfsr : std_logic_vector(15 downto 0) := x"ACE1";
  signal rnd : std_logic_vector(15 downto 0) := (others => '0');
  signal seed : unsigned(5 downto 0) := (others => '0');
  signal piece : unsigned(2 downto 0) := (others => '0');
  signal shape : unsigned(1 downto 0) := (others => '0');
  signal wave1, wave2, height : unsigned(7 downto 0) := (others => '0');
  signal above : signed(9 downto 0) := (others => '0');  -- dots from the foot of the cell up to the wave
  signal text_line : std_logic_vector(7 downto 0) := (others => '0');
  signal c_luma : std_logic_vector(3 downto 0) := (others => '0');
  -- input luma, sampled once per cell
  signal l_run : std_logic := '0';
  signal l_ph : integer range 0 to 23 := 0;
  signal l_col : unsigned(6 downto 0) := (others => '0');
  signal l_avg : unsigned(9 downto 0) := (others => '0');

  -- Line glyphs carry their open sides in the low bits.
  constant C_LINES : std_logic_vector(2 downto 0) := "101";
  constant NORTH : natural := 3;
  constant SOUTH : natural := 2;
  constant EAST  : natural := 1;
  constant WEST  : natural := 0;
  function opens(g : byte; side : natural) return std_logic is
  begin
    if g(6 downto 4) = C_LINES then return g(side); else return '0'; end if;
  end function;

  function triangle(a : unsigned(7 downto 0)) return unsigned is
  begin
    if a(7) = '1' then return '0' & not a(6 downto 0); else return '0' & a(6 downto 0); end if;
  end function;

  -- Glyphs from dark to bright, 16 per shape.
  type t_tone is array (0 to 63) of integer range 0 to 127;
  constant C_TONE : t_tone := (
    0, 0, 16, 19, 32, 33, 34, 38, 35, 64, 66, 67, 71, 65, 8, 8,
    0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8,
    48, 49, 50, 52, 56, 51, 60, 53, 58, 54, 57, 55, 59, 61, 62, 63,
    80, 81, 82, 84, 88, 83, 92, 85, 90, 86, 89, 87, 91, 93, 94, 95);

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
    variable e, s, turn : std_logic;
    variable xw, tw : unsigned(7 downto 0);
    variable final : byte;
  begin
    if rising_edge(clk) then
      we <= '0';
      if start = '1' then
        busy <= '1'; st <= 0; n <= (others => '0'); x <= (others => '0'); y <= (others => '0');
        piece <= unsigned(registers_in(0)(9 downto 7)); shape <= unsigned(registers_in(2)(9 downto 8));
        step <= '0'; strike <= '0';
        s7_d <= registers_in(6)(0);
        if s7_d /= registers_in(6)(0) then strike <= '1'; seed <= unsigned(lfsr(5 downto 0)); end if;
        if registers_in(6)(2) = '0' then
          if fcnt >= not unsigned(registers_in(1)(9 downto 6)) then
            fcnt <= (others => '0'); step <= '1'; t <= t + 1;
            if registers_in(6)(1) = '1' and t(3 downto 0) = 15 then strike <= '1'; seed <= unsigned(lfsr(5 downto 0)); end if;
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
            if x >= 40 then dx <= x - 40; else dx <= 39 - x; end if;
            if y >= 12 then dy <= "00" & (y - 12); else dy <= "00" & (12 - y); end if;
          when 1 => d <= ('0' & dx) + (dy(6 downto 0) & '0');
            xw := '0' & x; tw := t(6 downto 0) & '0';
            case shape is
              when "00" => wave1 <= shift_left(xw, 1) + tw; wave2 <= shift_left(xw, 1) + xw - t;
              when "01" => wave1 <= shift_left(xw, 2) + tw; wave2 <= xw - t;
              when "10" => wave1 <= shift_left(xw, 2) + xw + tw; wave2 <= shift_left(xw, 1) - t;
              when others => wave1 <= shift_left(xw, 3) + tw; wave2 <= shift_left(xw, 1) + xw - t;
            end case;
          when 2 =>
            case shape is
              when "00" => v <= d - t; when "01" => v <= (d(6 downto 0) & '0') - t;
              when "10" => v <= (d xor ('0' & dx)) - t; when others => v <= (d(5 downto 0) & "00") - t;
            end case;
            w <= (('0' & x) + t) xor (("00" & y & '0') + ('0' & t(7 downto 1)));
            rnd <= lfsr;
          when 3 =>
            -- Plume spreads sideways away from the centre, or rises
            case shape is
              when "00" => side <= rnd(8) and rnd(10);
              when "01" => side <= rnd(8);
              when "10" => side <= rnd(8) or rnd(10);
              when others => side <= rnd(8) and rnd(10) and rnd(12);
            end case;
            if piece = DRIFT then e_addr <= n + 1;
            elsif piece = CIRCUIT then e_addr <= n - 80;
            elsif piece = PLUME and x < 40 and (y = 24 or (rnd(8) and (rnd(10) or shape(0))) = '1') then e_addr <= n + 1;
            else e_addr <= n + 80; end if;
          when 4 => c_cur <= q_cur; c_prev <= q_prev; c_age <= unsigned(q_age);
            if unsigned(rnd(7 downto 0)) <= unsigned(registers_in(3)(9 downto 2)) then hit <= '1'; else hit <= '0'; end if;
            if rnd(15 downto 13) = "000" then rare <= '1'; else rare <= '0'; end if;
            c_luma <= q_luma;
            sum := ('0' & triangle(wave1)) + ('0' & triangle(wave2));
            height <= resize(sum - shift_right(sum, 2), 8);
          when 5 =>
            if dx > (dy(5 downto 0) & '0') and v(2 downto 0) /= 7 then g_ring <= v(3) & "0001" & std_logic_vector(v(2 downto 0) + 1);
            else g_ring <= v(3) & std_logic_vector(resize(v(2 downto 0), 7) + 1); end if;
            if (shape(0) and w(4)) = '1' or w(3) = '1' then g_weave <= x"00";
            else g_weave <= "0010" & std_logic_vector(w(2 downto 1) & w(5) & w(0)); end if;
            above <= signed("00" & height) - signed("00" & (to_unsigned(24, 5) - y) & "000");
          when 7 => nb <= q_cur;
            if x = 0 and y = 24 then text_line <= rnd(7 downto 0); end if;
          when 8 =>
            if (y(3 downto 0) xor t(5 downto 2)) < (shape & "11") then
              g_drift <= "00010" & std_logic_vector(y(2 downto 0) + t(2 downto 0));
            else g_drift <= x"00"; end if;

            -- Circuit: a cell always meets the lines arriving from above and from the left; now and
            -- then it chooses new ways out
            turn := rnd(8) and rnd(10);
            case shape is
              when "00" => e := rnd(9); s := rnd(11);
              when "01" => e := rnd(9) or rnd(12); s := rnd(11) or rnd(8);
              when "10" => e := opens(left_new, EAST) xor turn; s := opens(nb, SOUTH) xor (rnd(9) and rnd(11));
              when others => e := rnd(9); s := not rnd(9);
            end case;
            if (hit and rare) = '0' then e := opens(c_cur, EAST); s := opens(c_cur, SOUTH); end if;
            if x = 79 then e := '0'; end if;
            if y = 24 then s := '0'; end if;
            g_circuit <= c_cur;
            if (hit and rare) = '1' or c_cur(6 downto 4) = C_LINES
              or (x /= 0 and opens(left_new, EAST) = '1') or (y /= 0 and opens(nb, SOUTH) = '1') then
              g_circuit <= (c_cur(7) and not (hit and rare)) & C_LINES & "00" & e & '0';
              g_circuit(SOUTH) <= s;
              if y /= 0 then g_circuit(NORTH) <= opens(nb, SOUTH); end if;
              if x /= 0 then g_circuit(WEST) <= opens(left_new, EAST); end if;
            end if;

            -- Swell: bars of eighths at the surface, thinner textures with depth
            if above <= 0 then g_swell <= x"00";
            elsif above < 8 then g_swell <= "00000" & std_logic_vector(above(2 downto 0));
            elsif above < 24 then g_swell <= x"08";
            elsif above < 56 then g_swell <= x"40";
            elsif above < 104 then g_swell <= "00010" & std_logic_vector(wave1(4 downto 2));
            else g_swell <= x"10"; end if;

            -- Plume: glyphs leave a vent at the bottom centre, and thin out as they travel
            if y = 24 and x >= 38 and x < 42 then g_plume <= t(4) & "1000" & std_logic_vector(t(3 downto 1));
            elsif (rare and not hit) = '1' then g_plume <= x"00";
            elsif x >= 40 and (side = '1' or y = 24) then g_plume <= left_old;
            else g_plume <= nb; end if;

            g_mirror <= std_logic_vector(to_unsigned(C_TONE(to_integer(shape & unsigned(c_luma))), 8));
          when 9 =>
            if x /= 79 then g_drift <= nb; end if;
            -- Listing: lines scroll up; each new one has its own indent, length and, rarely, reverse
            if y /= 24 then g_list <= nb;
            elsif x < unsigned(text_line(1 downto 0)) & "00" or x > unsigned(text_line(6 downto 2)) & "11" or hit = '0'
              or rare = '1' then g_list <= (text_line(7) and text_line(4) and text_line(2)) & "0000000";
            else
              g_list <= (text_line(7) and text_line(4) and text_line(2)) & "010" & rnd(11 downto 8);
              case shape is
                when "00" => null;
                when "01" => g_list(5 downto 4) <= "11";
                when "10" => g_list(6 downto 4) <= "000";
                when others => g_list(6 downto 4) <= C_LINES;
              end case;
            end if;
            gate <= step and (not registers_in(6)(3) or c_luma(3));
            inv <= strike and (x(4) xor seed(0)) and (y(3) xor seed(1)) and (x(3) or seed(2));
          when 10 =>
            g_new <= c_cur;
            if gate = '1' then
              case to_integer(piece) is
                when RINGS => if hit = '1' then g_new <= g_ring; end if;
                when WEAVE => if hit = '1' then g_new <= g_weave; end if;
                when DRIFT => g_new <= g_drift;
                when CIRCUIT => g_new <= g_circuit;
                when SWELL => if hit = '1' then g_new <= g_swell; end if;
                when PLUME => g_new <= g_plume;
                when LISTING => g_new <= g_list;
                when others => if hit = '1' then g_new <= g_mirror; end if;
              end case;
            end if;
          when 11 =>
            w_addr <= n; we <= '1'; left_old <= c_cur;
            final := (g_new(7) xor inv) & g_new(6 downto 0);
            if registers_in(6)(4) = '1' then final := x"00"; end if;
            left_new <= final; w_cur <= final;
            if final /= c_cur then
              w_prev <= c_cur; w_age <= x"0";
            else
              w_prev <= c_prev;
              if age_en = '1' and c_age /= 15 then w_age <= std_logic_vector(c_age + 1); else w_age <= std_logic_vector(c_age); end if;
            end if;
          when 12 =>
            n <= n + 1;
            if x = 79 then x <= (others => '0'); y <= y + 1; if y = 24 then busy <= '0'; end if;
            else x <= x + 1; end if;
          when others => null;
        end case;
      end if;
    end if;
  end process;
end architecture;
