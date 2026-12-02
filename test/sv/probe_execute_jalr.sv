/* ---------------------------------------------------------------------
 * File: probe_execute_jalr.sv
 *
 * Directed test of JALR target calculation in the Execute Stage.
 * RISC-V ISA: target = (rs1 + imm) with bit 0 cleared; only bit 1 can make it misaligned.
 * The module under test (rtl/) must follow the ISA. The golden reference is run alongside for
 * information. (Known: the reference does not clear bit 0 and raises FETCH_MISALIGNED for an
 * odd rs1 + imm.)
 *
 * Run: make test/sv/probe_execute_jalr
 * ---------------------------------------------------------------------
 */



module probe_execute_jalr;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    logic [31:0]   rs1_data = 0;
    instruction::t instruction = instruction::NOP;
    pipeline_status::forwards_t status_forwards = pipeline_status::BUBBLE;

    /* verilator lint_off UNUSEDSIGNAL */
    logic [31:0]   dut_source, dut_rd, dut_pc, dut_next_pc, ref_source, ref_rd, ref_pc, ref_next_pc;
    instruction::t dut_instruction, ref_instruction;
    forwarding::t  dut_forwarding, ref_forwarding;
    pipeline_status::forwards_t  dut_status, ref_status;
    pipeline_status::backwards_t dut_back, ref_back;
    logic [31:0]   dut_jump, ref_jump;
    /* verilator lint_on UNUSEDSIGNAL */

    execute_stage dut (
        .clk(clk), .rst(rst), .rs1_data_in(rs1_data), .rs2_data_in(32'b0), .instruction_in(instruction),
        .program_counter_in(32'h0004_0100), .source_data_reg_out(dut_source), .rd_data_reg_out(dut_rd),
        .instruction_reg_out(dut_instruction), .program_counter_reg_out(dut_pc),
        .next_program_counter_reg_out(dut_next_pc), .forwarding_out(dut_forwarding),
        .status_forwards_in(status_forwards), .status_forwards_out(dut_status),
        .status_backwards_in(pipeline_status::READY), .status_backwards_out(dut_back),
        .jump_address_backwards_in(32'b0), .jump_address_backwards_out(dut_jump)
    );

    ref_execute_stage golden (
        .clk(clk), .rst(rst), .rs1_data_in(rs1_data), .rs2_data_in(32'b0), .instruction_in(instruction),
        .program_counter_in(32'h0004_0100), .source_data_reg_out(ref_source), .rd_data_reg_out(ref_rd),
        .instruction_reg_out(ref_instruction), .program_counter_reg_out(ref_pc),
        .next_program_counter_reg_out(ref_next_pc), .forwarding_out(ref_forwarding),
        .status_forwards_in(status_forwards), .status_forwards_out(ref_status),
        .status_backwards_in(pipeline_status::READY), .status_backwards_out(ref_back),
        .jump_address_backwards_in(32'b0), .jump_address_backwards_out(ref_jump)
    );

    int errors = 0;
    int checks = 0;

    task automatic jalr(input logic [31:0] rs1, input logic [31:0] immediate,
                        input logic [31:0] isa_target, input pipeline_status::forwards_t isa_status);
        rs1_data              = rs1;
        instruction           = instruction::NOP;
        instruction.op        = op::JALR;
        instruction.rd_address = 5'd1;
        instruction.immediate = immediate;
        status_forwards       = pipeline_status::VALID;
        #(PERIOD / 2);
        $display("jalr %08h + %08h: ISA target=%08h | dut jump=%08h | ref jump=%08h", rs1, immediate,
                 isa_target, dut_jump, ref_jump);
        @(posedge clk); #1;
        status_forwards = pipeline_status::BUBBLE;
        checks++;
        $display("        ISA status=%-16s | dut status=%-16s | ref status=%-16s %s%s", isa_status.name(),
                 dut_status.name(), ref_status.name(),
                 (dut_status == isa_status && dut_jump == isa_target) ? "" : "<-- DUT WRONG ",
                 (ref_status == isa_status) ? "" : "(reference deviates from the ISA)");
        if (dut_status != isa_status || dut_next_pc != isa_target) errors++;
        @(posedge clk); #1;
    endtask

    initial begin
        repeat (3) @(posedge clk);
        #1 rst = 0;

        jalr(32'h0004_0200, 32'h0000_0010, 32'h0004_0210, pipeline_status::VALID);            // aligned
        jalr(32'h0004_0201, 32'h0000_0010, 32'h0004_0210, pipeline_status::VALID);            // odd sum: bit 0 cleared
        jalr(32'h0004_0200, 32'hFFFF_FFFF, 32'h0004_01FE, pipeline_status::FETCH_MISALIGNED); // bit 1 set
        jalr(32'h0004_0202, 32'h0000_0001, 32'h0004_0202, pipeline_status::FETCH_MISALIGNED); // odd + bit 1

        tb_util::print_result("probe_execute_jalr", errors, checks);
        $finish();
    end

endmodule
