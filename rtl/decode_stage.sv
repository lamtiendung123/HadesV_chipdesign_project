/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: decode_stage.sv
 *
 * Decode Stage (Exercise 3): instruction decoder + register file + forwarding unit.
 *
 *   instruction_in, program_counter_in : raw instruction word and its address (from Fetch)
 *   exe/mem/wb_forwarding_in           : results still in flight in the later stages
 *   rs1/rs2_data_reg_out               : source operands, forwarded if necessary (registered)
 *   instruction_reg_out                : decoded instruction                       (registered)
 *   program_counter_reg_out            : address of instruction_reg_out           (registered)
 *   status_forwards_out                : VALID / BUBBLE / ILLEGAL_INSTRUCTION / ECALL / EBREAK,
 *                                        or the error received from Fetch          (registered)
 *   status_backwards_out               : STALL while an operand is not available yet
 *
 * Register writes: the Writeback Stage owns the architectural write, but the register file
 * lives here. wb_forwarding_in is therefore also the register file write port.
 *
 * Forwarding priority (youngest producer first): x0 -> Execute -> Memory -> Writeback ->
 * register file. If the youngest producer of a source register has no data yet
 * (data_valid == 0, e.g. a load in Execute or a CSR read), the stage stalls: it sends STALL
 * to Fetch and a BUBBLE to Execute until the value arrives.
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
    // |                                   Instruction decoder                                    |
    // --------------------------------------------------------------------------------------------

    instruction::t decoded;

    instruction_decoder decoder (
        .instruction_in(instruction_in),
        .instruction_out(decoded)
    );

    // --------------------------------------------------------------------------------------------
    // |                                      Register file                                       |
    // --------------------------------------------------------------------------------------------

    logic [31:0] register_rs1_data;
    logic [31:0] register_rs2_data;

    register_file registers (
        .clk(clk),
        .rst(rst),
        .read_address1(decoded.rs1_address),
        .read_data1(register_rs1_data),
        .read_address2(decoded.rs2_address),
        .read_data2(register_rs2_data),
        .write_address(wb_forwarding_in.address),
        .write_data(wb_forwarding_in.data),
        .write_enable(wb_forwarding_in.data_valid)
    );

    // --------------------------------------------------------------------------------------------
    // |                                     Forwarding unit                                      |
    // --------------------------------------------------------------------------------------------

    // Result of one operand lookup: the value and whether it is available in this cycle.
    typedef struct packed {
        logic        valid;
        logic [31:0] data;
    } operand_t;

    function automatic operand_t forward(
        input logic [4:0]   address,
        input logic [31:0]  register_data,
        input forwarding::t exe,
        input forwarding::t mem,
        input forwarding::t wb
    );
        operand_t operand;
        if (address == 5'b0) begin
            operand = '{valid: 1'b1, data: 32'b0};
        end
        else if (exe.address == address) begin
            operand = '{valid: exe.data_valid, data: exe.data};
        end
        else if (mem.address == address) begin
            operand = '{valid: mem.data_valid, data: mem.data};
        end
        else if (wb.address == address) begin
            operand = '{valid: wb.data_valid, data: wb.data};
        end
        else begin
            operand = '{valid: 1'b1, data: register_data};
        end
        return operand;
    endfunction

    operand_t rs1;
    operand_t rs2;

    assign rs1 = forward(decoded.rs1_address, register_rs1_data,
                         exe_forwarding_in, mem_forwarding_in, wb_forwarding_in);
    assign rs2 = forward(decoded.rs2_address, register_rs2_data,
                         exe_forwarding_in, mem_forwarding_in, wb_forwarding_in);

    // --------------------------------------------------------------------------------------------
    // |                                    Hazard detection                                      |
    // --------------------------------------------------------------------------------------------

    // Exceptions detected by the decoder (they need no operands, so they never stall).
    pipeline_status::forwards_t decode_status;

    always_comb begin
        case (decoded.op)
            op::ILLEGAL: decode_status = pipeline_status::ILLEGAL_INSTRUCTION;
            op::ECALL:   decode_status = pipeline_status::ECALL;
            op::EBREAK:  decode_status = pipeline_status::EBREAK;
            default:     decode_status = pipeline_status::VALID;
        endcase
    end

    logic input_valid;
    logic input_bubble;
    logic operands_missing;

    assign input_valid      = (status_forwards_in == pipeline_status::VALID);
    assign input_bubble     = (status_forwards_in == pipeline_status::BUBBLE);
    assign operands_missing = input_valid
                           && (decode_status == pipeline_status::VALID)
                           && !(rs1.valid && rs2.valid);

    // --------------------------------------------------------------------------------------------
    // |                                    Backwards status                                      |
    // --------------------------------------------------------------------------------------------

    // A JUMP from a later stage always wins and is passed on without delay. A STALL is passed on
    // only if we hold a real instruction: a BUBBLE in front of a stalled stage may be refilled
    // by Fetch while our output register stays frozen ("bubble squeezing").
    always_comb begin
        if (status_backwards_in == pipeline_status::JUMP) begin
            status_backwards_out = pipeline_status::JUMP;
        end
        else if (status_backwards_in == pipeline_status::STALL) begin
            status_backwards_out = input_bubble ? pipeline_status::READY : pipeline_status::STALL;
        end
        else if (operands_missing) begin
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
            rs1_data_reg_out        <= 32'b0;
            rs2_data_reg_out        <= 32'b0;
            program_counter_reg_out <= 32'b0;
            instruction_reg_out     <= instruction::NOP;
            status_forwards_out     <= pipeline_status::BUBBLE;
        end
        else begin
            case (status_backwards_in)
                pipeline_status::JUMP: begin
                    // A later stage redirects the program: drop the instruction we hold.
                    status_forwards_out <= pipeline_status::BUBBLE;
                end
                pipeline_status::STALL: begin
                    // Keep all outputs for the stalled Execute Stage.
                end
                default: begin // READY
                    if (input_valid) begin
                        if (operands_missing) begin
                            // Wait for the operand; Fetch holds the instruction for us.
                            status_forwards_out <= pipeline_status::BUBBLE;
                        end
                        else begin
                            rs1_data_reg_out        <= rs1.data;
                            rs2_data_reg_out        <= rs2.data;
                            program_counter_reg_out <= program_counter_in;
                            instruction_reg_out     <= decoded;
                            status_forwards_out     <= decode_status;
                        end
                    end
                    else begin
                        // BUBBLE or an exception from Fetch: pass status and address along.
                        program_counter_reg_out <= program_counter_in;
                        instruction_reg_out     <= instruction::NOP;
                        status_forwards_out     <= status_forwards_in;
                    end
                end
            endcase
        end
    end

endmodule
