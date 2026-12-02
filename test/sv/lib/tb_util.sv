/* ---------------------------------------------------------------------
 * File: tb_util.sv
 *
 * Helpers shared by the differential testbenches in test/sv/diff_*.sv.
 * Those testbenches drive the module under test (rtl/) and the matching golden reference
 * (ref/) with the same random stimulus and compare all outputs every clock cycle.
 * ---------------------------------------------------------------------
 */



/*verilator lint_off UNUSED*/

package tb_util;

    // CSR addresses used by the random generators: every implemented CSR plus some that
    // do not exist in HaDes-V (they must decode as illegal instructions).
    localparam int NUM_CSR_ADDRESSES = 30;
    localparam logic [11:0] CSR_ADDRESSES [NUM_CSR_ADDRESSES] = '{
        12'h300, 12'h304, 12'h305, 12'h340, 12'h341, 12'h342, 12'h344,  // writable / mip
        12'hB00, 12'hB80, 12'hB02, 12'hB82,                             // counters
        12'h301, 12'h302, 12'h303, 12'h306, 12'h310, 12'h343,           // read-only zero
        12'hB03, 12'hB9F, 12'h323, 12'h33F,                             // hpm counters/events
        12'hF11, 12'hF12, 12'hF13, 12'hF14, 12'hF15,                    // read-only CSRs
        12'hC00, 12'h320, 12'hB01, 12'h7B0                              // not implemented
    };

    function automatic logic [11:0] random_csr_address();
        if ($urandom_range(0, 9) == 0) begin
            return 12'($urandom());
        end
        return CSR_ADDRESSES[$urandom_range(0, NUM_CSR_ADDRESSES - 1)];
    endfunction

    function automatic logic [4:0] random_register(input bit few_registers);
        return few_registers ? 5'($urandom_range(0, 7)) : 5'($urandom_range(0, 31));
    endfunction

    // Random 32-bit instruction word, biased towards legal RV32I/Zicsr encodings.
    // few_registers = 1 limits register numbers to x0..x7 to provoke data hazards.
    function automatic logic [31:0] random_instruction(input bit few_registers);
        logic [31:0] w;
        logic [4:0]  rd;
        logic [4:0]  rs1;
        logic [4:0]  rs2;
        logic [2:0]  funct3;
        logic [6:0]  funct7;
        int unsigned kind;

        w      = $urandom();
        rd     = random_register(few_registers);
        rs1    = random_register(few_registers);
        rs2    = random_register(few_registers);
        funct3 = 3'($urandom());
        case ($urandom_range(0, 3))
            0:       funct7 = 7'b0100000;
            1:       funct7 = 7'($urandom());
            default: funct7 = 7'b0000000;
        endcase

        kind = $urandom_range(0, 99);
        if      (kind <  5) return {w[31:12], rd, 7'b0110111};                               // LUI
        else if (kind < 10) return {w[31:12], rd, 7'b0010111};                               // AUIPC
        else if (kind < 15) return {w[31:12], rd, 7'b1101111};                               // JAL
        else if (kind < 20) return {w[31:20], rs1, ($urandom_range(0, 4) == 0) ? funct3 : 3'b000,
                                    rd, 7'b1100111};                                         // JALR
        else if (kind < 30) return {w[31:25], rs2, rs1, funct3, w[11:7], 7'b1100011};       // BRANCH
        else if (kind < 40) return {w[31:20], rs1, funct3, rd, 7'b0000011};                  // LOAD
        else if (kind < 47) return {w[31:25], rs2, rs1, funct3, w[11:7], 7'b0100011};       // STORE
        else if (kind < 62) return {(funct3 == 3'b001 || funct3 == 3'b101) ? funct7 : w[31:25],
                                    w[24:20], rs1, funct3, rd, 7'b0010011};                  // OP-IMM
        else if (kind < 77) return {funct7, rs2, rs1, funct3, rd, 7'b0110011};               // OP
        else if (kind < 80) return {w[31:20], rs1, funct3, rd, 7'b0001111};                  // MISC-MEM
        else if (kind < 92) return {random_csr_address(), rs1, funct3, rd, 7'b1110011};      // CSR
        else if (kind < 96) begin                                                            // SYSTEM
            case ($urandom_range(0, 4))
                0:       return 32'h00000073;   // ecall
                1:       return 32'h00100073;   // ebreak
                2:       return 32'h30200073;   // mret
                3:       return 32'h10500073;   // wfi
                default: return {w[31:20], 5'b0, 3'b000, 5'b0, 7'b1110011} ^ (32'h1 << $urandom_range(7, 31));
            endcase
        end
        else return w;                                                                       // anything
    endfunction

    function automatic void print_result(input string name, input int errors, input int checks);
        if (errors != 0) begin
            $display("\033[0;31m"); // color red
            $display("%s: Some test(s) failed! (# Errors: %0d of %0d checks)", name, errors, checks);
        end
        else begin
            $display("\033[0;32m"); // color green
            $display("%s: All tests passed! (# Errors: %0d, %0d checks)", name, errors, checks);
        end
        $display("!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!");
        $display("!!!!!!!!!!!!!!!!!!!! TEST DONE !!!!!!!!!!!!!!!!!!!!");
        $display("!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!");
        $display("\033[0m"); // color off
    endfunction

endpackage

/*verilator lint_on UNUSED*/
