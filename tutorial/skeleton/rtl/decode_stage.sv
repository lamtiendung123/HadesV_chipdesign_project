/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: decode_stage.sv  -  TUTORIAL SKELETON, Exercise 3 (see tutorial/WORKBOOK.md)
 *
 * Decode Stage (Instruction Guide 5.2, 6.1, 6.2):
 * instruction decoder + register file + forwarding unit + hazard (stall) detection.
 * Answer Q3.3 - Q3.6 in the workbook before you start.
 *
 * Check: make test/sv/diff_decode_stage    (cycle-by-cycle comparison with ref_decode_stage)
 *        test/run_all.sh quick
 */



module decode_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]  instruction_in,
    input logic [31:0]  program_counter_in,
    input forwarding::t exe_forwarding_in,
    input forwarding::t mem_forwarding_in,
    input forwarding::t wb_forwarding_in,

    // Output Registers
    output logic [31:0]   rs1_data_reg_out,
    output logic [31:0]   rs2_data_reg_out,
    output logic [31:0]   program_counter_reg_out,
    output instruction::t instruction_reg_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::forwards_t  status_forwards_out,
    input  pipeline_status::backwards_t status_backwards_in,
    output pipeline_status::backwards_t status_backwards_out,
    input  logic [31:0] jump_address_backwards_in,
    output logic [31:0] jump_address_backwards_out
);

    // --------------------------------------------------------------------------------------------
    // |                         Sub-modules: decoder and register file                           |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex3): instantiate instruction_decoder (Exercise 4 implements it; until then it is the
    //            golden reference) and register_file.
    //            Which forwarding input doubles as the register file write port, and why?

    // --------------------------------------------------------------------------------------------
    // |                                     Forwarding unit                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex3, Q3.3, Q3.6): for rs1 and rs2 produce {available, value}:
    //   - x0 is always available and 0
    //   - otherwise the YOUNGEST matching producer wins: Execute, then Memory, then Writeback,
    //     then the register file
    //   - a matching producer with data_valid == 0 means "not available yet"
    //   Tip: a function returning a small packed struct keeps rs1 and rs2 identical.

    // --------------------------------------------------------------------------------------------
    // |                                    Hazard detection                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex3, Q3.4): exceptions found by the decoder (ILLEGAL -> ILLEGAL_INSTRUCTION, ECALL,
    //            EBREAK) and the stall condition (valid input, no exception, operand missing).

    // --------------------------------------------------------------------------------------------
    // |                                    Backwards status                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex3, Q3.5): JUMP from Execute always wins. What do you send for a STALL from Execute
    //            when your own input is a BUBBLE? When do you STALL on your own behalf?
    //            jump_address_backwards_out is a plain pass-through.

    // --------------------------------------------------------------------------------------------
    // |                                    Output registers                                      |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex3): case on status_backwards_in (JUMP: flush, STALL: hold, READY: load). In READY,
    //            distinguish valid input + operands ready, valid input + operand missing
    //            (output a BUBBLE), and BUBBLE/exception input (pass status and PC on).

    // TODO: Delete the following line and implement this module.
    ref_decode_stage golden(.*);

endmodule
