/* ---------------------------------------------------------------------
 * File: probe_writeback_counters.sv
 *
 * Directed probe of the mcycle/minstret semantics: scripted sequences are fed to both
 * rtl/writeback_stage.sv and ref_writeback_stage, and the counters are read back with CSR
 * instructions after each step. Prints both readings side by side and fails on a difference.
 *
 * Run: make test/sv/probe_writeback_counters
 * ---------------------------------------------------------------------
 */



module probe_writeback_counters;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    logic [31:0]   source_data = 0, rd_data = 0, program_counter = 32'h40000, next_program_counter = 32'h40004;
    instruction::t instruction = instruction::NOP;
    pipeline_status::forwards_t status_forwards = pipeline_status::BUBBLE;
    logic external_interrupt = 0, timer_interrupt = 0;

    forwarding::t dut_forwarding, ref_forwarding;
    pipeline_status::backwards_t dut_back, ref_back;
    logic [31:0] dut_jump, ref_jump;

    writeback_stage dut (
        .clk(clk), .rst(rst), .source_data_in(source_data), .rd_data_in(rd_data),
        .instruction_in(instruction), .program_counter_in(program_counter),
        .next_program_counter_in(next_program_counter), .external_interrupt_in(external_interrupt),
        .timer_interrupt_in(timer_interrupt), .forwarding_out(dut_forwarding),
        .status_forwards_in(status_forwards), .status_backwards_out(dut_back),
        .jump_address_backwards_out(dut_jump)
    );

    ref_writeback_stage golden (
        .clk(clk), .rst(rst), .source_data_in(source_data), .rd_data_in(rd_data),
        .instruction_in(instruction), .program_counter_in(program_counter),
        .next_program_counter_in(next_program_counter), .external_interrupt_in(external_interrupt),
        .timer_interrupt_in(timer_interrupt), .forwarding_out(ref_forwarding),
        .status_forwards_in(status_forwards), .status_backwards_out(ref_back),
        .jump_address_backwards_out(ref_jump)
    );

    int errors = 0;
    int checks = 0;

    // Present one instruction for one cycle.
    task automatic issue(input op::t operation, input pipeline_status::forwards_t status,
                         input csr::t csr_address = csr::t'(12'h000), input logic [31:0] operand = 0,
                         input logic [4:0] rs1 = 0);
        instruction             = instruction::NOP;
        instruction.op          = operation;
        instruction.rd_address  = (operation inside {op::CSRRS, op::CSRRW, op::CSRRC, op::ADD}) ? 5'd1 : 5'd0;
        instruction.rs1_address = rs1;
        instruction.csr         = csr_address;
        source_data             = operand;
        rd_data                 = 0;
        status_forwards         = status;
        @(posedge clk); #1;
    endtask

    // Read a CSR with csrrs rd, csr, x0 and compare the value seen by both stages.
    task automatic read(input string label, input csr::t csr_address);
        instruction             = instruction::NOP;
        instruction.op          = op::CSRRS;
        instruction.rd_address  = 5'd1;
        instruction.csr         = csr_address;
        source_data             = 0;
        rd_data                 = 0;
        status_forwards         = pipeline_status::VALID;
        #(PERIOD / 2);
        checks++;
        $display("%-44s %-9s dut=%0d ref=%0d %s", label, csr_address.name(), dut_forwarding.data,
                 ref_forwarding.data, dut_forwarding.data == ref_forwarding.data ? "" : "<-- DIFFERENT");
        if (dut_forwarding.data != ref_forwarding.data) errors++;
        @(posedge clk); #1;
    endtask

    task automatic bubbles(input int count);
        status_forwards = pipeline_status::BUBBLE;
        repeat (count) @(posedge clk);
        #1;
    endtask

    initial begin
        repeat (3) @(posedge clk);
        #1 rst = 0;

        read("right after reset", csr::MINSTRET);
        read("right after reset", csr::MCYCLE);
        bubbles(5);
        read("after 5 bubbles", csr::MINSTRET);
        read("after 5 bubbles", csr::MCYCLE);
        repeat (4) issue(op::ADD, pipeline_status::VALID);
        read("after 4 valid ADDs", csr::MINSTRET);
        repeat (3) issue(op::ADDI, pipeline_status::ILLEGAL_INSTRUCTION);
        bubbles(2);
        read("after 3 exceptions (+2 bubbles)", csr::MINSTRET);
        repeat (2) issue(op::ECALL, pipeline_status::ECALL);
        bubbles(2);
        read("after 2 ECALLs", csr::MINSTRET);
        issue(op::FENCE, pipeline_status::VALID);
        issue(op::WFI, pipeline_status::VALID);
        read("after FENCE + WFI", csr::MINSTRET);
        issue(op::MRET, pipeline_status::VALID);
        bubbles(2);
        read("after MRET", csr::MINSTRET);
        issue(op::CSRRW, pipeline_status::VALID, csr::MINSTRET, 32'd100, 5'd5);
        read("after csrw minstret, 100", csr::MINSTRET);
        issue(op::CSRRW, pipeline_status::VALID, csr::MCYCLE, 32'd1000, 5'd5);
        read("after csrw mcycle, 1000", csr::MCYCLE);
        read("one cycle later", csr::MCYCLE);
        issue(op::CSRRS, pipeline_status::VALID, csr::MINSTRET, 32'd0, 5'd0);
        read("after csrr minstret (no write)", csr::MINSTRET);
        issue(op::CSRRS, pipeline_status::VALID, csr::MINSTRET, 32'd0, 5'd6);
        read("after csrrs minstret, x6(=0) (writes)", csr::MINSTRET);
        issue(op::CSRRW, pipeline_status::VALID, csr::MINSTRETH, 32'd7, 5'd5);
        read("after csrw minstreth, 7", csr::MINSTRETH);
        read("", csr::MINSTRET);
        issue(op::CSRRW, pipeline_status::VALID, csr::MCYCLEH, 32'd9, 5'd5);
        read("after csrw mcycleh, 9", csr::MCYCLEH);
        read("", csr::MCYCLE);

        // Counting while reset is asserted
        issue(op::CSRRW, pipeline_status::VALID, csr::MINSTRET, 32'd200, 5'd5);
        rst = 1;
        repeat (3) issue(op::ADD, pipeline_status::VALID);
        rst = 0;
        read("after 3 VALID ADDs during reset", csr::MINSTRET);

        // Interrupted instructions: enable MIE + MEIE, raise the external interrupt
        issue(op::CSRRW, pipeline_status::VALID, csr::MINSTRET, 32'd300, 5'd5);
        issue(op::CSRRS, pipeline_status::VALID, csr::MIE, 32'h800, 5'd5);
        issue(op::CSRRS, pipeline_status::VALID, csr::MSTATUS, 32'h8, 5'd5);
        external_interrupt = 1;
        issue(op::ADD, pipeline_status::VALID);       // MEIP still 0 in this cycle
        issue(op::ADD, pipeline_status::VALID);       // interrupted here
        external_interrupt = 0;
        bubbles(2);
        read("after csrw 300, 2 CSR, 2 ADD (1 interrupted)", csr::MINSTRET);
        read("mcause", csr::MCAUSE);
        read("mepc", csr::MEPC);

        tb_util::print_result("probe_writeback_counters", errors, checks);
        $finish();
    end

endmodule
