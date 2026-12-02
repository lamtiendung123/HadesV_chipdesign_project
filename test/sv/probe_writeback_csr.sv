/* ---------------------------------------------------------------------
 * File: probe_writeback_csr.sv
 *
 * Directed test of the CSR read/write semantics of the Writeback Stage on mscratch (a plain
 * read/write register): every CSR instruction variant with zero and non-zero operands.
 * The module under test (rtl/) must return the value the RISC-V ISA prescribes. The golden
 * reference is run alongside for information; where it departs from the ISA the line is
 * marked. (Known: "csrrwi rd, csr, 0" returns 0 in the reference instead of the old value.)
 *
 * Run: make test/sv/probe_writeback_csr
 * ---------------------------------------------------------------------
 */



module probe_writeback_csr;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    logic [31:0]   source_data = 0, rd_data = 0, program_counter = 32'h40000, next_program_counter = 32'h40004;
    instruction::t instruction = instruction::NOP;
    pipeline_status::forwards_t status_forwards = pipeline_status::BUBBLE;

    /* verilator lint_off UNUSEDSIGNAL */
    forwarding::t dut_forwarding, ref_forwarding;
    pipeline_status::backwards_t dut_back, ref_back;
    logic [31:0] dut_jump, ref_jump;
    /* verilator lint_on UNUSEDSIGNAL */

    writeback_stage dut (
        .clk(clk), .rst(rst), .source_data_in(source_data), .rd_data_in(rd_data),
        .instruction_in(instruction), .program_counter_in(program_counter),
        .next_program_counter_in(next_program_counter), .external_interrupt_in(1'b0),
        .timer_interrupt_in(1'b0), .forwarding_out(dut_forwarding),
        .status_forwards_in(status_forwards), .status_backwards_out(dut_back),
        .jump_address_backwards_out(dut_jump)
    );

    ref_writeback_stage golden (
        .clk(clk), .rst(rst), .source_data_in(source_data), .rd_data_in(rd_data),
        .instruction_in(instruction), .program_counter_in(program_counter),
        .next_program_counter_in(next_program_counter), .external_interrupt_in(1'b0),
        .timer_interrupt_in(1'b0), .forwarding_out(ref_forwarding),
        .status_forwards_in(status_forwards), .status_backwards_out(ref_back),
        .jump_address_backwards_out(ref_jump)
    );

    int errors = 0;
    int checks = 0;

    // Execute one CSR instruction on mscratch and show what rd receives.
    task automatic csr_op(input string label, input op::t operation, input logic [4:0] rs1,
                          input logic [31:0] operand, input logic [31:0] expected,
                          input logic [4:0] rd = 5'd1);
        instruction             = instruction::NOP;
        instruction.op          = operation;
        instruction.rd_address  = rd;
        instruction.rs1_address = (operation inside {op::CSRRWI, op::CSRRSI, op::CSRRCI}) ? 5'd0 : rs1;
        instruction.immediate   = (operation inside {op::CSRRWI, op::CSRRSI, op::CSRRCI}) ? operand : 32'd0;
        instruction.csr         = csr::MSCRATCH;
        source_data             = operand;
        rd_data                 = 0;
        status_forwards         = pipeline_status::VALID;
        #(PERIOD / 2);
        checks++;
        if (rd == 5'd0) begin
            $display("%-36s rd=x0, nothing is read", label);
        end
        else begin
            $display("%-36s ISA=%08h dut=%08h ref=%08h %s%s", label, expected, dut_forwarding.data,
                     ref_forwarding.data, (dut_forwarding.data == expected) ? "" : "<-- DUT WRONG ",
                     (ref_forwarding.data == expected) ? "" : "(reference deviates from the ISA)");
            if (dut_forwarding.data != expected) errors++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        repeat (3) @(posedge clk);
        #1 rst = 0;

        csr_op("csrrw  x1, mscratch, x5(=1234)",  op::CSRRW,  5'd5, 32'h1234, 32'h0);
        csr_op("csrrs  x1, mscratch, x0",         op::CSRRS,  5'd0, 32'h0, 32'h1234);
        csr_op("csrrwi x1, mscratch, 0",          op::CSRRWI, 5'd0, 32'h0, 32'h1234);
        csr_op("csrrs  x1, mscratch, x0",         op::CSRRS,  5'd0, 32'h0, 32'h0);
        csr_op("csrrwi x1, mscratch, 5",          op::CSRRWI, 5'd0, 32'h5, 32'h0);
        csr_op("csrrwi x1, mscratch, 7",          op::CSRRWI, 5'd0, 32'h7, 32'h5);
        csr_op("csrrw  x1, mscratch, x0",         op::CSRRW,  5'd0, 32'h0, 32'h7);
        csr_op("csrrs  x1, mscratch, x0",         op::CSRRS,  5'd0, 32'h0, 32'h0);
        csr_op("csrrw  x1, mscratch, x5(=abcd)",  op::CSRRW,  5'd5, 32'hABCD, 32'h0);
        csr_op("csrrw  x1, mscratch, x5(=0)",     op::CSRRW,  5'd5, 32'h0, 32'hABCD);
        csr_op("csrrs  x1, mscratch, x0",         op::CSRRS,  5'd0, 32'h0, 32'h0);
        csr_op("csrrsi x1, mscratch, 3",          op::CSRRSI, 5'd0, 32'h3, 32'h0);
        csr_op("csrrsi x1, mscratch, 0",          op::CSRRSI, 5'd0, 32'h0, 32'h3);
        csr_op("csrrci x1, mscratch, 1",          op::CSRRCI, 5'd0, 32'h1, 32'h3);
        csr_op("csrrci x1, mscratch, 0",          op::CSRRCI, 5'd0, 32'h0, 32'h2);
        csr_op("csrrs  x1, mscratch, x6(=f0)",    op::CSRRS,  5'd6, 32'hF0, 32'h2);
        csr_op("csrrc  x1, mscratch, x6(=30)",    op::CSRRC,  5'd6, 32'h30, 32'hF2);
        csr_op("csrrc  x1, mscratch, x0",         op::CSRRC,  5'd0, 32'h0, 32'hC2);
        csr_op("csrrwi x0, mscratch, 9 (rd=x0)",  op::CSRRWI, 5'd0, 32'h9, 32'h0, 5'd0);
        csr_op("csrrs  x1, mscratch, x0",         op::CSRRS,  5'd0, 32'h0, 32'h9);

        tb_util::print_result("probe_writeback_csr", errors, checks);
        $finish();
    end

endmodule
