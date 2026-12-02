# HaDes-V Workbook: build the CPU yourself, one decision at a time

This workbook turns the HaDes-V challenge into a guided exercise. For every exercise you will:

1. **Decide.** Answer the engineering-decision questions *before* you write RTL. Write your
   answer and your reasoning in the `> Your decision:` / `> Why:` lines (edit this file).
2. **Build.** Fill in the `TODO(Ex…)` markers of the skeleton in `rtl/`. The markers name
   the question that decides them, e.g. `TODO(Ex2, Q2.2)`.
3. **Prove.** Run `tutorial/check.sh <exercise>`. The differential tests compare your module
   with the golden reference cycle by cycle, so "it passes my test" is not the bar. The bar is
   *"it behaves like the reference in 200 000 random cycles"*.
4. **Compare.** Only then open [ANSWER_KEY.md](ANSWER_KEY.md) and the reference solution in
   `tutorial/solution_snapshot/rtl/` (written by `start_tutorial.sh`).

Setup and the commands are in [README.md](README.md). Section numbers like §5.1 refer to
the official *HaDes-V Instruction Guide* (TU Graz, CC BY 4.0,
<https://doi.org/10.3217/nytm4-grv34>).

Question types: 🔀 design choice (pick and defend) · 🔍 predict / explain behaviour ·
🐞 debug real evidence from this project · ⏱ timing and hardware cost.

---

## Exercise 0: Getting ready (toolchain)

Already done on this PC (Verilator 5.006 in `/opt/verilator-5.006`, RV32I GCC wrappers in
`/opt/riscv32i/bin`). The questions are about *why* the setup looks like this.

**Q0.1** 🔍 The golden references in `ref/*.so` are Verilator `--protect-lib` libraries.
`strings ref/libref_cpu_inner.so | grep 2023` prints `5.006 2023-01-22`. Ubuntu 24.04 ships
Verilator 5.020, which also compiles the wrapper `.sv` files without complaint. Why was
Verilator 5.006 built from source anyway? What could go wrong at *run time* with 5.020?
*(Hint: what does the `.so` contain besides the model, and which copy of a symbol wins when
the executable and a shared library both define it?)*

> Your decision:
>
> Why:

**Q0.2** 🔍 The Makefile calls `riscv32-unknown-elf-gcc` without any `-march`. Our wrapper
adds `-march=rv32i_zicsr_zifencei -mabi=ilp32`. (a) Which source files would fail to
assemble without `_zicsr` and `_zifencei`, and why did older toolchains not need them?
(b) The C programs are linked with `-lgcc`. Why would linking against a `rv32im` libgcc
produce a program that crashes on HaDes-V even though it links fine?

> Your answer:

**Q0.3** 🔍 §3.2 insists on `git config core.autocrlf false`. Name two concrete things in this
repository that break if Windows Git converts line endings to CRLF.

> Your answer:

---

## Exercise 1: CPU top level (`rtl/cpu.sv`, 3 pts, §5, Figure 5.1)

**Goal.** Instantiate the five stages and wire them as in Figure 5.1. The skeleton stages
still contain the golden reference, so after this exercise the CPU must pass all programs.

**Spec digest.**
- Forwards: data and `status_forwards` are **registered** in every stage.
- Backwards: `status_backwards` and `jump_address` are **combinational** through every stage
  (§6.1.2). A later stage's STALL or JUMP takes precedence.
- Forwarding: Execute, Memory and Writeback each send a `forwarding::t` to Decode.

**Q1.1** 🔀 Why must the backwards path be combinational? Assume you register
`status_backwards` in every stage ("it would shorten the critical path"). Describe, cycle by
cycle, what happens to the two wrong-path instructions behind a taken branch in Execute.

> Your decision:
>
> Why:

**Q1.2** ⏱ List the longest combinational chain you create in `cpu.sv`: where does it start,
which stages does it cross, where does it end? (You will meet it again in the timing report,
Q8.1.)

> Your answer:

**Q1.3** 🔀 Fetch and Memory have *separate* Wishbone ports that end in the *same* RAM
(`wishbone_ram` has `port_a` and `port_b`). What would change in the pipeline if there were
only one port? Which pipeline hazard does the second port remove, and what does it cost in
FPGA resources?

> Your decision:
>
> Why:

**Build it.** Follow `TODO(Ex1)` in `rtl/cpu.sv`, then delete the `ref_cpu golden(.*)` line.

**Prove it.** `tutorial/check.sh 1`: the three assembly programs pass, and `diff_cpu`
(your CPU against `ref_cpu`, both buses compared every cycle) shows 0 mismatches.

---

## Exercise 2: Instruction Fetch (`rtl/fetch_stage.sv`, 8 pts, §5.1)

**Goal.** Fetch one word per cycle from the RAM at the PC, keep the PC, obey STALL and JUMP,
and report `FETCH_FAULT` when the bus answers with `err`.

**Q2.1** ⏱ `wishbone_ram` is clocked by `clk_mem = ~clk`, and its header says *"This should
not be replicated in any other module"*. Explain with a timing diagram (rising edge →
falling edge → rising edge) why this gives a *single-cycle* fetch, and what it does to the
timing budget of the address path and the data path.

> Your answer:

**Q2.2** 🔀 On `JUMP` there are two options:
(A) register the jump address into the PC; output a BUBBLE now and fetch the target in the
next cycle.
(B) drive `wb.adr` from `jump_address_backwards_in` in the same cycle to save one bubble.
Which one does §6.1.2 prescribe? What would (B) do to the path from Q1.2?

> Your decision:
>
> Why:

**Q2.3** 🔍 While Decode stalls, Fetch keeps requesting the same word every cycle. Why is
this harmless on the fetch port, but would be a real bug on the data port?

> Your answer:

**Q2.4** 🔍 After `err`, Fetch reports `FETCH_FAULT` with the faulting PC. What should the PC
register do in that cycle? Does it matter? Argue with what Writeback will do next.

> Your answer:

**Build it.** `TODO(Ex2)` markers in `rtl/fetch_stage.sv`.

**Prove it.** `tutorial/check.sh 2` (`diff_fetch_stage`: 100 000 cycles of random
READY/STALL/JUMP and late or faulting RAM answers, compared with `ref_fetch_stage`).

---

## Exercise 3: Decode stage + Register file (`rtl/decode_stage.sv`, `rtl/register_file.sv`, 6 pts, §5.2, §6.2)

**Goal.** Register file with 2 asynchronous read ports and 1 synchronous write port; decode
stage with decoder, register file, forwarding unit and load-use stall.

**Q3.1** 🔍 `test/sv/test_example.sv` writes `x1 = 0xcafebabe` and checks `read_data1`
*at* the rising edge (expects the **old** value) and 1 time unit later (expects the **new**
value). (a) What does that tell you about a write-to-read bypass *inside* the register file?
(b) Who covers the cycle in which an instruction in Decode reads a register that Writeback is
writing right now?

> Your answer:

**Q3.2** 🔀⏱ Clear the 31 registers on reset, or not?
(A) Clear them: 992 flip-flops plus two 32:1 × 32-bit read multiplexers.
(B) No reset: Vivado can map the array to distributed LUT-RAM (a few dozen LUTs).
What does the RISC-V ABI promise about register contents after reset? What does the
golden reference do (find out with `diff_register_file`)? Which do you choose?

> Your decision:
>
> Why:

**Q3.3** 🔍 Forwarding priority is Execute > Memory > Writeback > register file. Write a
three-instruction sequence that gives a **wrong** result if you reverse the priority, and
state the wrong value.

> Your sequence and the wrong value:

**Q3.4** 🔍 Count the bubbles: (a) `lw x5,0(x6)` followed directly by `add x7,x5,x5`, load
from RAM; (b) the same with a load from a peripheral (e.g. the LEDs, registered `ack`);
(c) `csrr x5,mcycle` followed by `addi x6,x5,1`. Explain each number from the `data_valid`
bits of the three forwarding inputs.

> (a)        (b)        (c)
>
> Why:

**Q3.5** 🐞 The first version of this decode stage passed every assembly test, but the
differential test reported:
```
MISMATCH status_backwards_out
  in : status=BUBBLE  ...  back=STALL        (Execute stalls, our input is a bubble)
  dut: back=STALL
  ref: back=READY
```
The reference tells Fetch "READY" although Execute stalls. Is that legal under §6.1.2
(*"…must maintain its current output values, unless it indicates a BUBBLE"*)? Prove that it
neither loses nor duplicates an instruction, and say what it gains.

> Your answer:

**Q3.6** 🔍 Why is matching the *address* not enough, so that the forwarding unit must also
look at `data_valid`? Give one instruction type per stage (Execute, Memory) whose result is
not known yet.

> Your answer:

**Build it.** `register_file.sv` first (`check.sh 3` runs `test_example` and
`diff_register_file`), then `decode_stage.sv`.

**Prove it.** `tutorial/check.sh 3`.

---

## Exercise 4: Instruction decoder (`rtl/instruction_decoder.sv`, 6 pts, §5.2.1, Appendix A)

**Q4.1** 🔍 *"If the source or destination register address is not specified in the
instruction word, the address must be set to 0."* Give a concrete example where *not* doing
this costs a stall cycle for no reason. (Look at the bits [19:15] of a `lui`.)

> Your answer:

**Q4.2** 🔀 CSR legality. (a) `defines/csr.sv` lists `medeleg`, `mideleg` and `mcounteren`,
but the golden decoder treats every access to them as ILLEGAL. Read §3.1.8 and §3.1.11 of the
privileged spec: who is right, and why? (b) When does `csrrs`/`csrrc`/`csrrsi`/`csrrci`
count as a *write* (relevant for read-only CSRs such as `mvendorid`)? (c) Is
`csrr t0, mvendorid` legal? Is `csrw mvendorid, zero`?

> (a)
>
> (b)
>
> (c)

**Q4.3** 🐞 The RISC-V ISA says the `rd`/`rs1` fields of FENCE are reserved and
*"implementations shall ignore these fields"*. The golden decoder still passes them through
(`fence` with `rd=7` decodes with `rd_address = 7`). The reference solution copies that
convention, and the differential test then caught a real bug in its **writeback** stage.
Which bug? What is the general rule that prevents it?

> Your answer:

**Q4.4** 🔀 `casez`, `casex` or an `if`/`else if` chain for the decoding table? Explain the
X-propagation trap of `casex`, and what synthesis builds when the `casez` patterns are
mutually exclusive versus overlapping.

> Your decision:
>
> Why:

**Q4.5** 🔍 For `srai x1, x26, 4` (word `0x404d5093`) the I-immediate field is `0x404`.
Which value should `immediate` carry, and why does Execute not care either way?

> Your answer:

**Prove it.** `tutorial/check.sh 4`. `diff_instruction_decoder` checks every CSR address with
every CSR instruction plus 200 000 random words, and prints a per-op/per-field summary of any
mismatch.

---

## Exercise 5: Execute (`rtl/execute_stage.sv`, 10 pts, §5.3)

**Q5.1** 🔀⏱ Branches are resolved in Execute: a taken branch costs **2** bubbles. Name two
alternatives (one without, one with prediction) and their cost in cycles and in logic. For
a 10-instruction loop with one taken branch per iteration, what is the CPI difference?

> Your decision:
>
> Why:

**Q5.2** 🔍 Why is FETCH_MISALIGNED raised by *Execute* on the jump instruction and not by
*Fetch*? The golden reference still redirects Fetch to the misaligned target. Why is that
harmless?

> Your answer:

**Q5.3** 🐞 `probe_execute_jalr` prints:
```
jalr 00040201 + 00000010: ISA target=00040210 | dut jump=00040210 | ref jump=00040211
        ISA status=VALID | dut status=VALID | ref status=FETCH_MISALIGNED  (reference deviates from the ISA)
```
Quote the sentence of the RISC-V ISA that decides this case. Which behaviour do you
implement, and how do you justify deviating from the golden model in a code review?
Would compiler-generated code ever hit it?

> Your decision:
>
> Why:

**Q5.4** 🔍 Memory stalls in the same cycle in which Execute holds a taken branch. What does
Execute send backwards, and why is the jump not lost?

> Your answer:

**Q5.5** 🔍 Execute forwards `JAL`'s link address (`pc+4`) with `data_valid = !misaligned`.
In which situation could a *consumer* in Decode ever use that forwarded value? *(Trick
question: think about what the jump does to Decode in the same cycle.)*

> Your answer:

**Prove it.** `tutorial/check.sh 5`.

---

## Exercise 6: Memory (`rtl/memory_stage.sv`, 10 pts, §5.4, §6.3)

**Q6.1** 🔀 *"Both reads and writes may have side effects, so they cannot be aborted
safely."* (a) Give two concrete side effects from `lib/wishbone/*.sv`. (b) Your stage drives
`cyc/stb` combinationally from its inputs. Which input must gate the request, and what
happens without the gate when the instruction in Writeback traps? (c) Why can a Writeback
JUMP never arrive *in the middle* of a multi-cycle transfer?

> (a)
>
> (b)
>
> (c)

**Q6.2** 🐞 Why must loads drive a narrow `sel` (e.g. `0100` for `lbu` at offset 2) instead
of `1111`? Find the line in `wishbone_uart.sv` that would make the bootloader lose received
characters if loads always used `1111`.

> Your answer:

**Q6.3** 🔀 Store data: replicate the byte into every lane (`{4{b}}`) or shift it into its
lane (`data << 8*offset`)? Both work with the RAM. Why? Which does the reference use?

> Your decision:
>
> Why:

**Q6.4** ⏱ The loaded value is forwarded *combinationally* from `wb.dat_miso` in the cycle
of `ack`. With the falling-edge RAM, how much of the clock period is left for byte
extraction, the Decode forwarding multiplexer and the Decode output register?

> Your answer:

**Q6.5** 🔀 Misaligned accesses are exceptions here. Sketch what it would take to support
them in hardware, and what the alternative "trap and emulate" costs.

> Your answer:

**Prove it.** `tutorial/check.sh 6` (`diff_memory_stage`: loads and stores of every width,
aligned and misaligned, slaves that answer after 0..3 cycles or with `err`).

---

## Exercise 7: Writeback, CSRs, traps (`rtl/writeback_stage.sv`, 16 pts, §5.5)

**Q7.1** 🐞 **The real bug of this project.** The first version of this stage failed
exactly one check in `ops.s`. `test_irq` asserts `t6 == 5`, i.e. exactly three `addi` after
the store that arms the test peripheral's interrupt counter. The co-simulation trace
(`test/run_diff_cpu.sh test/asm/ops`, then `./top +trace_start=750 +trace_length=8` in
`build/test/sv/diff_cpu`) of the **correct** design looks like this:
```
[751] fetch 00040b74 | data bus: cyc=1 we=1 00480004   <- sw: interrupt counter := 2
[752] fetch 00040b78                                    (sw @40b68 in Writeback)
[753] fetch 00040b7c                                    (addi @40b6c in Writeback)
[754] fetch 00040b80 | irq ext=1                        (addi @40b70 in Writeback)
[755] fetch 00040b84 | irq ext=1                        (addi @40b74 in Writeback -> trap, mepc=40b78)
[756] fetch 00040b8c                                    <- mtvec = test_irq
```
The buggy version fetched `00040b8c` already in cycle **755**: it trapped while
`addi @40b70` was in Writeback, so `mepc = 40b74` and only two `addi` had completed (`t6 = 4`).
The first bus mismatch that `diff_cpu` reported was exactly that fetch address.
(a) What one-line change fixes it? (b) Argue that the fix is not just "matching the
reference" but also better hardware (think about where `timer_interrupt` comes from:
`mtime >= mtimecmp`, two 64-bit registers in the timer peripheral).

> (a)
>
> (b)

**Q7.2** 🔍 An instruction with an exception status reaches Writeback while an enabled
interrupt is pending. Which trap is taken? What is `mepc`? What is `mepc` when only the
interrupt is taken?

> Your answer:

**Q7.3** 🔍 Footnote 16: MRET while an interrupt is pending. Give the values of `mstatus.MIE`,
`mstatus.MPIE`, `mepc`, `mcause` and the jump target at the end of that cycle.

> Your answer:

**Q7.4** 🐞 `probe_writeback_counters` was written to find out what the reference counts.
Predict before you run it: does `minstret` count (a) bubbles, (b) ECALL/exceptions,
(c) FENCE/WFI/MRET, (d) an instruction that gets interrupted, (e) instructions while
`rst` is high? When software writes `minstreth`, does the low half still increment in that
cycle?

> (a)    (b)    (c)    (d)    (e)    minstreth:

**Q7.5** 🔀 The reference resets only `mstatus.MIE` and `mcause`. `mtvec`, `mepc`, `mie`,
`mscratch` and the counters keep their values through a button reset. Is that safe? Quote
what the privileged spec says about hart state after reset. What does skipping the resets
save?

> Your decision:
>
> Why:

**Q7.6** 🐞 `probe_writeback_csr` prints:
```
csrrwi x1, mscratch, 0   ISA=1234  dut=1234  ref=0   (reference deviates from the ISA)
```
What does the ISA say `csrrwi rd, csr, uimm` returns in `rd` when `uimm == 0`? Why is it
*CSRRS/CSRRC* (not CSRRW) whose zero operand suppresses something, and what exactly does it
suppress?

> Your answer:

**Q7.7** 🔍 Why must Writeback never stall? What would a Writeback STALL do to an ongoing
peripheral transfer in Memory?

> Your answer:

**Q7.8** 🔍 FENCE.I is implemented as "jump to next PC". Why does that make the bootloader
(which writes a program into RAM and then calls it) work, and what would go wrong without the
`fence.i` in `std/src/boot_internal.c`?

> Your answer:

**Prove it.** `tutorial/check.sh 7`. Note that `probe_writeback_csr` and
`probe_execute_jalr` check your design against the **ISA**, not against the reference. While
your skeleton still contains the golden reference, those two probes fail on purpose.

---

## Exercise 8: Synthesis and firmware upload (6 pts, §3.6, §3.7)

Measured with this design on Vivado 2025.2, part `xc7a35tcpg236-1` (Basys3), 50 MHz:

| Metric | Result |
|---|---|
| Timing | WNS **+0.345 ns**, WHS +0.031 ns, 0 failing endpoints |
| Slice LUTs | 4 463 (21.5 %) |
| Flip-flops | 2 633 (6.3 %) |
| Block RAM tiles | 46 of 50 (32 KiB RAM + 150 KiB VGA buffer) |
| LUT as memory / DSP | 2 / 0 |
| Warnings in `vivado.log` | 0 |

Critical path: `cpu/memory/instruction_reg_out_reg[csr]` (rising edge) →
`ram/memory_reg_bram_7/WEBWE` (**falling** edge). Requirement 10 ns, data path 8.77 ns
(78 % routing).

**Q8.1** ⏱ Explain that critical path stage by stage: why does the *CSR field of the
instruction in Writeback* decide the *write enable of the RAM*? Name the three spec
requirements that together create it, and two ways to shorten it (with their cost).

> Your answer:

**Q8.2** ⏱ "LUT as memory = 2": where did the register file go, and what would Q3.2 option B
change in this table?

> Your answer:

**Q8.3** 🔍 The bootloader copies itself to the last 4 KiB of RAM before it receives a
program. Why? Why may the uploaded program still use that area for its stack?

> Your answer:

**Q8.4** 🔀 Your own board is a **ZedBoard** (Zynq-7020, 100 MHz on Y9, 8 LEDs, 8 switches,
5 buttons, VGA, no 7-segment, USB-UART wired to the PS only). List everything you must
change to run HaDes-V on it: constraints, `synth.tcl` part, `top.sv`, and how a program gets
into RAM without a PL-side UART.

> Your answer:

**Prove it.**
- `tutorial/check.sh 8` runs `bootloader_upload`. The MCU boots the real bootloader, the
  testbench sends `firmware_selftest`'s Intel HEX (16 852 characters) over `uart_rx`, the
  bootloader programs the RAM, executes `fence.i`, jumps, and the program must pass all 36
  checks (about 3.1 M cycles).
- Synthesis: see [README.md](README.md#synthesis-exercise-8).

---

## Verification: how do you *know* it works?

**QV.1** 🔀 The differential testbenches compare only *meaningful* outputs (for example, the
PC only when the status is not BUBBLE, and data lanes only where `sel` is set). What goes
wrong if you compare everything? What goes wrong if you compare too little?

> Your answer:

**QV.2** 🔍 Random stimulus must still obey the protocol: the testbench *holds* its outputs
when the stage stalls and sends a BUBBLE after a JUMP. Why? Give an example of a "mismatch"
that only a protocol-violating stimulus would produce.

> Your answer:

**QV.3** 🔍 The generators use only `x0..x7`, make `rs2 == rs1` half the time, and bias
CSR addresses towards implemented ones. What would 200 000 *uniformly* random words fail to
exercise?

> Your answer:

**QV.4** 🐞 List the bugs or behaviours that the official assembly tests did **not** catch
but the differential tests did (there are at least five in this project's history: see
Q3.5, Q4.2, Q4.3, Q7.4, Q7.5).

> Your answer:

---

## Final exercise: extend HaDes-V (10 pts, §4.4)

Pick one and answer its decision questions in a short design note before you start.

1. **M extension (mul/div).** A 32-cycle iterative divider must stall the pipeline. Which
   stage owns it? How does it interact with a Writeback JUMP that arrives while it is busy?
   What does the result do to forwarding (`data_valid`)?
2. **Static branch prediction (backward taken).** Where is the target computed early enough
   (Decode?), what is the recovery path on a mispredict, and how many cycles does a loop save?
3. **SPI peripheral for your 3.5" ILI9486 display.** Wishbone register map, clock divider,
   FIFO or not, interrupt on "transfer done", and how the C driver avoids busy-waiting.
4. **ZedBoard port** (see Q8.4) with the program preloaded through `init.mem` instead of the
   UART bootloader.
