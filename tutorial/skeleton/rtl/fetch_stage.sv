/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: fetch_stage.sv  -  TUTORIAL SKELETON, Exercise 2 (see tutorial/WORKBOOK.md)
 *
 * Instruction Fetch Stage (Instruction Guide 5.1, 6.1).
 * Answer Q2.1 - Q2.4 in the workbook before you start.
 *
 * Check: make test/sv/diff_fetch_stage   (cycle-by-cycle comparison with ref_fetch_stage)
 *        test/run_all.sh quick
 */



module fetch_stage (
    input logic clk,
    input logic rst,

    // Memory interface
    wishbone_interface.master wb,

    //  Output data
    output logic [31:0] instruction_reg_out,
    output logic [31:0] program_counter_reg_out,

    // Pipeline control
    output pipeline_status::forwards_t  status_forwards_out,
    input  pipeline_status::backwards_t status_backwards_in,
    input  logic [31:0] jump_address_backwards_in
);
    import constants::*;   // RESET_ADDRESS, NOP

    // --------------------------------------------------------------------------------------------
    // |                                     Program counter                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex2): a register that holds the address requested from memory in this cycle.
    //            Reset value: constants::RESET_ADDRESS (a BYTE address).

    // --------------------------------------------------------------------------------------------
    // |                                    Wishbone (read only)                                  |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex2, Q2.1, Q2.3): drive cyc, stb, adr, sel, we, dat_mosi.
    //            - wb.adr is a WORD address (Instruction Guide 6.3)
    //            - this port only reaches the RAM: may you request every cycle, even when stalled?

    // --------------------------------------------------------------------------------------------
    // |                                    Output registers                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex2, Q2.2, Q2.4): one always_ff with a case on status_backwards_in:
    //   JUMP  : what happens to the PC, and what do you output in the next cycle?
    //   STALL : what must stay unchanged?
    //   READY : three cases - wb.ack, wb.err, neither of them
    //   Reset : status BUBBLE, PC = RESET_ADDRESS

    // TODO: Delete the following line and implement this module.
    ref_fetch_stage golden(.*);

endmodule
