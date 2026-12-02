/* ---------------------------------------------------------------------
 * File: diff_decode_stage.sv
 *
 * Differential test: rtl/decode_stage.sv against ref_decode_stage.
 * The testbench plays the Fetch Stage (holds its outputs while Decode stalls, sends a BUBBLE
 * after a jump) and the later stages (random forwarding values on x0..x7, random
 * READY / STALL / JUMP). Few registers are used so that forwarding and load-use stalls
 * happen all the time.
 *
 * Run: make test/sv/diff_decode_stage
 * ---------------------------------------------------------------------
 */



module diff_decode_stage;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    // Shared inputs
    logic [31:0] instruction;
    logic [31:0] program_counter;
    forwarding::t exe_forwarding, mem_forwarding, wb_forwarding;
    pipeline_status::forwards_t  status_forwards;
    pipeline_status::backwards_t status_backwards;
    logic [31:0] jump_address;

    // Outputs
    logic [31:0] dut_rs1, dut_rs2, dut_pc, ref_rs1, ref_rs2, ref_pc;
    instruction::t dut_instruction, ref_instruction;
    pipeline_status::forwards_t  dut_status_forwards, ref_status_forwards;
    pipeline_status::backwards_t dut_status_backwards, ref_status_backwards;
    logic [31:0] dut_jump_address, ref_jump_address;

    decode_stage dut (
        .clk(clk), .rst(rst),
        .instruction_in(instruction), .program_counter_in(program_counter),
        .exe_forwarding_in(exe_forwarding), .mem_forwarding_in(mem_forwarding),
        .wb_forwarding_in(wb_forwarding),
        .rs1_data_reg_out(dut_rs1), .rs2_data_reg_out(dut_rs2),
        .program_counter_reg_out(dut_pc), .instruction_reg_out(dut_instruction),
        .status_forwards_in(status_forwards), .status_forwards_out(dut_status_forwards),
        .status_backwards_in(status_backwards), .status_backwards_out(dut_status_backwards),
        .jump_address_backwards_in(jump_address), .jump_address_backwards_out(dut_jump_address)
    );

    ref_decode_stage golden (
        .clk(clk), .rst(rst),
        .instruction_in(instruction), .program_counter_in(program_counter),
        .exe_forwarding_in(exe_forwarding), .mem_forwarding_in(mem_forwarding),
        .wb_forwarding_in(wb_forwarding),
        .rs1_data_reg_out(ref_rs1), .rs2_data_reg_out(ref_rs2),
        .program_counter_reg_out(ref_pc), .instruction_reg_out(ref_instruction),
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
            $display("     in : status=%-12s instr=%08h pc=%08h back=%-5s | exe(%0d,%b,%08h) mem(%0d,%b,%08h) wb(%0d,%b,%08h)",
                     status_forwards.name(), instruction, program_counter, status_backwards.name(),
                     exe_forwarding.address, exe_forwarding.data_valid, exe_forwarding.data,
                     mem_forwarding.address, mem_forwarding.data_valid, mem_forwarding.data,
                     wb_forwarding.address, wb_forwarding.data_valid, wb_forwarding.data);
            $display("     dut: status=%-12s back=%-5s pc=%08h op=%-8s rd=%0d rs1=%0d rs2=%0d imm=%08h | rs1=%08h rs2=%08h",
                     dut_status_forwards.name(), dut_status_backwards.name(), dut_pc,
                     dut_instruction.op.name(), dut_instruction.rd_address, dut_instruction.rs1_address,
                     dut_instruction.rs2_address, dut_instruction.immediate, dut_rs1, dut_rs2);
            $display("     ref: status=%-12s back=%-5s pc=%08h op=%-8s rd=%0d rs1=%0d rs2=%0d imm=%08h | rs1=%08h rs2=%08h",
                     ref_status_forwards.name(), ref_status_backwards.name(), ref_pc,
                     ref_instruction.op.name(), ref_instruction.rd_address, ref_instruction.rs1_address,
                     ref_instruction.rs2_address, ref_instruction.immediate, ref_rs1, ref_rs2);
        end
    endtask

    task automatic compare();
        checks++;
        if (dut_status_backwards !== ref_status_backwards) report("status_backwards_out");
        else if (ref_status_backwards == pipeline_status::JUMP && dut_jump_address !== ref_jump_address)
            report("jump_address_backwards_out");
        else if (dut_status_forwards !== ref_status_forwards) report("status_forwards_out");
        else if (ref_status_forwards != pipeline_status::BUBBLE && dut_pc !== ref_pc)
            report("program_counter_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_instruction !== ref_instruction)
            report("instruction_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && (dut_rs1 !== ref_rs1 || dut_rs2 !== ref_rs2))
            report("rs1/rs2_data_reg_out");
    endtask

    // --------------------------------------------------------------------------------------------
    function automatic forwarding::t random_forwarding();
        forwarding::t value;
        value.address    = ($urandom_range(0, 2) == 0) ? 5'b0 : 5'($urandom_range(1, 7));
        value.data       = $urandom();
        value.data_valid = ($urandom_range(0, 3) != 0);
        return value;
    endfunction

    task automatic new_fetch_output();
        int unsigned dice = $urandom_range(0, 99);
        instruction     = tb_util::random_instruction(1'b1);
        program_counter = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};
        if      (dice < 75) status_forwards = pipeline_status::VALID;
        else if (dice < 92) status_forwards = pipeline_status::BUBBLE;
        else                status_forwards = pipeline_status::FETCH_FAULT;
    endtask

    initial begin
        int seed;
        int unsigned dice;
        pipeline_status::backwards_t accepted;  // what Fetch saw at the last clock edge
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        status_backwards = pipeline_status::READY;
        jump_address     = 0;
        exe_forwarding   = '0;
        mem_forwarding   = '0;
        wb_forwarding    = '0;
        new_fetch_output();
        repeat (3) @(posedge clk);
        accepted = pipeline_status::READY;

        for (int cycle = 0; cycle < 200000; cycle++) begin
            #1;
            rst = ($urandom_range(0, 1999) == 0);
            // Fetch Stage behaviour
            if (accepted == pipeline_status::JUMP) begin
                new_fetch_output();
                status_forwards = pipeline_status::BUBBLE;
            end
            else if (accepted == pipeline_status::READY) begin
                new_fetch_output();
            end
            // later stages
            exe_forwarding = random_forwarding();
            mem_forwarding = random_forwarding();
            wb_forwarding  = random_forwarding();
            dice = $urandom_range(0, 99);
            if      (dice < 75) status_backwards = pipeline_status::READY;
            else if (dice < 90) status_backwards = pipeline_status::STALL;
            else                status_backwards = pipeline_status::JUMP;
            jump_address = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};

            #(PERIOD * 3 / 4 - 1) compare();
            accepted = rst ? pipeline_status::READY : ref_status_backwards;
            @(posedge clk);
        end

        tb_util::print_result("diff_decode_stage", errors, checks);
        $finish();
    end

endmodule
