/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: cpu.sv
 *
 * HaDes-V CPU top level (Exercise 1): the five pipeline stages of Figure 5.1.
 *
 *   Fetch -> Decode -> Execute -> Memory -> Writeback
 *
 *   forwards  (left to right): data + status_forwards  (registered in every stage)
 *   backwards (right to left): status_backwards + jump_address (combinational chain)
 *   forwarding (Execute, Memory, Writeback -> Decode): results still in flight
 *
 *   memory_fetch_port : instruction bus (Fetch Stage only, RAM only)
 *   memory_mem_port   : data bus (Memory Stage, RAM + peripherals)
 */



module cpu (
    input logic clk,
    input logic rst,

    wishbone_interface.master memory_fetch_port,
    wishbone_interface.master memory_mem_port,

    input logic external_interrupt_in,
    input logic timer_interrupt_in
);

    // --------------------------------------------------------------------------------------------
    // |                                   Inter-stage signals                                    |
    // --------------------------------------------------------------------------------------------

    // Fetch -> Decode
    logic [31:0] fetch_instruction;
    logic [31:0] fetch_program_counter;
    pipeline_status::forwards_t fetch_status_forwards;

    // Decode -> Execute
    logic [31:0]   decode_rs1_data;
    logic [31:0]   decode_rs2_data;
    logic [31:0]   decode_program_counter;
    instruction::t decode_instruction;
    pipeline_status::forwards_t decode_status_forwards;

    // Execute -> Memory
    logic [31:0]   execute_source_data;
    logic [31:0]   execute_rd_data;
    instruction::t execute_instruction;
    logic [31:0]   execute_program_counter;
    logic [31:0]   execute_next_program_counter;
    pipeline_status::forwards_t execute_status_forwards;

    // Memory -> Writeback
    logic [31:0]   memory_source_data;
    logic [31:0]   memory_rd_data;
    instruction::t memory_instruction;
    logic [31:0]   memory_program_counter;
    logic [31:0]   memory_next_program_counter;
    pipeline_status::forwards_t memory_status_forwards;

    // Forwarding (-> Decode)
    forwarding::t execute_forwarding;
    forwarding::t memory_forwarding;
    forwarding::t writeback_forwarding;

    // Backwards chain: <stage>_status_backwards is what <stage> sends to the stage before it.
    pipeline_status::backwards_t decode_status_backwards;
    pipeline_status::backwards_t execute_status_backwards;
    pipeline_status::backwards_t memory_status_backwards;
    pipeline_status::backwards_t writeback_status_backwards;
    logic [31:0] decode_jump_address;
    logic [31:0] execute_jump_address;
    logic [31:0] memory_jump_address;
    logic [31:0] writeback_jump_address;

    // --------------------------------------------------------------------------------------------
    // |                                         Stages                                           |
    // --------------------------------------------------------------------------------------------

    fetch_stage fetch (
        .clk(clk),
        .rst(rst),
        .wb(memory_fetch_port),
        .instruction_reg_out(fetch_instruction),
        .program_counter_reg_out(fetch_program_counter),
        .status_forwards_out(fetch_status_forwards),
        .status_backwards_in(decode_status_backwards),
        .jump_address_backwards_in(decode_jump_address)
    );

    decode_stage decode (
        .clk(clk),
        .rst(rst),
        .instruction_in(fetch_instruction),
        .program_counter_in(fetch_program_counter),
        .exe_forwarding_in(execute_forwarding),
        .mem_forwarding_in(memory_forwarding),
        .wb_forwarding_in(writeback_forwarding),
        .rs1_data_reg_out(decode_rs1_data),
        .rs2_data_reg_out(decode_rs2_data),
        .program_counter_reg_out(decode_program_counter),
        .instruction_reg_out(decode_instruction),
        .status_forwards_in(fetch_status_forwards),
        .status_forwards_out(decode_status_forwards),
        .status_backwards_in(execute_status_backwards),
        .status_backwards_out(decode_status_backwards),
        .jump_address_backwards_in(execute_jump_address),
        .jump_address_backwards_out(decode_jump_address)
    );

    execute_stage execute (
        .clk(clk),
        .rst(rst),
        .rs1_data_in(decode_rs1_data),
        .rs2_data_in(decode_rs2_data),
        .instruction_in(decode_instruction),
        .program_counter_in(decode_program_counter),
        .source_data_reg_out(execute_source_data),
        .rd_data_reg_out(execute_rd_data),
        .instruction_reg_out(execute_instruction),
        .program_counter_reg_out(execute_program_counter),
        .next_program_counter_reg_out(execute_next_program_counter),
        .forwarding_out(execute_forwarding),
        .status_forwards_in(decode_status_forwards),
        .status_forwards_out(execute_status_forwards),
        .status_backwards_in(memory_status_backwards),
        .status_backwards_out(execute_status_backwards),
        .jump_address_backwards_in(memory_jump_address),
        .jump_address_backwards_out(execute_jump_address)
    );

    memory_stage memory (
        .clk(clk),
        .rst(rst),
        .wb(memory_mem_port),
        .source_data_in(execute_source_data),
        .rd_data_in(execute_rd_data),
        .instruction_in(execute_instruction),
        .program_counter_in(execute_program_counter),
        .next_program_counter_in(execute_next_program_counter),
        .source_data_reg_out(memory_source_data),
        .rd_data_reg_out(memory_rd_data),
        .instruction_reg_out(memory_instruction),
        .program_counter_reg_out(memory_program_counter),
        .next_program_counter_reg_out(memory_next_program_counter),
        .forwarding_out(memory_forwarding),
        .status_forwards_in(execute_status_forwards),
        .status_forwards_out(memory_status_forwards),
        .status_backwards_in(writeback_status_backwards),
        .status_backwards_out(memory_status_backwards),
        .jump_address_backwards_in(writeback_jump_address),
        .jump_address_backwards_out(memory_jump_address)
    );

    writeback_stage writeback (
        .clk(clk),
        .rst(rst),
        .source_data_in(memory_source_data),
        .rd_data_in(memory_rd_data),
        .instruction_in(memory_instruction),
        .program_counter_in(memory_program_counter),
        .next_program_counter_in(memory_next_program_counter),
        .external_interrupt_in(external_interrupt_in),
        .timer_interrupt_in(timer_interrupt_in),
        .forwarding_out(writeback_forwarding),
        .status_forwards_in(memory_status_forwards),
        .status_backwards_out(writeback_status_backwards),
        .jump_address_backwards_out(writeback_jump_address)
    );

endmodule
