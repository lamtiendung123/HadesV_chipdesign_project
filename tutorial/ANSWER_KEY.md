# HaDes-V Workbook: answer key

Spoilers. Answer the questions in [WORKBOOK.md](WORKBOOK.md) first. Each answer points to the
part of the reference solution in `rtl/` that implements it, and to the test that proves it.
"The reference" means the golden model in `ref/`.

---

## Exercise 0

**Q0.1** A `--protect-lib` library contains the model **and a private copy of the Verilated
runtime** (`strings` shows `/usr/local/share/verilator/include/verilated.cpp`). The simulation
executable has its own runtime. Symbols such as `Verilated::...` exist in both. With dynamic
linking, the library's calls bind to the executable's definitions (symbol interposition). If
those come from Verilator 5.020, class layouts and internal APIs no longer match what the
5.006 library was compiled against. The result is undefined behaviour at run time: crashes,
or worse, wrong results that look plausible. The wrapper's hash check only proves that the
wrapper and the library match, not the runtime. Hence Verilator 5.006, built in its own
prefix so the distribution's 5.020 stays untouched (`scripts/setup_toolchain_wsl.sh`).

**Q0.2** (a) Every file with CSR instructions (`test/asm/*.s`, `std/src/boot.c`,
`helperfunctions.c`, `firmware_selftest.c`) needs `_zicsr`. `boot_internal.c` needs
`_zifencei` for `fence.i`. Since ISA spec 20191213 (binutils ≥ 2.38, GCC ≥ 12 defaults),
Zicsr and Zifencei are separate extensions. Before that, they were part of "I".
(b) `-lgcc` provides helper routines such as `__mulsi3`, `__divsi3` and `__muldi3`. A
`rv32im` libgcc implements them *with* `mul`/`div` instructions, which HaDes-V decodes as
ILLEGAL. The program links fine, then traps at the first multiplication. The multilib
directory must be `rv32i/ilp32` (check with `-print-libgcc-file-name`).

**Q0.3** Make recipes and shell scripts (`bash: $'\r': command not found`); every line of
every file would show as changed against upstream, so `git pull upstream main` turns into
one big conflict. The guide also asks not to change the line endings of template files.

---

## Exercise 1

**Q1.1** A JUMP must stop **this cycle's** clock edge from loading wrong-path
instructions into the next registers. Registered per stage, the JUMP from Execute would
reach Decode one cycle late and Fetch two cycles late. Meanwhile the wrong-path instructions
in Fetch and Decode would advance one stage per cycle, and the one in Decode would be in
Execute before the flush arrives. You would need extra "kill" bits travelling with every
instruction. The combinational chain lets all earlier stages see the same decision before the
same edge. (§6.1.2: *"it must be handled before changing any registers"*.)

**Q1.2** It starts at the Writeback input registers (instruction, status) and the CSR
registers, goes through the trap decision, then `writeback_status_backwards = JUMP`, then
Memory's request gating, Execute's pass-through, Decode's pass-through, and ends at the Fetch
PC multiplexer *and* (through the Memory stage) at the data-bus request into the RAM. The
second branch is the one that hurts (see Q8.1). A second long chain: a slave's `ack` →
Memory STALL → Execute → Decode → Fetch enables.

**Q1.3** With one port, every load/store would compete with instruction fetch for the RAM
in the same cycle: a structural hazard, one stall per memory instruction (or a second RAM
cycle per clock). With two ports, Fetch reads one instruction every cycle while Memory does
its load/store. A 7-series block RAM is natively true dual-port, so the second port costs
nothing. `wishbone_ram` maps `port_a`/`port_b` onto the two BRAM ports.

---

## Exercise 2

**Q2.1** Fetch drives `adr` from the PC register just after the rising edge. The RAM samples
it at the **falling** edge and registers `ack`/`dat_miso`. The data is stable well before
the next rising edge, where Fetch stores it. So request and answer fit in one cycle. The
price: the address path (PC register → RAM) and the data path (RAM → `instruction_reg_out`)
each get only **half** a period (10 ns at 50 MHz). Inverted clocks also make timing analysis
and clock-domain reasoning harder, hence "do not replicate".

**Q2.2** (A). §6.1.2: Fetch sets the PC to the jump address *"on the subsequent positive
clock edge"* and outputs a BUBBLE. (B) would put the whole JUMP chain of Q1.2 (Writeback trap
decision → … → Fetch) in front of the RAM's falling-edge address input. That is a
half-cycle path from the deepest logic in the design. → `rtl/fetch_stage.sv`, the
`pipeline_status::JUMP` branch.

**Q2.3** The fetch port only reaches the RAM, and RAM reads have no side effects, so a
repeated read is invisible. On the data port, a repeated read of the UART buffer, the test
counter or a write to the TX buffer would change peripheral state (Q6.1).

**Q2.4** It does not matter. The FETCH_FAULT reaches Writeback, which traps (JUMP to
`mtvec`) and so overwrites the PC anyway. Everything fetched after the fault is flushed and
has no side effect. The solution keeps the PC (it re-requests the same word), which the
reference does too: `diff_fetch_stage` jumps to addresses outside the RAM 10 % of the time.

---

## Exercise 3

**Q3.1** (a) There is none. With a bypass, `read_data1` would show `0xcafebabe` as soon as
the write inputs are applied, and the "old value at the edge" check would fail. (b) The
Decode forwarding unit: `wb_forwarding_in` is both the register-file write port and the
lowest-priority forwarding source, so a value written in this cycle is still forwarded. →
`rtl/decode_stage.sv`, function `forward`.

**Q3.2** The ABI promises nothing: the startup code (`std/src/start.c`) initialises `sp` and
`gp`, and a correct program never reads an uninitialised register. The **reference
clears** the registers on reset (`diff_register_file` asserts `rst` at random and compares
reads), and so does the solution. The synthesis report confirms the cost: "LUT as memory = 2",
because the register file is 992 flip-flops plus read multiplexers. Option B would make the
array distributed RAM. Both are defensible. For grading compatibility, match the reference.
For a production core you would drop the reset.

**Q3.3** `addi x5,x0,1` → `addi x5,x0,2` → `add x6,x5,x5`. When `add` is in Decode,
Execute holds `x5=2` (youngest) and Memory holds `x5=1`. Correct: `x6 = 4`. With
Memory-before-Execute priority: `x6 = 2`.

**Q3.4** (a) **1**: the load is in Execute (`data_valid=0`, stall). In the next cycle it is in
Memory, the RAM answers within the cycle (`ack` → `data_valid=1`), and the value is forwarded
combinationally. (b) **2**: the peripheral's registered `ack` adds a cycle in Memory. (Bubble
squeezing lets Decode refill Execute's empty input meanwhile, but the add still waits for the
data.) (c) **2**: CSR values exist only in Writeback (`data_valid=0` in Execute and Memory for
CSR instructions).

**Q3.5** Legal, and it is exactly what the guide's sentence allows. If Execute's *input* is a
BUBBLE, nothing needs to be preserved there. Decode may overwrite it, so it tells Fetch READY.
Execute's *output* register stays frozen because Memory still stalls, so nothing in front of
Memory is lost. In the next cycle, Execute's input is a real instruction and Execute passes
the STALL on again, so nothing is duplicated. The gain: a bubble that would otherwise travel
with the stall is filled, which saves a cycle after many stalls. The solution's first version
passed STALL on unconditionally: functionally correct, but not cycle-equivalent, and
`diff_execute_stage` flagged it. → `input_bubble ? READY : STALL` in Decode, Execute and
Memory.

**Q3.6** A matching address only says *which* register is being produced, not *whether the
value exists yet*. Execute: loads (address only) and CSR instructions. Memory: a load waiting
for `ack`, and CSR instructions. Forwarding a stale value would be a silent data hazard.

---

## Exercise 4

**Q4.1** In `lui x5, 0x12345`, bits [19:15] are immediate bits [7:3] = `01000`, so a blind
decoder sees "rs1 = x8". If an older load to `x8` is still in flight, Decode stalls the `lui`
for nothing. A CSR-immediate instruction's uimm field would do the same. Setting unused
fields to 0 makes them x0, which is always available.

**Q4.2** (a) The reference is right. Privileged spec §3.1.8: *"In systems with only M-mode
… the medeleg and mideleg registers should not exist."* §3.1.11: *"In harts without U-mode,
the mcounteren register should not exist."* A non-existent CSR must raise
illegal-instruction. `diff_instruction_decoder` found these three addresses in its
exhaustive CSR sweep (36 disagreements, all on 0x302/0x303/0x306). (b) CSRRS/CSRRC with
`rs1 = x0`, and CSRRSI/CSRRCI with `uimm = 0`, do **not** write. (c) `csrr t0, mvendorid` is
`csrrs t0, mvendorid, x0`: no write, so legal. `csrw mvendorid, zero` is `csrrw x0,
mvendorid, x0`: CSRRW always writes, so ILLEGAL (address bits [11:10] = 11 = read-only).
`firmware_selftest` group 6 checks the trap.

**Q4.3** After the decoder started passing FENCE's reserved `rd`, the writeback stage wrote
that register for FENCE/FENCE.I (`data_valid = valid`). A `fence` encoded with a non-zero
`rd` field would clobber a register. Compilers always emit `rd = 0`, which is why no program
test noticed. `diff_writeback_stage` did. Rule: **the register-write enable is a property of
the opcode** (`writes_register` in `rtl/writeback_stage.sv`), never of "rd != 0".

**Q4.4** `casez`. `casex` also treats X/Z bits *in the case expression* as don't-care, so an
X instruction word silently matches the first pattern and hides bugs in simulation (see the
guide's margin note). With mutually exclusive patterns (true for the RV32I table), synthesis
can build a parallel multiplexer. With overlapping patterns it must build a priority chain,
because the first match wins.

**Q4.5** The reference passes only the shift amount, `immediate = 4`
(`imm_shamt` in the solution). Execute uses `immediate[4:0]` either way, so `0x404` would
compute the same result. `diff_instruction_decoder` requires the reference convention.

---

## Exercise 5

**Q5.1** (a) Resolve in Decode: compare the forwarded operands in Decode, 1 bubble, but the
comparator now sits behind the forwarding multiplexer (longer path, and more load-use stalls
for branches). (b) Static prediction (backward taken) or a small BTB: 0 bubbles when the
prediction is correct, but you need the target early (Decode computes `pc + imm`) and a
recovery path on a misprediction. For a 10-instruction loop: Execute resolution gives
CPI = 12/10 = 1.2, Decode resolution 1.1, correct prediction 1.0.

**Q5.2** RISC-V unprivileged spec §2.5: the misaligned-target exception *"is reported on
the branch or jump instruction, not on the target instruction"*. The target is known in
Execute, and `mepc` must point to the jump. Redirecting anyway is harmless: the jump reaches
Writeback and traps before anything fetched from the bad target reaches Memory (a store
behind it is gated by the JUMP, Q6.1), so nothing from the wrong path ever commits.

**Q5.3** RISC-V unprivileged spec, JALR: *"The target address is obtained by adding the
sign-extended 12-bit I-immediate to the register rs1, then setting the least-significant bit
of the result to zero."* An odd sum is legal and must not trap. The solution follows the ISA
and documents the difference (`rtl/execute_stage.sv` header, `test/sv/probe_execute_jalr.sv`).
In a review: "the golden model is a model of the ISA; where it disagrees with the ratified
ISA, the ISA wins, and here is the directed test that shows the case". Compiled code never
hits it: return addresses and function pointers are 4-byte aligned in RV32I.

**Q5.4** STALL: a later stage's status takes precedence. The branch stays at Execute's input
(Decode holds its output), and in the first cycle in which Memory answers READY, Execute
asserts JUMP. Nothing is lost, because the decision is recomputed every cycle from inputs
that are held.

**Q5.5** Never. If Memory is READY, the jump flushes Decode in the same cycle. If Memory
stalls, Decode is stalled too and cannot load. The value becomes useful from the Memory stage
on, for the instruction at the jump target. The reference still marks it `data_valid =
!misaligned`, and the solution matches.

---

## Exercise 6

**Q6.1** (a) UART: reading the RX buffer clears FULL, writing the TX buffer starts a
transmission, reading a status byte clears its error bit. Test peripheral: reading the
counter register increments it. Timer: writing `mtime`/`mtimecmp`. (b) The Writeback JUMP
(`status_backwards_in == JUMP`): `request = memory_access && !flush` in
`rtl/memory_stage.sv`. Without it, in `ecall; sw t0,0(uart)` the store would reach the UART
in the cycle in which `ecall` traps: a side effect of an instruction that never executed.
With an interrupt, `mepc` points to that store, so it would run **twice**. (c) While Memory
waits for `ack`, it outputs BUBBLEs, Writeback only traps on completing (non-bubble)
instructions, and MRET/FENCE.I are instructions too. So no JUMP can arrive mid-transfer. The
reason Writeback never stalls is the same: the transfer must be allowed to finish.

**Q6.2** `lib/wishbone/wishbone_uart.sv`: `assign wb_read_rx_buffer = wb_access &&
wishbone.we == 0 && wishbone.sel[0];`. With `sel = 1111`, every poll of the RX status byte
(`lbu` at offset 2 in `__receive_byte`) would also count as a buffer read and clear FULL. The
bootloader would then discard the character it is waiting for.

**Q6.3** Both put the byte into the lane that `sel` enables, and a slave only looks at
enabled lanes. The reference shifts (`source << 8*offset`). The solution uses the shift: same
gates, simpler expression. `diff_memory_stage` compares only the enabled lanes, so both
pass. (The solution started with replication.)

**Q6.4** About 10 ns minus the BRAM clock-to-out time (≈2 ns on Artix-7) for the byte
multiplexer, sign extension, the Decode forwarding multiplexer and setup time. That is why
the load extraction is kept to one level of multiplexing (`load_byte`/`load_halfword`).

**Q6.5** Hardware: split into two aligned transfers, merge the bytes, and handle a fault in
the second half (the first half must not have changed anything: atomicity), plus refuse
misaligned access to I/O, where a split would cause two side effects. Trap-and-emulate:
the handler decodes the instruction, does byte loads/stores and writes `rd`. That means no
hardware, but hundreds of cycles per access.

---

## Exercise 7

**Q7.1** (a) Register the interrupt lines into MIP (`mip_meip <= external_interrupt_in`,
`mip_mtip <= timer_interrupt_in`) and use the registered bits for the trap decision and for
reading `mip`. (b) Combinationally, `mtime >= mtimecmp` (a 64-bit comparator in the timer
peripheral) would feed the trap decision, and from there the JUMP chain into the
falling-edge RAM. That path is already the critical path (Q8.1). The register cuts it for one
cycle of interrupt latency, and it also isolates the core from glitches on the request
lines. Found by `ops.s` (`test_irq`, `t6 == 5`). `diff_cpu` located it: the first mismatch
was the fetch address in cycle 755 (`00040b8c` instead of `00040b84`), one cycle too early.

**Q7.2** The exception wins: the instruction did not complete, so it cannot be "completed
and then interrupted". `mepc` = the faulting instruction's PC. Interrupt only: the instruction
completes (it writes `rd` and its CSRs), then the trap is taken with `mepc` = the PC that
would have run next (`next_pc`, or the old `mepc` for MRET).

**Q7.3** Before: MPIE = 1, interrupt pending and enabled. MRET sets MIE ← MPIE = 1 and
MPIE ← 1. The interrupt check uses these updated flags (footnote 14), so the trap is taken in
the same cycle: MPIE ← MIE = 1, MIE ← 0, `mepc` ← MRET's continue address = the **old
`mepc`** (unchanged), `mcause` = `0x8000000B` or `0x80000007`, jump to `mtvec`. Net effect:
the handler is re-entered, as if the MRET had returned and been interrupted at once.

**Q7.4** (a) no, (b) no, (c) yes, (d) yes, (e) **yes**: the reference's `minstret`, like
`mcycle`, has no reset and keeps counting VALID instructions while `rst` is high. Writing
`minstreth` still increments the low half in that cycle (count first, then the write
replaces only the written half). Before the probe, the solution counted wrongly in two
places; `probe_writeback_counters` pinned all of it down in 22 checks.

**Q7.5** Safe. Privileged spec §3.4 (Reset): *"The mstatus fields MIE and MPRV are reset to 0
… The mcause register is set to a value indicating the cause of the reset … All other hart
state is unspecified."* MIE = 0 means no interrupt can happen before software has set
`mtvec`/`mie`. An *exception* before `mtvec` is set would jump to a garbage address, so the
startup code must set `mtvec` first. After FPGA configuration, every flip-flop is 0 anyway.
Saved: reset multiplexers on ~200 flip-flops and less reset fan-out (better timing). The
solution matches the reference.

**Q7.6** Zicsr: CSRRW(I) *"reads the old value of the CSR … and writes it to integer register
rd … If rd = x0, then the instruction shall not read the CSR."* So with `uimm = 0` and
`rd = x1`, `x1` gets the old value (0x1234) and the CSR becomes 0. For CSRRS/CSRRC(I) a zero
operand suppresses the **write** (*"…will not write to the CSR at all, and so shall not cause
any of the side effects…"*), never the read. The reference returns 0, which looks like the
two rules got crossed. The solution follows the ISA and documents it
(`test/sv/probe_writeback_csr.sv`).

**Q7.7** Memory's output register holds the instruction that Writeback is retiring. If
Writeback stalled, Memory could not hand over the result of a transfer completing in that
cycle, and `ack` is a one-cycle pulse, so the loaded value would be lost (or you add a
buffer). A peripheral transfer cannot be paused once started.

**Q7.8** The bootloader writes the program through the **data** port. Instructions that
Fetch already took from those addresses (up to three are in flight) could be stale. FENCE.I
flushes everything younger and refetches from `next_pc`, so every later fetch sees the new
RAM contents. In this particular pipeline the bootloader would probably survive without it:
the last store is hundreds of instructions before the call, and the call redirects Fetch
anyway. On a core with an instruction cache it fails for certain. The ISA requires it, so it
stays.

---

## Exercise 8

**Q8.1** Source: `instruction_reg_out[csr]` of the Memory stage = Writeback's input. Then:
"is this a write to `mstatus`/`mie`?", then `mstatus_mie_next`/`mie_*_next` (footnote 14:
use the **updated** flags), then `interrupt`/`trap`, then JUMP, then Memory's
`request = memory_access && !flush` (§5.4: no transfer for a flushed instruction), then the
interconnect select, then `WEBWE` of the **falling-edge** RAM (single-cycle memory). Three
requirements: footnote 14, no side effects on flush, single-cycle RAM through the inverted
clock (plus combinational backwards status, §6.1.2). Ways to shorten it:
(1) take interrupts with the *old* enable flags (one-instruction delay when software enables
interrupts, which deviates from footnote 14);
(2) never start a store in the cycle in which Writeback holds an instruction that *could*
trap (costs a cycle per store behind CSR writes);
(3) a rising-edge RAM (two-cycle loads, more load-use stalls, but a full period of budget);
(4) duplicate and pre-decode the "CSR write to mstatus/mie" bit one stage earlier (more
flip-flops, shorter cone).

**Q8.2** The register file is 992 flip-flops (it is reset, Q3.2). The 2 LUTs of memory are
elsewhere in the peripherals. Without the reset it would map to distributed RAM (≈ 24 LUTs as
memory), saving ~1 000 flip-flops and a few hundred LUTs of read multiplexers.

**Q8.3** The new program is linked at the start of RAM (0x40000), where the bootloader itself
was loaded. Running there while overwriting it would destroy the code being executed. The
copy at `__ram_end - 4k` survives, and `__program_byte` refuses addresses ≥ `__boot_start`.
Once the bootloader jumps to the payload its code is dead, so the payload's stack (which
starts at `__ram_end` and grows down) may reuse the area.

**Q8.4** Part `xc7z020clg484-1` in `synth/synth.tcl`. New constraints: clock Y9 (100 MHz, so
the MMCM/PLL settings stay valid), 8 LEDs, 8 switches, 5 buttons (BTNC/U/D/L/R), VGA pins,
and IO standards per bank. Take them from `Zedboard-Master.xdc`; the buttons and switches sit
in VADJ banks, so use LVCMOS18/25 as set by the jumper. `synth/top.sv`: narrow LEDs and
switches to 8 bits and tie off the 7-segment outputs. UART: the ZedBoard USB-UART is wired to
the PS only. Either add a 3.3 V USB-UART on a Pmod (JA) and keep the bootloader, or
**preload** the program: build it, point `read_mem` in `synth.tcl` at its `init.mem` instead
of the bootloader's, and re-run synthesis.

---

## Verification

**QV.1** Comparing everything forces you to copy arbitrary don't-care choices (data
registers while the status is BUBBLE, unused byte lanes) and produces false failures.
Comparing too little hides real bugs. Not comparing `forwarding_out.data_valid` would have
hidden every stall-timing difference in this project.

**QV.2** Real stages hold their outputs while the next stage stalls and send BUBBLEs after a
jump. A testbench that ignores this creates situations that cannot occur: for example a
Writeback JUMP in the middle of a multi-cycle peripheral transfer (Q6.1c), or Decode's input
changing while Decode stalls. Two correct implementations may handle those differently, which
gives "mismatches" that are not bugs. The tests therefore play the neighbouring stages by the
protocol (`accepted` in each `diff_*` testbench).

**QV.3** About 70 % of uniformly random words are illegal opcodes. Dependencies between
consecutive instructions would be rare (1/32 per register field). BEQ would almost never be
taken (random operands are rarely equal). Almost every CSR address would be unimplemented. The
biased generators (`tb_util::random_instruction`) concentrate the 200 000 cycles on the
interesting cases.

**QV.4** Bubble squeezing (Q3.5); CSR legality of `medeleg`/`mideleg`/`mcounteren` (Q4.2);
FENCE writing `rd` (Q4.3); the `minstret` counting rules (Q7.4); the CSR reset policy (Q7.5);
the memory-stage forwarding and store-data conventions (Q6.3); and the two places where the
**reference** departs from the ISA (JALR bit 0, Q5.3; `csrrwi rd, csr, 0`, Q7.6). The
interrupt-latency bug (Q7.1) is the one that `ops.s` did catch.
