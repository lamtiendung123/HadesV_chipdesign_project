/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: memory_stage.sv  -  TUTORIAL SKELETON, Exercise 6 (see tutorial/WORKBOOK.md)
 *
 * Memory Stage (Instruction Guide 5.4, 6.3): loads and stores over Wishbone.
 * Answer Q6.1 - Q6.5 in the workbook before you start.
 *
 * Check: make test/sv/diff_memory_stage
 *        (comparison with ref_memory_stage, slave answers after 0-3 cycles or with err)
 */



module memory_stage (
    input logic clk,
    input logic rst,

    // Memory interface
    wishbone_interface.master wb,

    // Inputs
    input logic [31:0]   source_data_in,
    input logic [31:0]   rd_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,
    input logic [31:0]   next_program_counter_in,

    // Outputs
    output logic [31:0]   source_data_reg_out,
    output logic [31:0]   rd_data_reg_out,
    output instruction::t instruction_reg_out,
    output logic [31:0]   program_counter_reg_out,
    output logic [31:0]   next_program_counter_reg_out,
    output forwarding::t  forwarding_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::forwards_t  status_forwards_out,
    input  pipeline_status::backwards_t status_backwards_in,
    output pipeline_status::backwards_t status_backwards_out,
    input  logic [31:0] jump_address_backwards_in,
    output logic [31:0] jump_address_backwards_out
);

    // --------------------------------------------------------------------------------------------
    // |                                  Access classification                                   |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex6): is_load, is_store, size (byte/half/word), sign_extend, byte_offset = addr[1:0],
    //            misaligned (half: bit 0, word: bits 1:0).

    // --------------------------------------------------------------------------------------------
    // |                                        Wishbone                                          |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex6, Q6.1): request = valid input AND load/store AND aligned AND NOT <what?>
    // TODO(Ex6, Q6.2, Q6.3): cyc, stb, adr (word address), sel (for loads too!), we, dat_mosi.

    // TODO(Ex6): extract the addressed byte/halfword from dat_miso and sign/zero extend it.

    // --------------------------------------------------------------------------------------------
    // |                                Stage result and status                                   |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex6): result_status: incoming error, LOAD/STORE_MISALIGNED, LOAD/STORE_FAULT (err),
    //            or VALID. waiting = request AND NOT (ack OR err).

    // --------------------------------------------------------------------------------------------
    // |                                       Forwarding                                         |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex6, Q6.4): address = rd of a valid instruction; data_valid only when the value is
    //            really known in this cycle (CSR instructions: never here).

    // --------------------------------------------------------------------------------------------
    // |                              Backwards status, output registers                          |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex6): STALL while waiting. Output a BUBBLE while waiting, the result when done.

    // TODO: Delete the following line and implement this module.
    ref_memory_stage golden(.*);

endmodule
