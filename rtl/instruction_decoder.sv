/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: instruction_decoder.sv
 *
 * Purely combinational RV32I + Zicsr instruction decoder (Exercise 4).
 *
 *   instruction_in  : raw 32-bit instruction word from memory
 *   instruction_out : decoded instruction (instruction::t)
 *                       op          - operation, op::ILLEGAL for anything unsupported
 *                       rd_address  - destination register, 0 if the op writes no register
 *                       rs1_address - first source register, 0 if not used
 *                       rs2_address - second source register, 0 if not used
 *                       csr         - CSR address (CSR instructions only)
 *                       immediate   - sign-extended immediate (zero-extended uimm for CSR*I)
 *
 * Unused register fields of legal instructions are forced to 0 so that the forwarding unit
 * never sees a false dependency (x0 is always available). The csr field always carries
 * instruction bits [31:20]; it only means something for CSR instructions.
 *
 * Illegal instructions: unknown encodings, accesses to CSRs that do not exist in a machine-mode
 * only core (including medeleg, mideleg and mcounteren, which the privileged spec says should
 * not exist without S/U-mode) and writes to read-only CSRs (address[11:10] == 2'b11) decode as
 * op::ILLEGAL. They keep rd/rs1/csr from the encoding (as the golden reference does); the
 * Decode Stage turns them into an ILLEGAL_INSTRUCTION exception, so the fields are never used.
 */



module instruction_decoder (
    input  logic [31:0]   instruction_in,
    output instruction::t instruction_out
);

    // --------------------------------------------------------------------------------------------
    // |                                      Field slicing                                       |
    // --------------------------------------------------------------------------------------------

    logic [4:0]  rd;
    logic [4:0]  rs1;
    logic [4:0]  rs2;
    logic [11:0] csr_address;

    assign rd          = instruction_in[11:7];
    assign rs1         = instruction_in[19:15];
    assign rs2         = instruction_in[24:20];
    assign csr_address = instruction_in[31:20];

    // --------------------------------------------------------------------------------------------
    // |                                       Immediates                                         |
    // --------------------------------------------------------------------------------------------

    logic [31:0] imm_i;   // loads, JALR, OP-IMM
    logic [31:0] imm_s;   // stores
    logic [31:0] imm_b;   // branches
    logic [31:0] imm_u;   // LUI, AUIPC
    logic [31:0] imm_j;   // JAL
    logic [31:0] imm_csr; // CSRR*I (uimm, zero extended)

    assign imm_i   = {{21{instruction_in[31]}}, instruction_in[30:20]};
    assign imm_s   = {{21{instruction_in[31]}}, instruction_in[30:25], instruction_in[11:7]};
    assign imm_b   = {{20{instruction_in[31]}}, instruction_in[7], instruction_in[30:25],
                      instruction_in[11:8], 1'b0};
    assign imm_u   = {instruction_in[31:12], 12'b0};
    assign imm_j   = {{12{instruction_in[31]}}, instruction_in[19:12], instruction_in[20],
                      instruction_in[30:21], 1'b0};
    assign imm_csr = {27'b0, instruction_in[19:15]};

    // --------------------------------------------------------------------------------------------
    // |                                   CSR legality check                                     |
    // --------------------------------------------------------------------------------------------

    // True if the CSR address is one of the CSRs listed in defines/csr.sv.
    function automatic logic csr_implemented(input logic [11:0] address);
        casez (address)
            12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15,   // mvendorid .. mconfigptr (read-only)
            12'h300, 12'h301, 12'h304, 12'h305, 12'h310,   // mstatus misa mie mtvec mstatush
            12'h340, 12'h341, 12'h342, 12'h343, 12'h344,   // mscratch mepc mcause mtval mip
            12'hB00, 12'hB02, 12'hB80, 12'hB82,            // mcycle minstret mcycleh minstreth
            12'hB03, 12'hB83, 12'h323,                     // mhpmcounter3, mhpmcounter3h, mhpmevent3
            12'b1011_0000_01??, 12'b1011_0000_1???,        // mhpmcounter4   .. mhpmcounter15
            12'b1011_0001_????,                            // mhpmcounter16  .. mhpmcounter31
            12'b1011_1000_01??, 12'b1011_1000_1???,        // mhpmcounter4h  .. mhpmcounter15h
            12'b1011_1001_????,                            // mhpmcounter16h .. mhpmcounter31h
            12'b0011_0010_01??, 12'b0011_0010_1???,        // mhpmevent4     .. mhpmevent15
            12'b0011_0011_????:                            // mhpmevent16    .. mhpmevent31
                return 1'b1;
            default:
                return 1'b0;
        endcase
    endfunction

    // A CSR access is legal if the CSR exists and, when the instruction writes it,
    // the CSR is not read-only (CSR address bits [11:10] == 2'b11 mark read-only CSRs).
    function automatic logic csr_access_legal(input logic [11:0] address, input logic writes);
        return csr_implemented(address) && !(writes && address[11:10] == 2'b11);
    endfunction

    // CSRRW/CSRRWI always write. CSRRS/CSRRC and CSRRSI/CSRRCI only write if the rs1 field
    // (register number or uimm, both in bits [19:15]) is not zero.
    logic csr_set_clear_writes;
    assign csr_set_clear_writes = (rs1 != 5'b0);

    // --------------------------------------------------------------------------------------------
    // |                                     Decoding table                                       |
    // --------------------------------------------------------------------------------------------

    // Builds the output struct so that every table row below fits on one line.
    function automatic instruction::t fields(
        input op::t        operation,
        input logic [4:0]  rd_address,
        input logic [4:0]  rs1_address,
        input logic [4:0]  rs2_address,
        input logic [31:0] immediate
    );
        instruction::t decoded;
        decoded.op          = operation;
        decoded.rd_address  = rd_address;
        decoded.rs1_address = rs1_address;
        decoded.rs2_address = rs2_address;
        decoded.csr         = csr::t'(csr_address);
        decoded.immediate   = immediate;
        return decoded;
    endfunction

    instruction::t illegal;
    assign illegal = fields(op::ILLEGAL, rd, rs1, 5'b0, 32'b0);

    // Shift amount of SLLI/SRLI/SRAI (bits [31:25] only select the shift type).
    logic [31:0] imm_shamt;
    assign imm_shamt = {27'b0, instruction_in[24:20]};

    always_comb begin
        casez (instruction_in)
            // ---------------------------------------------------------------- U-type / jumps
            32'b????????????????????_?????_0110111:   instruction_out = fields(op::LUI,   rd, 5'b0, 5'b0, imm_u);
            32'b????????????????????_?????_0010111:   instruction_out = fields(op::AUIPC, rd, 5'b0, 5'b0, imm_u);
            32'b????????????????????_?????_1101111:   instruction_out = fields(op::JAL,   rd, 5'b0, 5'b0, imm_j);
            32'b????????????_?????_000_?????_1100111: instruction_out = fields(op::JALR,  rd, rs1,  5'b0, imm_i);

            // ---------------------------------------------------------------- Branches
            32'b???????_?????_?????_000_?????_1100011: instruction_out = fields(op::BEQ,  5'b0, rs1, rs2, imm_b);
            32'b???????_?????_?????_001_?????_1100011: instruction_out = fields(op::BNE,  5'b0, rs1, rs2, imm_b);
            32'b???????_?????_?????_100_?????_1100011: instruction_out = fields(op::BLT,  5'b0, rs1, rs2, imm_b);
            32'b???????_?????_?????_101_?????_1100011: instruction_out = fields(op::BGE,  5'b0, rs1, rs2, imm_b);
            32'b???????_?????_?????_110_?????_1100011: instruction_out = fields(op::BLTU, 5'b0, rs1, rs2, imm_b);
            32'b???????_?????_?????_111_?????_1100011: instruction_out = fields(op::BGEU, 5'b0, rs1, rs2, imm_b);

            // ---------------------------------------------------------------- Loads
            32'b????????????_?????_000_?????_0000011: instruction_out = fields(op::LB,  rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_001_?????_0000011: instruction_out = fields(op::LH,  rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_010_?????_0000011: instruction_out = fields(op::LW,  rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_100_?????_0000011: instruction_out = fields(op::LBU, rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_101_?????_0000011: instruction_out = fields(op::LHU, rd, rs1, 5'b0, imm_i);

            // ---------------------------------------------------------------- Stores
            32'b???????_?????_?????_000_?????_0100011: instruction_out = fields(op::SB, 5'b0, rs1, rs2, imm_s);
            32'b???????_?????_?????_001_?????_0100011: instruction_out = fields(op::SH, 5'b0, rs1, rs2, imm_s);
            32'b???????_?????_?????_010_?????_0100011: instruction_out = fields(op::SW, 5'b0, rs1, rs2, imm_s);

            // ---------------------------------------------------------------- Register-immediate ALU
            32'b????????????_?????_000_?????_0010011:  instruction_out = fields(op::ADDI,  rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_010_?????_0010011:  instruction_out = fields(op::SLTI,  rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_011_?????_0010011:  instruction_out = fields(op::SLTIU, rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_100_?????_0010011:  instruction_out = fields(op::XORI,  rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_110_?????_0010011:  instruction_out = fields(op::ORI,   rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_111_?????_0010011:  instruction_out = fields(op::ANDI,  rd, rs1, 5'b0, imm_i);
            32'b0000000_?????_?????_001_?????_0010011: instruction_out = fields(op::SLLI,  rd, rs1, 5'b0, imm_shamt);
            32'b0000000_?????_?????_101_?????_0010011: instruction_out = fields(op::SRLI,  rd, rs1, 5'b0, imm_shamt);
            32'b0100000_?????_?????_101_?????_0010011: instruction_out = fields(op::SRAI,  rd, rs1, 5'b0, imm_shamt);

            // ---------------------------------------------------------------- Register-register ALU
            32'b0000000_?????_?????_000_?????_0110011: instruction_out = fields(op::ADD,  rd, rs1, rs2, 32'b0);
            32'b0100000_?????_?????_000_?????_0110011: instruction_out = fields(op::SUB,  rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_001_?????_0110011: instruction_out = fields(op::SLL,  rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_010_?????_0110011: instruction_out = fields(op::SLT,  rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_011_?????_0110011: instruction_out = fields(op::SLTU, rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_100_?????_0110011: instruction_out = fields(op::XOR,  rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_101_?????_0110011: instruction_out = fields(op::SRL,  rd, rs1, rs2, 32'b0);
            32'b0100000_?????_?????_101_?????_0110011: instruction_out = fields(op::SRA,  rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_110_?????_0110011: instruction_out = fields(op::OR,   rd, rs1, rs2, 32'b0);
            32'b0000000_?????_?????_111_?????_0110011: instruction_out = fields(op::AND,  rd, rs1, rs2, 32'b0);

            // ---------------------------------------------------------------- Fences
            32'b????????????_?????_000_?????_0001111: instruction_out = fields(op::FENCE,   rd, rs1, 5'b0, imm_i);
            32'b????????????_?????_001_?????_0001111: instruction_out = fields(op::FENCE_I, rd, rs1, 5'b0, imm_i);

            // ---------------------------------------------------------------- System (exact encodings)
            32'b000000000000_00000_000_00000_1110011: instruction_out = fields(op::ECALL,  5'b0, 5'b0, 5'b0, 32'b0);
            32'b000000000001_00000_000_00000_1110011: instruction_out = fields(op::EBREAK, 5'b0, 5'b0, 5'b0, 32'b0);
            32'b001100000010_00000_000_00000_1110011: instruction_out = fields(op::MRET,   5'b0, 5'b0, 5'b0, 32'b0);
            32'b000100000101_00000_000_00000_1110011: instruction_out = fields(op::WFI,    5'b0, 5'b0, 5'b0, 32'b0);

            // ---------------------------------------------------------------- Zicsr
            32'b????????????_?????_001_?????_1110011:
                instruction_out = csr_access_legal(csr_address, 1'b1)
                                ? fields(op::CSRRW,  rd, rs1,  5'b0, 32'b0)   : illegal;
            32'b????????????_?????_010_?????_1110011:
                instruction_out = csr_access_legal(csr_address, csr_set_clear_writes)
                                ? fields(op::CSRRS,  rd, rs1,  5'b0, 32'b0)   : illegal;
            32'b????????????_?????_011_?????_1110011:
                instruction_out = csr_access_legal(csr_address, csr_set_clear_writes)
                                ? fields(op::CSRRC,  rd, rs1,  5'b0, 32'b0)   : illegal;
            32'b????????????_?????_101_?????_1110011:
                instruction_out = csr_access_legal(csr_address, 1'b1)
                                ? fields(op::CSRRWI, rd, 5'b0, 5'b0, imm_csr) : illegal;
            32'b????????????_?????_110_?????_1110011:
                instruction_out = csr_access_legal(csr_address, csr_set_clear_writes)
                                ? fields(op::CSRRSI, rd, 5'b0, 5'b0, imm_csr) : illegal;
            32'b????????????_?????_111_?????_1110011:
                instruction_out = csr_access_legal(csr_address, csr_set_clear_writes)
                                ? fields(op::CSRRCI, rd, 5'b0, 5'b0, imm_csr) : illegal;

            default: instruction_out = illegal;
        endcase
    end

endmodule
