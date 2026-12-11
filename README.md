# RV32IF — a pipelined RISC-V processor with a hand-designed FPU

Course project for **Advanced Logic Design**, University of Trento.

A RISC-V processor written in VHDL-2008 for the **Digilent Nexys4 DDR** board (Artix-7 `xc7a100tcsg324-1`):

- the full **RV32I** base integer ISA;
- a **single-precision floating-point subset of the F extension**, designed by hand (no Vivado IP);
- a **5-stage pipeline** with forwarding and hazard detection;
- a **multi-cycle FPU** with **in-order issue and out-of-order completion**: independent instructions keep flowing while a floating-point operation is running.

---

## Status

| Version | Description | Clock | Status |
|---|---|---|---|
| v1.1 | Multi-cycle CPU, RV32I | 117.6 MHz | 
| v2.2 | 5-stage pipeline, RV32I | 105.3 MHz |
| **v3.1** | **Pipeline + FP subset + out-of-order completion** | **105.3 MHz** | 
| v4 | Memory-mapped peripherals (LEDs, 7-segment, switches, UART) + board top level | — | in progress |

---

## Supported instructions

**RV32I:** `LUI AUIPC JAL JALR`, all branches, `LB LH LW LBU LHU SB SH SW`, all ALU immediate and register operations.
System instructions (`ECALL`, `EBREAK`, `FENCE`, CSRs) are not implemented.

**Floating point (single precision):**

| Group | Instructions | Where | Latency |
|---|---|---|---|
| Load / store | `FLW FSW` | integer pipeline (address adder, data memory) | as `LW` / `SW` |
| Moves | `FMV.X.W FMV.W.X` | integer ALU (`rs1 + x0`) | 1 |
| Sign injection | `FSGNJ.S FSGNJN.S FSGNJX.S` | short FP unit in EX | 1 |
| Comparisons | `FEQ.S FLT.S FLE.S` | short FP unit in EX | 1 |
| Min / max | `FMIN.S FMAX.S` | short FP unit in EX | 1 |
| Add / subtract | `FADD.S FSUB.S` | FPU | 5 |
| Multiply | `FMUL.S` | FPU (2 × DSP48E1) | 4 |
| Int → float | `FCVT.S.W FCVT.S.WU` | FPU | 3 |
| Float → int | `FCVT.W.S FCVT.WU.S` | FPU | 2 |

IEEE 754 behaviour: subnormal inputs and outputs, ±0, ±∞, canonical NaN (`0x7FC00000`), overflow to ∞, RISC-V `FMIN`/`FMAX` rules (−0 < +0, NaN operand ignored), RISC-V saturation for float → int conversions.

**Limitations (documented design choices):**
- Rounding: round-to-nearest-even everywhere; `FCVT.W(U).S` also supports round-towards-zero (`rm = 001`, used by C casts). Other rounding modes fall back to RNE.
- No `fcsr` / `fflags` (exception flags are not recorded; results are still correct).
- No `FDIV`, `FSQRT`, fused multiply-add, `FCLASS` (not in the approved subset).

---

## Microarchitecture

### Pipeline (`cpu_pipeline.vhd`)

```
 IF ──► ID ──► EX ──► MEM ──► WB
              │
              └──► FPU (multi-cycle, runs beside the pipeline) ──► register file write port
```

| Stage | Work |
|---|---|
| IF | PC, instruction BRAM (its output register is the IF/ID instruction register) |
| ID | decode, integer and FP register files (LUTRAM, write-first bypass), immediate, load-use and FPU hazard detection |
| EX | forwarding, ALU, branch comparator, short FP unit, FPU dispatch |
| MEM | data BRAM (byte / half / word, little endian) |
| WB | load extraction, register file write (shared with the FPU) |

- Pipeline registers are VHDL records (`if_to_id`, `id_to_ex`, `ex_to_mem`, `mem_to_wb`) with a `valid` bit; bubbles and flushes clear `valid`.
- A register is identified by *(file, index)*: forwarding and stalls compare both, so `x5` and `f5` are different registers, and `f0` is a real register (only `x0` is hard-wired to zero) — see `reg_match` in `rv_pkg.vhd`.
- **Forwarding** from MEM and WB to both EX operands, the branch comparator and the store data.
- **Load-use:** 2-cycle stall (load data is not forwarded from WB, which removes the data memory from the critical path).
- **Branches / jumps:** resolved in EX, 2-cycle flush; a taken branch has priority over a stall.

### FPU and out-of-order completion

Long FP operations are **dispatched** to the FPU when they reach EX and leave the pipeline as a bubble; following independent instructions continue and may complete first.

- **Single-entry scoreboard:** the destination of the pending FP operation (in EX about to dispatch, or running in the FPU). An instruction in ID stalls on **RAW**, **WAW**, a second long FP operation (**structural**) or the final halt. No forwarding from the FPU is needed: the dependent instruction reads the value through the register file bypass in the write cycle.
- **Write-back arbitration:** the FPU writes only when the integer WB stage is not writing; otherwise it holds its result (`done`) until acknowledged (`ack`).
- **Precise state:** safe without a reorder buffer because there are no traps and an already dispatched FP operation can never be flushed.

FPU state machine:

| Operation | States |
|---|---|
| FADD / FSUB | `SWAP` → `ALIGN` → `ADD` → `NORM` → `ROUND` |
| FMUL | `MUL1` (unpack, pre-normalize subnormals) → `MUL2` (24×24 product on DSP) → `NORM` → `ROUND` |
| FCVT.S.W(U) | `ITOF` → `NORM` → `ROUND` |
| FCVT.W(U).S | `FTOI1` → `FTOI2` |

All paths share a 28-bit internal mantissa format (carry, hidden bit, 23 fraction bits, guard, round, sticky) and the same normalization and rounding stages. Operand registers load only on `start`, so the FPU is idle during integer code.

### Multi-cycle baseline (`cpu.vhd`)

Four phases (FETCH, DECODE, EXECUTE, MEMW) driven by `state_machine.vhd`, same components as the pipeline. Integer only.

---

## Repository layout

```
src/
  rv_pkg.vhd           types, pipeline records, reg_match()
  alu.vhd              integer ALU
  reg_file.vhd         register file (generic ZERO_REG: x0 hard-wired or f0 real)
  imm_gen.vhd          immediate generator
  control_unit.vhd     decoder (RV32I + F subset)
  comparator.vhd       branch condition
  i_mem.vhd            instruction BRAM, initialised from a .mem file
  d_mem.vhd            data BRAM, byte/half/word access
  fp_unit.vhd          short FP unit (sign injection, compare, min/max)
  fpu.vhd              multi-cycle FPU (add/sub, mul, conversions)
  cpu_pipeline.vhd     pipelined CPU (top of the current design)
  state_machine.vhd    multi-cycle control
  cpu.vhd              multi-cycle CPU (baseline)
tb/
  tb_*.vhd             unit testbenches and CPU testbenches
  *.mem                test programs (one 32-bit hex word per line)
  *_vectors.txt        FPU reference vectors
```

---

## Simulation

Requirements: **GHDL** (VHDL-2008) and **GTKWave**.

Analyze the package first, then the components, then the CPU and the testbench, all with `--std=08`:

```bash
ghdl -a --std=08 src/rv_pkg.vhd src/alu.vhd src/reg_file.vhd ... src/fpu.vhd src/cpu_pipeline.vhd
ghdl -a --std=08 tb/tb_cpu_pipeline.vhd
ghdl -e --std=08 tb_cpu_pipeline
ghdl -r --std=08 tb_cpu_pipeline --ieee-asserts=disable-at-0 --wave=build/tb_cpu_pipeline.ghw
```

Whenever `rv_pkg.vhd` changes, every file that uses it must be re-analyzed (or use `ghdl -i` + `ghdl -m` to let GHDL resolve the order).

The CPU testbench selects the program and its checks with one constant (`TEST`), keeps a shadow copy of both register files from the write-back debug port, counts retired instructions (`dbg_finish` + `dbg_fpu_wb`) and reports cycles and CPI.

FPU vector testbench:

```bash
ghdl -r --std=08 tb_fpu_vectors --ieee-asserts=disable-at-0 -gVEC_FILE=tb/fadd_vectors.txt
```

---

## Verification

Expected results come from Python reference models (an assembler / instruction-set simulator, a cycle-accurate pipeline model including the FPU scoreboard, and numpy `float32` for IEEE arithmetic). Both register values and **exact cycle counts** are checked.

**CPU programs (`tb_cpu_pipeline`)**

| Program | What it covers | Instr. | Cycles |
|---|---|---|---|
| `simple_sum` | loop, branch, load/store | 36 | 58 |
| `simple_sum_nops` | same with NOPs | 59 | 81 |
| `full_test` | every RV32I instruction | 62 | 82 |
| `iaxpy` | course benchmark (1000 iterations) | 6003 | 10005 |
| `fwd_test` | forwarding from MEM/WB, x0, store data, branch operands | 28 | 35 |
| `loaduse_test` | load-use stalls, all load sizes | 23 | 40 |
| `stall_flush_test` | stall and taken branch in the same cycle | — | 14 |
| `fp_move_test` | FLW/FSW/FMV, cross-file forwarding, x5 vs f5, f0 | 31 | 41 |
| `fp_short_test` | sign injection, compare, min/max, NaN, ±0, FP result into a branch | 34 | 42 |
| `ooo_test` | out-of-order completion: overtaking, RAW, WAW, structural, write-back conflict, FCVT with RTZ, halt | 32 | 73 |

**FPU (`tb_fpu_vectors`)** — 13,501 vectors, 0 errors

| File | Operations | Vectors |
|---|---|---|
| `fadd_vectors.txt` | FADD, FSUB | 5,025 |
| `fmul_vectors.txt` | FMUL | 5,020 |
| `fcvt_vectors.txt` | all four FCVT, RNE and RTZ | 3,456 |

Directed cases (ties to even, cancellation, subnormals, overflow, ±0, ±∞, NaN, conversion limits) plus random vectors.

**Short FP unit (`tb_fp_unit`)** — 46 vectors, 0 errors. Unit testbenches also exist for the ALU, register file, immediate generator, control unit, comparator and memories.

---

## Implementation results

Vivado 2022.2, out-of-context, post-placement / post-route, Artix-7 `xc7a100tcsg324-1`, vectorless power.

| | Multi-cycle v1.1 | Pipeline v2.2 | **Pipeline + FPU v3.1** |
|---|---|---|---|
| Clock | 117.6 MHz | 105.3 MHz | **105.3 MHz** (WNS +0.082 ns @ 9.5 ns) |
| LUTs | 838 | 994 | **2,631** |
| Flip-flops | 178 | 416 | **800** |
| DSP48E1 | 0 | 0 | **2** |
| RAMB36 | 5 | 5 | **5** |
| Total power | 0.107 W | 0.123 W | **0.149 W** |
| `iaxpy` CPI | 4.00 | 1.67 | 1.67 |
| `iaxpy` time | 204 µs | 95 µs | 95 µs |
| Throughput | 29.4 MIPS | 63.2 MIPS | 63.2 MIPS |

The FPU was added **without lowering the clock frequency**. Timing closure for the FPU required splitting FADD alignment into two states (`SWAP`, `ALIGN`) and computing the FMUL denormalization shift one cycle earlier. The power estimate is vectorless and overestimates the FPU, which is idle during integer code.

**Timing history of the pipeline**

| Version | Change | Result |
|---|---|---|
| v2.0 | 1-cycle load-use stall, load data forwarded from WB | ~85 MHz |
| v2.1 | 2-cycle load-use stall, data memory off the critical path | ~111 MHz (not met at 8.5 ns) |
| v2.2 | `id_ex` data fields loaded unconditionally; stall independent of branch decision | 105.3 MHz met |
| v3.0 | + FPU | ~86 MHz (FADD alignment critical) |
| v3.1 | FADD alignment split, FMUL denormalization shift registered | **105.3 MHz met** |

---

## Roadmap

- [x] RV32I multi-cycle baseline
- [x] 5-stage pipeline with forwarding and hazard detection
- [x] FP register file and FP load/store/move
- [x] Short FP operations (sign injection, compare, min/max)
- [x] Multi-cycle FPU (FADD, FSUB, FMUL, FCVT) verified against IEEE reference vectors
- [x] In-order issue, out-of-order completion
- [x] Timing closure at 105 MHz with the FPU
- [ ] Memory-mapped I/O: LEDs, 8-digit 7-segment display, switches, buttons, UART TX
- [ ] `top_nexys.vhd` + board constraints, self-checking test programs reporting PASS/FAIL
- [ ] Board demo on the Nexys4 DDR
- [ ] Possible improvements: forwarding selects computed in ID (~+15% clock), shared FPU registers (area), real activity-based power estimate (SAIF)

**Planned memory map** (top of the address space, reachable with a negative offset from `x0`):

| Address | Peripheral | Access |
|---|---|---|
| `0xFFFFFF00` | LEDs | W |
| `0xFFFFFF04` | switches | R |
| `0xFFFFFF08` | 7-segment display (32-bit value, hex) | W |
| `0xFFFFFF0C` | UART TX data | W |
| `0xFFFFFF10` | UART status (busy) | R |
| `0xFFFFFF14` | push buttons | R |

---

## References

- *The RISC-V Instruction Set Manual, Volume I: Unprivileged ISA* — RV32I and "F" extension, instruction encodings.
- IEEE Std 754-2019, *Standard for Floating-Point Arithmetic*.
- Digilent, *Nexys4 DDR Reference Manual* and master XDC.
- D. A. Patterson, J. L. Hennessy, *Computer Organization and Design, RISC-V Edition*.
- The courses material.
