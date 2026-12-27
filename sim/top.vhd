-- SPDX-License-Identifier: GPL-3.0-only
library ieee; use ieee.std_logic_1164.all;
library work; use work.core_pkg.all; use work.video_stream_pkg.all;
entity simtop is port (clk : in std_logic; r0,r1,r2,r3,r4,r5,r6,r7,r8 : in std_logic_vector(9 downto 0);
 yi : in std_logic_vector(9 downto 0); av,hs,vs : in std_logic; yo,uo,vo : out std_logic_vector(9 downto 0); avo,hso,vso : out std_logic); end;
architecture a of simtop is signal r : t_spi_ram := (others=>(others=>'0')); signal i,o : t_video_stream_yuv444_30b; begin
 r(0)<=r0; r(1)<=r1; r(2)<=r2; r(3)<=r3; r(4)<=r4; r(5)<=r5; r(6)<=r6; r(7)<=r7; r(8)<=r8;
 i.y<=yi; i.u<="1000000000"; i.v<="1000000000"; i.avid<=av; i.hsync_n<=hs; i.vsync_n<=vs; i.field_n<='1';
 dut: entity work.program_top port map(clk=>clk, registers_in=>r, data_in=>i, data_out=>o);
 yo<=o.y; uo<=o.u; vo<=o.v; avo<=o.avid; hso<=o.hsync_n; vso<=o.vsync_n; end;
