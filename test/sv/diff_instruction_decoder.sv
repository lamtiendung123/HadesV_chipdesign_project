/* ---------------------------------------------------------------------
 * File: diff_instruction_decoder.sv
 *
 * Differential test: rtl/instruction_decoder.sv against ref_instruction_decoder.
 *   1. every CSR address with every CSR instruction (rs1 = 0 and rs1 != 0)
 *   2. random instruction words biased towards legal encodings
 * Every field of the decoded struct must match.
 *
 * Run: make test/sv/diff_instruction_decoder
 * ---------------------------------------------------------------------
 */



module diff_instruction_decoder;

    logic [31:0]   word;
    instruction::t dut_out;
    instruction::t ref_out;

    instruction_decoder dut (
        .instruction_in(word),
        .instruction_out(dut_out)
    );

    ref_instruction_decoder golden (
        .instruction_in(word),
        .instruction_out(ref_out)
    );

    int errors = 0;
    int checks = 0;

    // Mismatch statistics per reference op and field (op, rd, rs1, rs2, csr, imm)
    localparam int NUM_OPS = 64;
    localparam string FIELD_NAMES [6] = '{"op", "rd", "rs1", "rs2", "csr", "imm"};
    int          field_errors  [NUM_OPS][6];
    logic [31:0] field_example [NUM_OPS][6];

    task automatic count_field(input int field, input logic differs);
        int index;
        if (!differs) return;
        index = int'(ref_out.op);
        if (field_errors[index][field] == 0) field_example[index][field] = word;
        field_errors[index][field]++;
    endtask

    task automatic check();
        #1;
        checks++;
        if (dut_out !== ref_out) begin
            errors++;
            count_field(0, dut_out.op          !== ref_out.op);
            count_field(1, dut_out.rd_address  !== ref_out.rd_address);
            count_field(2, dut_out.rs1_address !== ref_out.rs1_address);
            count_field(3, dut_out.rs2_address !== ref_out.rs2_address);
            count_field(4, dut_out.csr         !== ref_out.csr);
            count_field(5, dut_out.immediate   !== ref_out.immediate);
            if (errors <= 10) begin
                $display("MISMATCH word=%08h", word);
                $display("   dut: op=%-8s rd=%2d rs1=%2d rs2=%2d csr=%03h imm=%08h",
                         dut_out.op.name(), dut_out.rd_address, dut_out.rs1_address,
                         dut_out.rs2_address, dut_out.csr, dut_out.immediate);
                $display("   ref: op=%-8s rd=%2d rs1=%2d rs2=%2d csr=%03h imm=%08h",
                         ref_out.op.name(), ref_out.rd_address, ref_out.rs1_address,
                         ref_out.rs2_address, ref_out.csr, ref_out.immediate);
            end
        end
    endtask

    initial begin
        int seed;
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        // 1. Exhaustive CSR address sweep
        for (int address = 0; address < 4096; address++) begin
            for (int funct3 = 1; funct3 < 8; funct3++) begin
                if (funct3 == 4) continue;
                word = {12'(address), 5'd0, 3'(funct3), 5'd3, 7'b1110011};
                check();
                word = {12'(address), 5'd9, 3'(funct3), 5'd3, 7'b1110011};
                check();
            end
        end

        // 2. Random instruction words
        for (int i = 0; i < 200000; i++) begin
            word = tb_util::random_instruction(1'b0);
            check();
        end

        // Replay one example per (reference op, field) category.
        for (int index = 0; index < NUM_OPS; index++) begin
            for (int field = 0; field < 6; field++) begin
                if (field_errors[index][field] != 0) begin
                    word = field_example[index][field];
                    #1;
                    $display("  %-8s %-4s %7d mismatches, e.g. %08h  dut: %-8s rd=%2d rs1=%2d rs2=%2d csr=%03h imm=%08h  ref: %-8s rd=%2d rs1=%2d rs2=%2d csr=%03h imm=%08h",
                             ref_out.op.name(), FIELD_NAMES[field], field_errors[index][field], word,
                             dut_out.op.name(), dut_out.rd_address, dut_out.rs1_address, dut_out.rs2_address,
                             dut_out.csr, dut_out.immediate,
                             ref_out.op.name(), ref_out.rd_address, ref_out.rs1_address, ref_out.rs2_address,
                             ref_out.csr, ref_out.immediate);
                end
            end
        end

        // Legality disagreements on CSR instructions, per CSR address
        for (int address = 0; address < 4096; address++) begin
            for (int funct3 = 1; funct3 < 8; funct3++) begin
                if (funct3 == 4) continue;
                for (int rs1 = 0; rs1 < 10; rs1 += 9) begin
                    word = {12'(address), 5'(rs1), 3'(funct3), 5'd3, 7'b1110011};
                    #1;
                    if ((dut_out.op == op::ILLEGAL) != (ref_out.op == op::ILLEGAL)) begin
                        $display("  CSR legality: csr=%03h funct3=%0d rs1=%0d  dut=%-8s ref=%s",
                                 address, funct3, rs1, dut_out.op.name(), ref_out.op.name());
                    end
                end
            end
        end
        tb_util::print_result("diff_instruction_decoder", errors, checks);
        $finish();
    end

endmodule
