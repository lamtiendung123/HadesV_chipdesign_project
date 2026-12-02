/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: writeback_stage.sv  -  TUTORIAL SKELETON, Exercise 7 (see tutorial/WORKBOOK.md)
 *
 * Writeback Stage (Instruction Guide 5.5): register write-back, CSRs, traps.
 * Answer Q7.1 - Q7.8 in the workbook before you start.
 *
 * Check: make test/sv/diff_writeback_stage      (comparison with ref_writeback_stage)
 *        make test/sv/probe_writeback_counters  (mcycle / minstret semantics)
 *        make test/sv/probe_writeback_csr       (CSR instructions against the RISC-V ISA, Q7.6)
 *        make test/asm/trap, make test/asm/ops  (interrupt latency check in test_irq, Q7.1)
 */



module writeback_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]   source_data_in,
    input logic [31:0]   rd_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,
    input logic [31:0]   next_program_counter_in,

    // Interrupt signals
    input logic external_interrupt_in,
    input logic timer_interrupt_in,

    // Outputs
    output forwarding::t forwarding_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::backwards_t status_backwards_out,
    output logic [31:0] jump_address_backwards_out
);

    // --------------------------------------------------------------------------------------------
    // |                                      CSR registers                                       |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex7): mstatus.MIE/MPIE, mie.MEIE/MTIE, mip.MEIP/MTIP (Q7.1: register them?), mtvec,
    //            mscratch, mepc, mcause, mcycle (64 bit), minstret (64 bit).

    // --------------------------------------------------------------------------------------------
    // |                                       CSR access                                         |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex7, Q7.6): csr_read_value (unlisted CSRs read 0), csr_write, csr_write_value for
    //            CSRRW/S/C and the I variants (which of them do not write?).

    // --------------------------------------------------------------------------------------------
    // |                       State after the instruction, then trap decision                    |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex7, Q7.3, Q7.4): *_next values: CSR write, MRET (MIE <= MPIE, MPIE <= 1), counters.
    // TODO(Ex7, Q7.1, Q7.2): exception = completed with an error status; interrupt = completed
    //            (VALID or error) AND MIE AND ((MEIP AND MEIE) OR (MTIP AND MTIE)), using the
    //            UPDATED enable flags (footnote 14). trap = exception OR interrupt.

    // --------------------------------------------------------------------------------------------
    // |                                       Registers                                          |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex7, Q7.5): on a trap: MPIE <= MIE, MIE <= 0, mepc, mcause (Table 3.6 of the privileged
    //            spec). Which registers really need a reset?

    // --------------------------------------------------------------------------------------------
    // |                        Forwarding = register write, backwards status                     |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex7): forwarding_out: only instructions that really write rd (Q4.3: FENCE!).
    // TODO(Ex7, Q7.7, Q7.8): JUMP to mtvec on a trap, to mepc on MRET, to next PC on FENCE.I;
    //            never STALL.

    // TODO: Delete the following line and implement this module.
    ref_writeback_stage golden(.*);

endmodule
