#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
# SDK=/path/to/videomancer-sdk sim/build.sh   (needs yosys+ghdl from the OSS CAD Suite, and verilator)
set -e; cd "$(dirname "$0")"; : "${SDK:?set SDK to a videomancer-sdk checkout}"
F=$SDK/fpga; P=../programs/anarkiwi/monogreen; mkdir -p build
yosys -q -m ghdl -p "ghdl --std=08 $F/common/rtl/video_timing/video_timing_pkg.vhd $F/common/rtl/video_stream/video_stream_pkg.vhd $F/common/rtl/video_sync/video_sync_pkg.vhd $F/core/rtl/core_pkg.vhd $F/core/yuv444_30b/rtl/core_select_pkg.vhd $F/core/rtl/program_top.vhd $P/monogreen_rom_pkg.vhd $P/monogreen.vhd top.vhd -e simtop; proc; flatten; memory -nomap; opt -fast; write_verilog -noattr build/d.v" >build/yosys.log 2>&1 || { tail -20 build/yosys.log; exit 1; }
verilator --cc --exe --build -O3 -Wno-fatal -Wno-lint -Wno-style --x-assign fast --x-initial fast --top-module simtop --Mdir build/obj build/d.v h.cpp -CFLAGS "-O3 -march=native" >build/verilator.log 2>&1 || { tail -20 build/verilator.log; exit 1; }
