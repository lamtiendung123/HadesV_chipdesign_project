# HadesV_chipdesign_project
This is the Chip design project for Hades_V competition

A complete, verified implementation of the **HaDes-V** processor for the
[HaDes-V Community Challenge](https://community.riscv.org/events/details/risc-v-international-risc-v-academy-presents-community-challenge-with-hades-v/)
by RISC-V International and Graz University of Technology (2026): a 5-stage pipelined
**RV32I + Zicsr** microcontroller in **SystemVerilog**, with interrupts, exceptions, CSRs and a
Wishbone bus, synthesised for the Digilent **Basys3** (Artix-7).

It is built on the official template [tscheipel/HaDes-V](https://github.com/tscheipel/HaDes-V)
and its [Instruction Guide](https://doi.org/10.3217/nytm4-grv34). The template's Makefile,
peripherals, simulation and synthesis files are unchanged. The exercise modules in `rtl/` are
implemented, and a verification suite and a tutorial are added.

## Status

| Exercise | Module | Status | Evidence |
|---|---|---|---|
| 1 (3 pts) | `rtl/cpu.sv` | done | all programs, `diff_cpu` (0 bus mismatches vs `ref_cpu`) |
| 2 (8 pts) | `rtl/fetch_stage.sv` | done | `diff_fetch_stage` 100 000 cycles |
| 3 (6 pts) | `rtl/decode_stage.sv`, `rtl/register_file.sv` | done | `test_example`, `diff_register_file`, `diff_decode_stage` |
| 4 (6 pts) | `rtl/instruction_decoder.sv` | done | `diff_instruction_decoder` 249 152 words |
| 5 (10 pts) | `rtl/execute_stage.sv` | done | `diff_execute_stage`, `probe_execute_jalr` |
| 6 (10 pts) | `rtl/memory_stage.sv` | done | `diff_memory_stage` |
| 7 (16 pts) | `rtl/writeback_stage.sv` | done | `diff_writeback_stage`, 2 probes, `trap.s`, `ops.s` |
| 8 (6 pts) | synthesis + firmware | done | Basys3 bitstream, timing met, `bootloader_upload` |
| Bronze (Ex. 1–3) / Silver (simulation transfer) | | covered | see above |

Not tested on real hardware (no Basys3 at hand); everything above is simulation and Vivado
implementation results.

## Results

**Verification: 20 of 20 pass** (`test/run_all.sh`, about 1 minute):

- the official assembly tests `ops`, `forwarding`, `trap`, and a 36-check C firmware self-test
  (`test/c/firmware_selftest.c`: libgcc arithmetic, byte lanes, recursion, jump tables,
  CRC-32, sorting, CSRs, every trap cause, timer and external interrupts)
- a differential testbench per module: the module and its **golden reference** from `ref/`
  receive the same random, protocol-correct stimulus and every meaningful output is compared
  every cycle (100 000–300 000 cycles each)
- `diff_cpu`: two complete MCUs (this CPU and `ref_cpu`) run each program side by side, with
  both buses compared every cycle: **cycle-exact** with the reference
- `bootloader_upload`: the bootloader runs on this CPU, receives `firmware_selftest` as Intel
  HEX over the UART (16 852 characters), programs the RAM and starts it, and the program
  passes all checks
- Verilator `-Wall`: 0 warnings in the whole design

**Synthesis** (Vivado 2025.2, `xc7a35tcpg236-1`, 50 MHz): timing met (WNS +0.345 ns,
WHS +0.031 ns), 4 463 LUTs (21 %), 2 633 flip-flops, 46 BRAM tiles, 0 warnings in
`vivado.log`. The critical path is Writeback trap decision → memory request gating → RAM
write enable, a half-cycle path because the RAM runs on the falling edge.

## Two places where the golden reference departs from the RISC-V ISA

The differential tests match the reference everywhere except two cases, where this design
follows the ratified ISA. Both are documented by directed tests:

| Case | RISC-V ISA (this design) | Reference | Test |
|---|---|---|---|
| `jalr` with odd `rs1 + imm` | clear bit 0, jump | raises FETCH_MISALIGNED | `test/sv/probe_execute_jalr.sv` |
| `csrrwi rd, csr, 0` (`rd ≠ x0`) | `rd` ← old CSR value | `rd` ← 0 | `test/sv/probe_writeback_csr.sv` |

Compiled code never produces either case.

## Quick start (Windows)

One-time toolchain setup in WSL Ubuntu 24.04 (already done on this PC): Verilator 5.006
(the version the reference libraries were built with) and an RV32I GCC.

```powershell
wsl -d Ubuntu-24.04 -u root -- bash /mnt/c/Users/lamti/VHDL_FPGA/HadesV_chipdesign_project/scripts/setup_toolchain_wsl.sh
```

Run everything:

```powershell
.\scripts\hades.ps1 test/run_all.sh
```

Single tests, with the template's own Makefile:

```powershell
.\scripts\hades.ps1 make test/asm/ops
```

```powershell
.\scripts\hades.ps1 make test/sv/diff_execute_stage
```

```powershell
.\scripts\hades.ps1 test/run_diff_cpu.sh test/asm/trap
```

Inside Linux/WSL, use the same commands without the wrapper, with
`VERILATOR=/opt/verilator-5.006/bin/verilator` set.

## Synthesis (Exercise 8)

```powershell
.\scripts\synthesize.ps1
```

This builds the bootloader (`build/test/c/bootloader/init.mem`, the RAM contents of the
bitstream) and runs the official `synth/synth.tcl` with Windows Vivado. Output:
`build/synth/hades-v.bit` (and `.bin` for the SPI flash), reports in `build/synth/reports/`.

On the board, program the bitstream with the Vivado Hardware Manager, open the USB-UART at
115 200 baud, and send a program's `build/test/c/<name>/out.hex`. The bootloader answers
`INFO: Programmed device successfully!` and starts it (§3.6, §3.7 of the Instruction Guide).

## Repository layout

| Path | Origin | Content |
|---|---|---|
| `defines/ lib/ ref/ sim/ std/ synth/ saves/ Makefile` | template (unchanged) | packages, peripherals, golden references, flows |
| `rtl/` | **implemented** | the eight exercise modules (+ unchanged `mcu.sv`) |
| `test/asm/`, `test/c/bootloader.c`, `test/c/basys3_demo.c` | template | official programs |
| `test/c/firmware_selftest.c` | added | C firmware self-test |
| `test/sv/` | added | differential tests, directed probes, co-simulation, bootloader upload |
| `test/run_*.sh` | added | suite runner, co-simulation, upload test |
| `scripts/` | added | WSL toolchain setup, PowerShell wrappers |
| `tutorial/` | added | workbook, answer key, skeletons, helper scripts |

## Tutorial

[tutorial/README.md](tutorial/README.md) turns this project into a course. You re-implement
every module from skeletons, after answering **47 engineering-decision questions**
([WORKBOOK.md](tutorial/WORKBOOK.md)). Many of them are built on real evidence from this
implementation (traces, failed tests, timing reports), and model answers are in
[ANSWER_KEY.md](tutorial/ANSWER_KEY.md).

## Credits and licenses

- HaDes-V template, golden references and Instruction Guide: Tobias Scheipel, David Beikircher
  and Florian Riedl, Embedded Architectures & Systems Group, TU Graz. Software under the MIT
  License ([LICENSE-HaDes-V](LICENSE-HaDes-V)), guide under CC BY 4.0.
- Implementation, tests and tutorial in this repository: MIT License ([LICENSE](LICENSE)).
