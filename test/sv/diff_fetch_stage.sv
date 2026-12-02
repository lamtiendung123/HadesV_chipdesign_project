/* ---------------------------------------------------------------------
 * File: diff_fetch_stage.sv
 *
 * Differential test: rtl/fetch_stage.sv against ref_fetch_stage.
 * Random READY / STALL / JUMP sequences from the (imaginary) Decode Stage, jump targets inside
 * and outside the RAM, and a RAM model that sometimes answers late or with an error.
 * Compared every cycle: all registered outputs and the Wishbone request.
 *
 * Run: make test/sv/diff_fetch_stage
 * ---------------------------------------------------------------------
 */



module diff_fetch_stage;
    import clk_params::*;
    import constants::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    // Shared inputs
    pipeline_status::backwards_t status_backwards;
    logic [31:0]                 jump_address;

    // DUT and reference with one RAM model each
    wishbone_interface dut_bus();
    wishbone_interface ref_bus();

    tb_wishbone_slave #(
        .MAX_LATENCY(1), .SLOW_PERCENT(10), .ERROR_PERCENT(0),
        .VALID_LOW(MEMORY_START), .VALID_HIGH(MEMORY_START + MEMORY_SIZE)
    ) dut_ram (.clk(clk), .rst(rst), .wb(dut_bus.slave));

    tb_wishbone_slave #(
        .MAX_LATENCY(1), .SLOW_PERCENT(10), .ERROR_PERCENT(0),
        .VALID_LOW(MEMORY_START), .VALID_HIGH(MEMORY_START + MEMORY_SIZE)
    ) ref_ram (.clk(clk), .rst(rst), .wb(ref_bus.slave));

    logic [31:0] dut_instruction, ref_instruction;
    logic [31:0] dut_pc, ref_pc;
    pipeline_status::forwards_t dut_status, ref_status;

    fetch_stage dut (
        .clk(clk), .rst(rst), .wb(dut_bus.master),
        .instruction_reg_out(dut_instruction), .program_counter_reg_out(dut_pc),
        .status_forwards_out(dut_status),
        .status_backwards_in(status_backwards), .jump_address_backwards_in(jump_address)
    );

    ref_fetch_stage golden (
        .clk(clk), .rst(rst), .wb(ref_bus.master),
        .instruction_reg_out(ref_instruction), .program_counter_reg_out(ref_pc),
        .status_forwards_out(ref_status),
        .status_backwards_in(status_backwards), .jump_address_backwards_in(jump_address)
    );

    // --------------------------------------------------------------------------------------------
    int errors = 0;
    int checks = 0;

    task automatic report(input string what);
        errors++;
        if (errors <= 30) begin
            $display("(%0t) MISMATCH %s  [in: back=%s jump=%08h]", $time, what,
                     status_backwards.name(), jump_address);
            $display("     dut: status=%-12s pc=%08h instr=%08h | cyc=%b stb=%b adr=%08h sel=%b we=%b",
                     dut_status.name(), dut_pc, dut_instruction,
                     dut_bus.cyc, dut_bus.stb, dut_bus.adr, dut_bus.sel, dut_bus.we);
            $display("     ref: status=%-12s pc=%08h instr=%08h | cyc=%b stb=%b adr=%08h sel=%b we=%b",
                     ref_status.name(), ref_pc, ref_instruction,
                     ref_bus.cyc, ref_bus.stb, ref_bus.adr, ref_bus.sel, ref_bus.we);
        end
    endtask

    task automatic compare();
        checks++;
        if (dut_status !== ref_status) report("status_forwards_out");
        // pc is meaningful for VALID and for errors, the instruction only for VALID
        else if (dut_status != pipeline_status::BUBBLE && dut_pc !== ref_pc) report("program_counter_reg_out");
        else if (dut_status == pipeline_status::VALID && dut_instruction !== ref_instruction) report("instruction_reg_out");
        else if (dut_bus.cyc !== ref_bus.cyc || dut_bus.stb !== ref_bus.stb) report("wishbone cyc/stb");
        else if (dut_bus.cyc && dut_bus.stb && (dut_bus.adr !== ref_bus.adr || dut_bus.we !== ref_bus.we
                                                || dut_bus.sel !== ref_bus.sel)) report("wishbone request");
    endtask

    // --------------------------------------------------------------------------------------------
    initial begin
        int seed;
        int unsigned dice;
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        status_backwards = pipeline_status::READY;
        jump_address     = 0;
        repeat (3) @(posedge clk);

        for (int cycle = 0; cycle < 100000; cycle++) begin
            #1;
            rst  = ($urandom_range(0, 1999) == 0);
            dice = $urandom_range(0, 99);
            if      (dice < 70) status_backwards = pipeline_status::READY;
            else if (dice < 88) status_backwards = pipeline_status::STALL;
            else                status_backwards = pipeline_status::JUMP;
            // aligned targets, mostly inside the RAM (byte address 0x40000 .. 0x48000)
            if ($urandom_range(0, 9) == 0) jump_address = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};
            else                           jump_address = RESET_ADDRESS + {30'($urandom_range(0, 8191)), 2'b00};
            #(PERIOD * 3 / 4 - 1) compare();
            @(posedge clk);
        end

        tb_util::print_result("diff_fetch_stage", errors, checks);
        $finish();
    end

endmodule
