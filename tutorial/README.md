# HaDes-V tutorial: start here

This folder turns the finished HaDes-V CPU in `rtl/` into a course you can work through
yourself. You rebuild every module of the 5-stage RV32I pipeline, but first you answer the
engineering decisions behind it.

| File | What it is |
|---|---|
| [WORKBOOK.md](WORKBOOK.md) | Exercises 0–8 + final project, 47 decision questions with answer slots |
| [ANSWER_KEY.md](ANSWER_KEY.md) | Model answers, with the evidence (tests, traces, reports) behind them |
| `skeleton/rtl/*.sv` | The eight exercise modules with ports, structure and `TODO(Ex…, Q…)` markers |
| `start_tutorial.sh` | Puts the skeletons into `rtl/` (keeps the solution safe, see below) |
| `restore_solution.sh` | Brings the reference solution back (all modules, or just one) |
| `check.sh <n>` | Runs the tests that belong to exercise *n* |

## 1. Toolchain (once)

Everything runs in WSL (Ubuntu 24.04). This PC is already set up. On a new machine, run the
setup script as root inside WSL (it takes about 10 minutes):

```powershell
wsl -d Ubuntu-24.04 -u root -- bash /mnt/c/Users/lamti/VHDL_FPGA/HadesV_chipdesign_project/scripts/setup_toolchain_wsl.sh
```

It installs **Verilator 5.006** into `/opt/verilator-5.006`. That is the exact version that
built the golden-reference libraries in `ref/` (workbook Q0.1), so don't use the
distribution's 5.020. It also installs Ubuntu's RISC-V GCC with RV32I wrappers in
`/opt/riscv32i/bin`, where the Makefile looks for them.

From Windows PowerShell, every command below can be run through the wrapper:

```powershell
.\scripts\hades.ps1 make test/asm/ops
```

## 2. Workflow

```powershell
git switch -c my-attempt
```

```powershell
.\scripts\hades.ps1 tutorial/start_tutorial.sh
```

`start_tutorial.sh` first copies the solution to `tutorial/solution_snapshot/rtl/`
(git-ignored), then replaces the eight exercise files in `rtl/` with the skeletons. Every
skeleton still instantiates its golden reference (`ref_… golden(.*)`), so **the whole CPU
keeps working** while you replace one piece at a time. This is the "jigsaw" idea of HaDes-V.

For each exercise:

1. Read its section in `WORKBOOK.md` and **answer the questions first** (edit the file).
2. Fill in the `TODO` markers of the skeleton and delete the `golden` line.
3. Run its checks, for example:

   ```powershell
   .\scripts\hades.ps1 tutorial/check.sh 2
   ```

4. Compare with `ANSWER_KEY.md` and with the solution:

   ```powershell
   git diff --no-index tutorial/solution_snapshot/rtl/fetch_stage.sv rtl/fetch_stage.sv
   ```

Stuck? Restore just that module and keep going:

```powershell
.\scripts\hades.ps1 tutorial/restore_solution.sh fetch_stage
```

## 3. What the checks do

| Check | Meaning |
|---|---|
| `test/asm/{ops,forwarding,trap}` | Official self-checking programs. The first check fails on purpose, so success reads `All tests passed! (# Errors: 1 = initial test)` |
| `test/sv/diff_<module>` | Your module and the golden reference get the same random, protocol-correct stimulus for 100 000–300 000 cycles. Every meaningful output is compared every cycle |
| `test/sv/probe_*` | Directed tests: counter semantics, and two cases where the **ISA** is the judge, not the reference (Q5.3, Q7.6). While a skeleton still contains the golden model, these two fail on purpose |
| `diff_cpu:<program>` | Two complete MCUs, one with your `cpu`, one with `ref_cpu`, run the same program. Both buses are compared every cycle. Add `+trace_start=<cycle>` to see a cycle trace (workbook Q7.1) |
| `bootloader_upload` | The bootloader runs on your CPU, receives a C program as Intel HEX over the UART, and the program must pass its self-test |

Logs are in `build/logs/`. Waveforms: every run writes an `.fst` file next to it.
`make show` prints the GTKWave command for the last assembly or C test.

## 4. Grading yourself

The official lab awards 3 / 8 / 6 / 6 / 10 / 10 / 16 / 6 points for Exercises 1–8, plus 10 for
the final project. A fair self-assessment per exercise: all its checks pass (60 %), workbook
answers that match the answer key in substance (30 %), and code that follows Appendix B of
the Instruction Guide with zero Verilator `-Wall` warnings (10 %):

```powershell
.\scripts\hades.ps1 /opt/verilator-5.006/bin/verilator --lint-only -f sim/files.txt --timing -Wall --top-module top sim/top.sv
```
