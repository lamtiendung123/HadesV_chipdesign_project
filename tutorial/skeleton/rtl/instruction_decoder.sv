/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: instruction_decoder.sv  -  TUTORIAL SKELETON, Exercise 4 (see tutorial/WORKBOOK.md)
 *
 * Combinational RV32I + Zicsr decoder (Instruction Guide 5.2.1, Appendix A).
 * Answer Q4.1 - Q4.5 in the workbook before you start.
 *
 * Check: make test/sv/diff_instruction_decoder
 *        (all 4096 CSR addresses x 6 CSR instructions + 200 000 random words against
 *         ref_instruction_decoder; it prints a per-op / per-field mismatch summary)
 */



module instruction_decoder (
    input  logic [31:0]   instruction_in,
    output instruction::t instruction_out
);

    // --------------------------------------------------------------------------------------------
    // |                                Fields and immediates                                     |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex4): slice rd [11:7], rs1 [19:15], rs2 [24:20], csr [31:20].
    // TODO(Ex4): build the I, S, B, U, J immediates (sign extended) and the zero-extended uimm
    //            for CSRR*I. Draw the B and J bit shuffles on paper first.

    // --------------------------------------------------------------------------------------------
    // |                                   CSR legality check                                     |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex4, Q4.2): a function csr_implemented(address) for the CSRs of defines/csr.sv,
    //            minus the ones that must not exist in a machine-mode-only core.
    //            A legal access = implemented AND NOT (writes AND address[11:10] == 2'b11).
    //            When does CSRRS/CSRRC/CSRRSI/CSRRCI count as a write?

    // --------------------------------------------------------------------------------------------
    // |                                     Decoding table                                       |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex4, Q4.1, Q4.3, Q4.4, Q4.5): one always_comb with a casez over the whole word, one
    //            row per instruction, e.g.
    //   32'b????????????????????_?????_0110111: instruction_out = ... LUI ...
    //   32'b0100000_?????_?????_101_?????_0010011: instruction_out = ... SRAI ...
    //   default: instruction_out = ... ILLEGAL ...
    //            Unused register addresses must be 0 (Q4.1).

    // TODO: Delete the following line and implement this module.
    ref_instruction_decoder golden(.*);

endmodule
