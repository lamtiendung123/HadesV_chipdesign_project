/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: execute_stage.sv  -  TUTORIAL SKELETON, Exercise 5 (see tutorial/WORKBOOK.md)
 *
 * Execute Stage (Instruction Guide 5.3): ALU, branch decision, jump targets.
 * Answer Q5.1 - Q5.5 in the workbook before you start.
 *
 * Check: make test/sv/diff_execute_stage   (comparison with ref_execute_stage)
 *        make test/sv/probe_execute_jalr   (JALR against the RISC-V ISA - see Q5.3)
 */



module execute_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]   rs1_data_in,
    input logic [31:0]   rs2_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,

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
    // |                                           ALU                                            |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex5): case on instruction_in.op -> rd_data and "rd_data_known" (can the result be
    //            forwarded already?). Loads/stores: rd_data = effective address rs1 + imm.
    //            Use $signed() exactly where the ISA says "signed" (SLT, SLTI, SRA, SRAI, BLT, BGE).

    // TODO(Ex5): source_data - store data (rs2) or CSR operand (rs1 or uimm).

    // --------------------------------------------------------------------------------------------
    // |                                  Branches and jumps                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex5, Q5.1, Q5.2, Q5.3): jump_taken, jump_target (what about bit 0 for JALR?),
    //            misaligned, next_program_counter.

    // --------------------------------------------------------------------------------------------
    // |                                       Forwarding                                         |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex5, Q5.5): address = rd of a VALID instruction, else 0; data; data_valid.

    // --------------------------------------------------------------------------------------------
    // |                                    Backwards status                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex5, Q5.4): JUMP from Memory wins, STALL is passed on unless your input is a BUBBLE,
    //            otherwise your own JUMP (with jump_target) or READY.

    // --------------------------------------------------------------------------------------------
    // |                                    Output registers                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex5): JUMP: flush, STALL: hold, READY: load results. A misaligned taken jump/branch
    //            leaves this stage as FETCH_MISALIGNED.

    // TODO: Delete the following line and implement this module.
    ref_execute_stage golden(.*);

endmodule
