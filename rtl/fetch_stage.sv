/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: fetch_stage.sv
 *
 * Instruction Fetch Stage (Exercise 2).
 *
 *   wb                        : Wishbone master, connected only to the RAM (reads have no side
 *                               effects, so a read may be repeated or dropped freely)
 *   instruction_reg_out       : fetched instruction word            (registered)
 *   program_counter_reg_out   : address of instruction_reg_out      (registered)
 *   status_forwards_out       : VALID / BUBBLE / FETCH_FAULT        (registered)
 *   status_backwards_in       : READY / STALL / JUMP from the Decode Stage
 *   jump_address_backwards_in : new PC when status_backwards_in == JUMP
 *
 * One word is requested from the RAM every clock cycle at address program_counter. The RAM is
 * clocked on the falling edge, so the answer (ack or err) is back before the next rising edge.
 *
 *   JUMP  : program_counter <= jump address, output a BUBBLE (the word fetched in this cycle
 *           belongs to the wrong path)
 *   STALL : keep every register (the word fetched in this cycle is simply fetched again)
 *   READY : ack -> output the word as VALID and advance program_counter by 4
 *           err -> output FETCH_FAULT with the faulting address
 *           neither -> output a BUBBLE and keep program_counter (the slave is not done yet)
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
    import constants::*;

    // --------------------------------------------------------------------------------------------
    // |                                     Program counter                                      |
    // --------------------------------------------------------------------------------------------

    // Address of the instruction that is requested from memory in the current cycle.
    logic [31:0] program_counter;

    // --------------------------------------------------------------------------------------------
    // |                                    Wishbone (read only)                                  |
    // --------------------------------------------------------------------------------------------

    assign wb.cyc      = 1'b1;
    assign wb.stb      = 1'b1;
    assign wb.adr      = {2'b0, program_counter[31:2]}; // word address
    assign wb.sel      = 4'b1111;
    assign wb.we       = 1'b0;
    assign wb.dat_mosi = 32'b0;

    // --------------------------------------------------------------------------------------------
    // |                                    Output registers                                      |
    // --------------------------------------------------------------------------------------------

    always_ff @(posedge clk) begin
        if (rst) begin
            program_counter         <= RESET_ADDRESS;
            instruction_reg_out     <= NOP;
            program_counter_reg_out <= 32'b0;
            status_forwards_out     <= pipeline_status::BUBBLE;
        end
        else begin
            case (status_backwards_in)
                pipeline_status::JUMP: begin
                    program_counter     <= jump_address_backwards_in;
                    status_forwards_out <= pipeline_status::BUBBLE;
                end
                pipeline_status::STALL: begin
                    // Hold everything: the Decode Stage has not consumed our outputs yet.
                end
                default: begin // READY
                    if (wb.ack) begin
                        instruction_reg_out     <= wb.dat_miso;
                        program_counter_reg_out <= program_counter;
                        status_forwards_out     <= pipeline_status::VALID;
                        program_counter         <= program_counter + 32'd4;
                    end
                    else if (wb.err) begin
                        instruction_reg_out     <= NOP;
                        program_counter_reg_out <= program_counter;
                        status_forwards_out     <= pipeline_status::FETCH_FAULT;
                    end
                    else begin
                        status_forwards_out     <= pipeline_status::BUBBLE;
                    end
                end
            endcase
        end
    end

endmodule
