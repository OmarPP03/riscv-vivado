#!/usr/bin/env bash
set -e
mkdir -p build
FLAGS="--std=08"
ghdl -a $FLAGS src/rv_pkg.vhd src/alu.vhd src/reg_file.vhd src/imm_gen.vhd src/control_unit.vhd \
               src/comparator.vhd src/i_mem.vhd src/d_mem.vhd src/state_machine.vhd src/fp_unit.vhd \
               src/fpu.vhd src/cpu.vhd src/cpu_pipeline.vhd tb/tb_cpu_pipeline.vhd 
ghdl -e $FLAGS tb_cpu_pipeline
ghdl -r $FLAGS tb_cpu_pipeline --ieee-asserts=disable-at-0 --wave=build/tb_cpu_pipeline.ghw
