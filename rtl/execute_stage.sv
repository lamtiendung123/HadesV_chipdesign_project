/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: execute_stage.sv
 *
 * Execute Stage (Exercise 5): ALU, branch comparison, jump/branch target calculation.
 *
 *   rs1/rs2_data_in, instruction_in, program_counter_in : operands and decoded instruction
 *   rd_data_reg_out              : ALU result / link address / memory address (loads, stores)
 *   source_data_reg_out          : store data (rs2) or CSR operand (rs1 or uimm)
 *   next_program_counter_reg_out : branch/jump target if taken, else PC + 4
 *   forwarding_out               : result of the instruction in this stage (combinational)
 *   status_forwards_out          : VALID / BUBBLE / FETCH_MISALIGNED or the incoming error
 *   status_backwards_out         : JUMP for taken branches and jumps (unless a later stage
 *                                  already sends STALL or JUMP, which take precedence)
 *
 * Branches and jumps are resolved here, so a taken branch costs two bubbles (the instructions
 * in Fetch and Decode are flushed). A target that is not 4-byte aligned raises
 * FETCH_MISALIGNED on the branch/jump itself; Fetch is redirected anyway (like the golden
 * reference does) because the Writeback Stage traps on the jump before anything fetched from
 * the bad target can commit.
 *
 * JALR clears bit 0 of its target as the RISC-V ISA requires. (The golden reference does not,
 * and raises FETCH_MISALIGNED for odd rs1 + imm instead; compilers never produce that case.)
 *
 * A STALL from the Memory Stage is only passed on if this stage holds a real instruction. If
 * the input is a BUBBLE, Decode may refill it while the output register stays frozen
 * ("bubble squeezing", allowed by Section 6.1.2 of the Instruction Guide).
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

    logic [31:0] immediate;
    logic [31:0] pc_plus_4;
    logic [31:0] rd_data;          // result written to rd (or memory address for loads/stores)
    logic        rd_data_known;    // result can be forwarded from this stage already

    assign immediate = instruction_in.immediate;
    assign pc_plus_4 = program_counter_in + 32'd4;

    always_comb begin
        rd_data_known = 1'b1;
        case (instruction_in.op)
            op::LUI:   rd_data = immediate;
            op::AUIPC: rd_data = program_counter_in + immediate;

            op::JAL,
            op::JALR:  rd_data = pc_plus_4;   // link address

            // Branches write no register; the comparison result is kept in rd_data so it
            // shows up in waveforms (the golden reference does the same).
            op::BEQ, op::BNE, op::BLT, op::BGE, op::BLTU, op::BGEU: begin
                rd_data       = {31'b0, jump_taken};
                rd_data_known = 1'b0;
            end

            op::ADDI:  rd_data = rs1_data_in + immediate;
            op::SLTI:  rd_data = {31'b0, $signed(rs1_data_in) < $signed(immediate)};
            op::SLTIU: rd_data = {31'b0, rs1_data_in < immediate};
            op::XORI:  rd_data = rs1_data_in ^ immediate;
            op::ORI:   rd_data = rs1_data_in | immediate;
            op::ANDI:  rd_data = rs1_data_in & immediate;
            op::SLLI:  rd_data = rs1_data_in << immediate[4:0];
            op::SRLI:  rd_data = rs1_data_in >> immediate[4:0];
            op::SRAI:  rd_data = $signed(rs1_data_in) >>> immediate[4:0];

            op::ADD:   rd_data = rs1_data_in + rs2_data_in;
            op::SUB:   rd_data = rs1_data_in - rs2_data_in;
            op::SLL:   rd_data = rs1_data_in << rs2_data_in[4:0];
            op::SLT:   rd_data = {31'b0, $signed(rs1_data_in) < $signed(rs2_data_in)};
            op::SLTU:  rd_data = {31'b0, rs1_data_in < rs2_data_in};
            op::XOR:   rd_data = rs1_data_in ^ rs2_data_in;
            op::SRL:   rd_data = rs1_data_in >> rs2_data_in[4:0];
            op::SRA:   rd_data = $signed(rs1_data_in) >>> rs2_data_in[4:0];
            op::OR:    rd_data = rs1_data_in | rs2_data_in;
            op::AND:   rd_data = rs1_data_in & rs2_data_in;

            // Memory accesses: the "result" of this stage is the effective address.
            op::LB, op::LH, op::LW, op::LBU, op::LHU: begin
                rd_data       = rs1_data_in + immediate;
                rd_data_known = 1'b0; // loaded value arrives in the Memory Stage
            end
            op::SB, op::SH, op::SW:
                rd_data = rs1_data_in + immediate;

            // CSR reads complete in the Writeback Stage.
            op::CSRRW, op::CSRRS, op::CSRRC, op::CSRRWI, op::CSRRSI, op::CSRRCI: begin
                rd_data       = 32'b0;
                rd_data_known = 1'b0;
            end

            // No register result (branches, stores, fences, system instructions). rd is 0 for
            // most of them; FENCE/FENCE.I keep their reserved rd field, so make sure it is
            // never mistaken for a pending write.
            default: begin
                rd_data       = 32'b0;
                rd_data_known = 1'b0;
            end
        endcase
    end

    // Operand for stores (data) and CSR instructions (write value).
    logic [31:0] source_data;

    always_comb begin
        case (instruction_in.op)
            op::CSRRW, op::CSRRS, op::CSRRC:    source_data = rs1_data_in;
            op::CSRRWI, op::CSRRSI, op::CSRRCI: source_data = immediate;
            default:                            source_data = rs2_data_in;
        endcase
    end

    // --------------------------------------------------------------------------------------------
    // |                                  Branches and jumps                                      |
    // --------------------------------------------------------------------------------------------

    logic        jump_taken;
    logic [31:0] jump_target;

    always_comb begin
        jump_target = program_counter_in + immediate;
        case (instruction_in.op)
            op::JAL:  jump_taken = 1'b1;
            op::JALR: begin
                jump_taken  = 1'b1;
                jump_target = (rs1_data_in + immediate) & ~32'd1;
            end
            op::BEQ:  jump_taken = (rs1_data_in == rs2_data_in);
            op::BNE:  jump_taken = (rs1_data_in != rs2_data_in);
            op::BLT:  jump_taken = ($signed(rs1_data_in) <  $signed(rs2_data_in));
            op::BGE:  jump_taken = ($signed(rs1_data_in) >= $signed(rs2_data_in));
            op::BLTU: jump_taken = (rs1_data_in <  rs2_data_in);
            op::BGEU: jump_taken = (rs1_data_in >= rs2_data_in);
            default:  jump_taken = 1'b0;
        endcase
    end

    logic input_valid;
    logic input_bubble;
    logic misaligned;      // taken branch/jump to an address that is not 4-byte aligned
    logic redirect;        // this instruction redirects Fetch

    assign input_valid  = (status_forwards_in == pipeline_status::VALID);
    assign input_bubble = (status_forwards_in == pipeline_status::BUBBLE);
    assign misaligned   = jump_taken && (jump_target[1:0] != 2'b0);
    assign redirect     = input_valid && jump_taken;

    logic [31:0] next_program_counter;
    assign next_program_counter = redirect ? jump_target : pc_plus_4;

    // --------------------------------------------------------------------------------------------
    // |                                       Forwarding                                         |
    // --------------------------------------------------------------------------------------------

    // A jump to a misaligned target will trap, so its link value must never be consumed.
    always_comb begin
        forwarding_out.address    = input_valid ? instruction_in.rd_address : 5'b0;
        forwarding_out.data       = rd_data;
        forwarding_out.data_valid = rd_data_known && !misaligned;
    end

    // --------------------------------------------------------------------------------------------
    // |                                    Backwards status                                      |
    // --------------------------------------------------------------------------------------------

    always_comb begin
        if (status_backwards_in == pipeline_status::JUMP) begin
            // A later stage jumps: it takes precedence over our own jump.
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = jump_address_backwards_in;
        end
        else if (status_backwards_in == pipeline_status::STALL) begin
            // Only a real instruction has to wait; a bubble may be overwritten.
            status_backwards_out       = input_bubble ? pipeline_status::READY : pipeline_status::STALL;
            jump_address_backwards_out = jump_address_backwards_in;
        end
        else if (redirect) begin
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = jump_target;
        end
        else begin
            status_backwards_out       = pipeline_status::READY;
            jump_address_backwards_out = jump_address_backwards_in;
        end
    end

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
                    // Keep all outputs for the stalled Memory Stage.
                end
                default: begin // READY
                    source_data_reg_out          <= source_data;
                    rd_data_reg_out              <= rd_data;
                    instruction_reg_out          <= instruction_in;
                    program_counter_reg_out      <= program_counter_in;
                    next_program_counter_reg_out <= next_program_counter;
                    if (input_valid && misaligned) begin
                        status_forwards_out <= pipeline_status::FETCH_MISALIGNED;
                    end
                    else begin
                        status_forwards_out <= status_forwards_in;
                    end
                end
            endcase
        end
    end

endmodule
