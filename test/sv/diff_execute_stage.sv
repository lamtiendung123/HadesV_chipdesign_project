/* ---------------------------------------------------------------------
 * File: diff_execute_stage.sv
 *
 * Differential test: rtl/execute_stage.sv against ref_execute_stage.
 * The testbench plays the Decode Stage (random decoded instructions with matching status,
 * held while Execute stalls, BUBBLE after a jump) and the Memory Stage (random
 * READY / STALL / JUMP). Operands are biased so that branches are taken about half the time.
 *
 * Run: make test/sv/diff_execute_stage
 * ---------------------------------------------------------------------
 */



module diff_execute_stage;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    // Shared inputs
    logic [31:0]   rs1_data, rs2_data, program_counter;
    logic [31:0]   word;
    instruction::t instruction;
    pipeline_status::forwards_t  status_forwards;
    pipeline_status::backwards_t status_backwards;
    logic [31:0]   jump_address;

    // Use the reference decoder to produce realistic decoded instructions.
    ref_instruction_decoder stimulus_decoder (.instruction_in(word), .instruction_out(instruction));

    // Outputs
    logic [31:0]   dut_source, dut_rd, dut_pc, dut_next_pc, ref_source, ref_rd, ref_pc, ref_next_pc;
    instruction::t dut_instruction, ref_instruction;
    forwarding::t  dut_forwarding, ref_forwarding;
    pipeline_status::forwards_t  dut_status_forwards, ref_status_forwards;
    pipeline_status::backwards_t dut_status_backwards, ref_status_backwards;
    logic [31:0]   dut_jump_address, ref_jump_address;

    execute_stage dut (
        .clk(clk), .rst(rst),
        .rs1_data_in(rs1_data), .rs2_data_in(rs2_data), .instruction_in(instruction),
        .program_counter_in(program_counter),
        .source_data_reg_out(dut_source), .rd_data_reg_out(dut_rd),
        .instruction_reg_out(dut_instruction), .program_counter_reg_out(dut_pc),
        .next_program_counter_reg_out(dut_next_pc), .forwarding_out(dut_forwarding),
        .status_forwards_in(status_forwards), .status_forwards_out(dut_status_forwards),
        .status_backwards_in(status_backwards), .status_backwards_out(dut_status_backwards),
        .jump_address_backwards_in(jump_address), .jump_address_backwards_out(dut_jump_address)
    );

    ref_execute_stage golden (
        .clk(clk), .rst(rst),
        .rs1_data_in(rs1_data), .rs2_data_in(rs2_data), .instruction_in(instruction),
        .program_counter_in(program_counter),
        .source_data_reg_out(ref_source), .rd_data_reg_out(ref_rd),
        .instruction_reg_out(ref_instruction), .program_counter_reg_out(ref_pc),
        .next_program_counter_reg_out(ref_next_pc), .forwarding_out(ref_forwarding),
        .status_forwards_in(status_forwards), .status_forwards_out(ref_status_forwards),
        .status_backwards_in(status_backwards), .status_backwards_out(ref_status_backwards),
        .jump_address_backwards_in(jump_address), .jump_address_backwards_out(ref_jump_address)
    );

    // --------------------------------------------------------------------------------------------
    int errors = 0;
    int checks = 0;

    task automatic report(input string what);
        errors++;
        if (errors <= 30) begin
            $display("(%0t) MISMATCH %s", $time, what);
            $display("     in : status=%-12s op=%-8s rd=%0d imm=%08h pc=%08h rs1=%08h rs2=%08h back=%s",
                     status_forwards.name(), instruction.op.name(), instruction.rd_address,
                     instruction.immediate, program_counter, rs1_data, rs2_data, status_backwards.name());
            $display("     dut: status=%-16s back=%-5s jump=%08h fw(%0d,%b,%08h) | rd=%08h src=%08h pc=%08h next=%08h",
                     dut_status_forwards.name(), dut_status_backwards.name(), dut_jump_address,
                     dut_forwarding.address, dut_forwarding.data_valid, dut_forwarding.data,
                     dut_rd, dut_source, dut_pc, dut_next_pc);
            $display("     ref: status=%-16s back=%-5s jump=%08h fw(%0d,%b,%08h) | rd=%08h src=%08h pc=%08h next=%08h",
                     ref_status_forwards.name(), ref_status_backwards.name(), ref_jump_address,
                     ref_forwarding.address, ref_forwarding.data_valid, ref_forwarding.data,
                     ref_rd, ref_source, ref_pc, ref_next_pc);
        end
    endtask

    task automatic compare();
        checks++;
        if (dut_status_backwards !== ref_status_backwards) report("status_backwards_out");
        else if (ref_status_backwards == pipeline_status::JUMP && dut_jump_address !== ref_jump_address)
            report("jump_address_backwards_out");
        else if (dut_forwarding.address !== ref_forwarding.address) report("forwarding_out.address");
        else if (ref_forwarding.address != 0 && dut_forwarding.data_valid !== ref_forwarding.data_valid)
            report("forwarding_out.data_valid");
        else if (ref_forwarding.address != 0 && ref_forwarding.data_valid && dut_forwarding.data !== ref_forwarding.data)
            report("forwarding_out.data");
        else if (dut_status_forwards !== ref_status_forwards) report("status_forwards_out");
        else if (ref_status_forwards != pipeline_status::BUBBLE && dut_pc !== ref_pc)
            report("program_counter_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_instruction !== ref_instruction)
            report("instruction_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_next_pc !== ref_next_pc)
            report("next_program_counter_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_rd !== ref_rd)
            report("rd_data_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_source !== ref_source)
            report("source_data_reg_out");
    endtask

    // --------------------------------------------------------------------------------------------
    task automatic new_decode_output();
        int unsigned dice = $urandom_range(0, 99);
        word            = tb_util::random_instruction(1'b1);
        program_counter = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};
        rs1_data        = ($urandom_range(0, 3) == 0) ? 32'($urandom_range(0, 15)) : $urandom();
        rs2_data        = ($urandom_range(0, 1) == 0) ? rs1_data : $urandom();
        #1; // let the stimulus decoder settle
        // Known, intentional difference: JALR clears bit 0 of rs1 + imm (RISC-V ISA), the
        // reference raises FETCH_MISALIGNED instead. Keep rs1 + imm even for JALR.
        if (instruction.op == op::JALR) rs1_data[0] = instruction.immediate[0];
        if (dice < 80) begin
            case (instruction.op)
                op::ILLEGAL: status_forwards = pipeline_status::ILLEGAL_INSTRUCTION;
                op::ECALL:   status_forwards = pipeline_status::ECALL;
                op::EBREAK:  status_forwards = pipeline_status::EBREAK;
                default:     status_forwards = pipeline_status::VALID;
            endcase
        end
        else if (dice < 92) status_forwards = pipeline_status::BUBBLE;
        else                status_forwards = pipeline_status::FETCH_FAULT;
    endtask

    initial begin
        int seed;
        int unsigned dice;
        pipeline_status::backwards_t accepted;
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        status_backwards = pipeline_status::READY;
        jump_address     = 0;
        new_decode_output();
        repeat (3) @(posedge clk);
        accepted = pipeline_status::READY;

        for (int cycle = 0; cycle < 200000; cycle++) begin
            #1;
            rst = ($urandom_range(0, 1999) == 0);
            if (accepted == pipeline_status::JUMP) begin
                new_decode_output();
                status_forwards = pipeline_status::BUBBLE;
            end
            else if (accepted == pipeline_status::READY) begin
                new_decode_output();
            end
            dice = $urandom_range(0, 99);
            if      (dice < 75) status_backwards = pipeline_status::READY;
            else if (dice < 90) status_backwards = pipeline_status::STALL;
            else                status_backwards = pipeline_status::JUMP;
            jump_address = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};

            #(PERIOD * 3 / 4 - 1) compare();
            accepted = rst ? pipeline_status::READY : ref_status_backwards;
            @(posedge clk);
        end

        tb_util::print_result("diff_execute_stage", errors, checks);
        $finish();
    end

endmodule
