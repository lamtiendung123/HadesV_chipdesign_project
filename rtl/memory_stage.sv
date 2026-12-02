/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: memory_stage.sv
 *
 * Memory Stage (Exercise 6): loads and stores over the Wishbone data bus.
 *
 *   wb                  : Wishbone master to RAM and all peripherals (accesses may have side
 *                         effects, so a transfer must never be started for an instruction that
 *                         is being flushed, and never be abandoned once started)
 *   rd_data_in          : effective address for loads/stores, result otherwise
 *   source_data_in      : store data (rs2) or CSR operand
 *   rd_data_reg_out     : loaded value (sign/zero extended) or rd_data_in      (registered)
 *   forwarding_out      : result of the instruction in this stage           (combinational)
 *   status_forwards_out : VALID / BUBBLE / LOAD_* / STORE_* or the incoming error
 *   status_backwards_out: STALL until the slave answers with ack or err
 *
 * The request is driven combinationally from the stage inputs, which the Execute Stage keeps
 * stable while we stall. Byte lanes: sel selects the bytes of the word, store data is
 * replicated into every lane so that the selected lane always carries it.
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

    logic        is_load;
    logic        is_store;
    logic [1:0]  size;            // 0: byte, 1: halfword, 2: word
    logic        sign_extend;
    logic [31:0] address;
    logic [1:0]  byte_offset;
    logic        misaligned;

    assign address     = rd_data_in;
    assign byte_offset = address[1:0];

    always_comb begin
        is_load     = 1'b0;
        is_store    = 1'b0;
        size        = 2'd2;
        sign_extend = 1'b0;
        case (instruction_in.op)
            op::LB:  begin is_load  = 1'b1; size = 2'd0; sign_extend = 1'b1; end
            op::LH:  begin is_load  = 1'b1; size = 2'd1; sign_extend = 1'b1; end
            op::LW:  begin is_load  = 1'b1; size = 2'd2;                     end
            op::LBU: begin is_load  = 1'b1; size = 2'd0;                     end
            op::LHU: begin is_load  = 1'b1; size = 2'd1;                     end
            op::SB:  begin is_store = 1'b1; size = 2'd0;                     end
            op::SH:  begin is_store = 1'b1; size = 2'd1;                     end
            op::SW:  begin is_store = 1'b1; size = 2'd2;                     end
            default: ;
        endcase
    end

    always_comb begin
        case (size)
            2'd0:    misaligned = 1'b0;
            2'd1:    misaligned = byte_offset[0];
            default: misaligned = (byte_offset != 2'b0);
        endcase
    end

    logic input_valid;
    logic memory_access;   // a well-formed load/store is waiting in this stage
    logic flush;           // the Writeback Stage redirects the program in this cycle

    assign input_valid   = (status_forwards_in == pipeline_status::VALID);
    assign memory_access = input_valid && (is_load || is_store) && !misaligned;
    assign flush         = (status_backwards_in == pipeline_status::JUMP);

    // --------------------------------------------------------------------------------------------
    // |                                        Wishbone                                          |
    // --------------------------------------------------------------------------------------------

    logic [3:0] byte_select;

    always_comb begin
        case (size)
            2'd0:    byte_select = 4'b0001 << byte_offset;
            2'd1:    byte_select = 4'b0011 << byte_offset;
            default: byte_select = 4'b1111;
        endcase
    end

    // Never start a transfer for an instruction that is flushed in the same cycle.
    logic request;
    assign request = memory_access && !flush;

    assign wb.cyc      = request;
    assign wb.stb      = request;
    assign wb.adr      = {2'b0, address[31:2]};
    assign wb.sel      = byte_select;
    assign wb.we       = request && is_store;
    // Shift the store data into the addressed byte lane(s); sel marks the valid lanes.
    assign wb.dat_mosi = source_data_in << {byte_offset, 3'b000};

    // Pick the addressed byte/halfword out of the word and extend it.
    logic [7:0]  load_byte;
    logic [15:0] load_halfword;
    logic [31:0] load_data;

    assign load_byte     = wb.dat_miso[{byte_offset, 3'b000} +: 8];
    assign load_halfword = wb.dat_miso[{byte_offset[1], 4'b0000} +: 16];

    always_comb begin
        case (size)
            2'd0:    load_data = {{24{sign_extend & load_byte[7]}},      load_byte};
            2'd1:    load_data = {{16{sign_extend & load_halfword[15]}}, load_halfword};
            default: load_data = wb.dat_miso;
        endcase
    end

    logic transfer_done;   // the slave answered in this cycle
    assign transfer_done = wb.ack || wb.err;

    // --------------------------------------------------------------------------------------------
    // |                                     Stage result                                         |
    // --------------------------------------------------------------------------------------------

    logic [31:0] rd_data;
    assign rd_data = is_load ? load_data : rd_data_in;

    pipeline_status::forwards_t result_status;  // status of the instruction when it leaves

    always_comb begin
        if (!input_valid) begin
            result_status = status_forwards_in;
        end
        else if ((is_load || is_store) && misaligned) begin
            result_status = is_load ? pipeline_status::LOAD_MISALIGNED
                                    : pipeline_status::STORE_MISALIGNED;
        end
        else if (request && wb.err) begin
            result_status = is_load ? pipeline_status::LOAD_FAULT
                                    : pipeline_status::STORE_FAULT;
        end
        else begin
            result_status = pipeline_status::VALID;
        end
    end

    logic waiting;         // transfer started but not answered yet
    assign waiting = request && !transfer_done;

    // --------------------------------------------------------------------------------------------
    // |                                       Forwarding                                         |
    // --------------------------------------------------------------------------------------------

    logic csr_instruction;

    always_comb begin
        case (instruction_in.op)
            op::CSRRW, op::CSRRS, op::CSRRC,
            op::CSRRWI, op::CSRRSI, op::CSRRCI: csr_instruction = 1'b1;
            default:                            csr_instruction = 1'b0;
        endcase
    end

    // The destination is announced as soon as a valid instruction is here; the data is valid
    // once the instruction is done without exception (a load: when the slave acknowledges).
    always_comb begin
        forwarding_out.address    = input_valid ? instruction_in.rd_address : 5'b0;
        forwarding_out.data       = rd_data;
        forwarding_out.data_valid = !csr_instruction && !waiting
                                 && (result_status == pipeline_status::VALID);
    end

    // --------------------------------------------------------------------------------------------
    // |                                    Backwards status                                      |
    // --------------------------------------------------------------------------------------------

    // JUMP from Writeback wins; a STALL (never sent by Writeback, kept for protocol
    // completeness) is only passed on if we hold a real instruction.
    always_comb begin
        if (status_backwards_in == pipeline_status::JUMP) begin
            status_backwards_out = pipeline_status::JUMP;
        end
        else if (status_backwards_in == pipeline_status::STALL) begin
            status_backwards_out = (status_forwards_in == pipeline_status::BUBBLE)
                                 ? pipeline_status::READY : pipeline_status::STALL;
        end
        else if (waiting) begin
            status_backwards_out = pipeline_status::STALL;
        end
        else begin
            status_backwards_out = pipeline_status::READY;
        end
    end

    assign jump_address_backwards_out = jump_address_backwards_in;

    // --------------------------------------------------------------------------------------------
    // |                                    Output registers                                      |
    // --------------------------------------------------------------------------------------------

    always_ff @(posedge clk) begin
        if (rst) begin
            source_data_reg_out          <= 32'b0;
            rd_data_reg_out              <= 32'b0;
            instruction_reg_out          <= instruction::NOP;
            program_counter_reg_out      <= 32'b0;
            next_program_counter_reg_out <= 32'b0;
            status_forwards_out          <= pipeline_status::BUBBLE;
        end
        else begin
            case (status_backwards_in)
                pipeline_status::JUMP: begin
                    status_forwards_out <= pipeline_status::BUBBLE;
                end
                pipeline_status::STALL: begin
                    // The Writeback Stage never stalls; kept for protocol completeness.
                end
                default: begin // READY
                    if (waiting) begin
                        status_forwards_out <= pipeline_status::BUBBLE;
                    end
                    else begin
                        source_data_reg_out          <= source_data_in;
                        rd_data_reg_out              <= rd_data;
                        instruction_reg_out          <= instruction_in;
                        program_counter_reg_out      <= program_counter_in;
                        next_program_counter_reg_out <= next_program_counter_in;
                        status_forwards_out          <= result_status;
                    end
                end
            endcase
        end
    end

endmodule
