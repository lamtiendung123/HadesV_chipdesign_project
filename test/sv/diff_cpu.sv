/* ---------------------------------------------------------------------
 * File: diff_cpu.sv
 *
 * System-level differential test: two complete HaDes-V SoCs run the same program, one with
 * rtl/cpu.sv and one with the golden ref_cpu. Every cycle the instruction bus and the data bus
 * of both SoCs are compared; the first difference is reported with its cycle number.
 * The test peripheral messages (pass / fail / halt) of the student SoC are printed like in
 * sim/top.sv.
 *
 * Needs init.mem (the program) in the run directory:
 *   make build/test/asm/ops/init.mem
 *   mkdir -p build/test/sv/diff_cpu && cp build/test/asm/ops/init.mem build/test/sv/diff_cpu/
 *   make test/sv/diff_cpu
 * (test/run_diff_cpu.sh does exactly this for any asm or c test.)
 * ---------------------------------------------------------------------
 */



module diff_cpu;
    import clk_params::*;

    localparam int PERIOD     = int'(SIM_CYCLES_PER_SYS_CLK);
    localparam int MAX_CYCLES = 2_000_000;

    logic clk = 1;
    logic clk_vga = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;
    initial forever #(int'(SIM_CYCLES_PER_VGA_CLK / 2)) clk_vga = ~clk_vga;

    /* verilator lint_off UNUSED */
    logic [15:0] dut_leds, ref_leds;
    logic [7:0]  dut_segments, ref_segments;
    logic [3:0]  dut_segments_select, ref_segments_select;
    logic [3:0]  dut_r, dut_g, dut_b, ref_r, ref_g, ref_b;
    logic        dut_hsync, dut_vsync, ref_hsync, ref_vsync, dut_tx, ref_tx;
    /* verilator lint_on UNUSED */

    tb_soc #(.USE_REF_CPU(0), .CLK_FREQUENCY_MHZ(SYS_CLK_FREQUENCY_MHZ),
             .UART_BAUD_RATE(int'((SYS_CLK_FREQUENCY_MHZ * 1_000_000) / 15))) dut (
        .clk(clk), .clk_mem(~clk), .clk_vga(clk_vga), .rst_in(rst),
        .switches_async(16'h0000), .leds(dut_leds), .segments(dut_segments),
        .segments_select(dut_segments_select), .buttons_async(5'b0),
        .vga_red(dut_r), .vga_blue(dut_b), .vga_green(dut_g), .vga_hsync(dut_hsync), .vga_vsync(dut_vsync),
        .uart_rx_async(1'b1), .uart_tx(dut_tx)
    );

    tb_soc #(.USE_REF_CPU(1), .CLK_FREQUENCY_MHZ(SYS_CLK_FREQUENCY_MHZ),
             .UART_BAUD_RATE(int'((SYS_CLK_FREQUENCY_MHZ * 1_000_000) / 15))) golden (
        .clk(clk), .clk_mem(~clk), .clk_vga(clk_vga), .rst_in(rst),
        .switches_async(16'h0000), .leds(ref_leds), .segments(ref_segments),
        .segments_select(ref_segments_select), .buttons_async(5'b0),
        .vga_red(ref_r), .vga_blue(ref_b), .vga_green(ref_g), .vga_hsync(ref_hsync), .vga_vsync(ref_vsync),
        .uart_rx_async(1'b1), .uart_tx(ref_tx)
    );

    // --------------------------------------------------------------------------------------------
    int errors = 0;
    int cycle  = 0;
    int test_failures = 0;
    bit dut_halted = 0, ref_halted = 0;

    function automatic logic [31:0] lane_mask(input logic [3:0] sel);
        return {{8{sel[3]}}, {8{sel[2]}}, {8{sel[1]}}, {8{sel[0]}}};
    endfunction

    task automatic report(input string what);
        errors++;
        if (errors <= 10) begin
            $display("(cycle %0d) MISMATCH %s", cycle, what);
            $display("   dut fetch: cyc=%b adr=%08h (byte %08h) | mem: cyc=%b stb=%b we=%b adr=%08h (byte %08h) sel=%b mosi=%08h",
                     dut.fetch_bus.cyc, dut.fetch_bus.adr, {dut.fetch_bus.adr[29:0], 2'b00},
                     dut.mem_bus.cyc, dut.mem_bus.stb, dut.mem_bus.we, dut.mem_bus.adr,
                     {dut.mem_bus.adr[29:0], 2'b00}, dut.mem_bus.sel, dut.mem_bus.dat_mosi);
            $display("   ref fetch: cyc=%b adr=%08h (byte %08h) | mem: cyc=%b stb=%b we=%b adr=%08h (byte %08h) sel=%b mosi=%08h",
                     golden.fetch_bus.cyc, golden.fetch_bus.adr, {golden.fetch_bus.adr[29:0], 2'b00},
                     golden.mem_bus.cyc, golden.mem_bus.stb, golden.mem_bus.we, golden.mem_bus.adr,
                     {golden.mem_bus.adr[29:0], 2'b00}, golden.mem_bus.sel, golden.mem_bus.dat_mosi);
        end
    endtask

    // Compare both buses in the middle of the low clock phase (everything settled, RAM answered).
    always @(posedge clk) begin
        if (!rst) begin
            #(PERIOD * 3 / 4 - 1);
            cycle++;
            if (dut.fetch_bus.cyc !== golden.fetch_bus.cyc || dut.fetch_bus.stb !== golden.fetch_bus.stb)
                report("fetch bus cyc/stb");
            else if (golden.fetch_bus.cyc && golden.fetch_bus.stb && dut.fetch_bus.adr !== golden.fetch_bus.adr)
                report("fetch address");
            else if (dut.mem_bus.cyc !== golden.mem_bus.cyc || dut.mem_bus.stb !== golden.mem_bus.stb)
                report("data bus cyc/stb");
            else if (golden.mem_bus.cyc && golden.mem_bus.stb &&
                     (dut.mem_bus.adr !== golden.mem_bus.adr || dut.mem_bus.we !== golden.mem_bus.we ||
                      dut.mem_bus.sel !== golden.mem_bus.sel))
                report("data bus adr/we/sel");
            else if (golden.mem_bus.cyc && golden.mem_bus.stb && golden.mem_bus.we &&
                     ((dut.mem_bus.dat_mosi & lane_mask(golden.mem_bus.sel)) !==
                      (golden.mem_bus.dat_mosi & lane_mask(golden.mem_bus.sel))))
                report("data bus write data");
        end
    end

    // Optional cycle trace: +trace_start=<cycle> +trace_length=<cycles>
    int trace_start = -1;
    int trace_length = 40;
    initial begin
        void'($value$plusargs("trace_start=%d", trace_start));
        void'($value$plusargs("trace_length=%d", trace_length));
    end

    // Only SoC-level signals are used, so the trace works with any cpu.sv (skeleton or not).
    always @(posedge clk) begin
        if (!rst && trace_start >= 0 && cycle >= trace_start && cycle < trace_start + trace_length) begin
            #(PERIOD * 3 / 4);
            $display("[%0d] fetch dut=%08h ref=%08h | data bus dut: cyc=%b we=%b %08h  ref: cyc=%b we=%b %08h | irq ext=%b timer=%b",
                     cycle,
                     {dut.fetch_bus.adr[29:0], 2'b00}, {golden.fetch_bus.adr[29:0], 2'b00},
                     dut.mem_bus.cyc, dut.mem_bus.we, {dut.mem_bus.adr[29:0], 2'b00},
                     golden.mem_bus.cyc, golden.mem_bus.we, {golden.mem_bus.adr[29:0], 2'b00},
                     dut.external_interrupt, dut.timer_interrupt);
        end
    end

    // Test peripheral messages (same meaning as in sim/top.sv)
    always @(posedge clk) begin
        if (dut.wb_test.test_stb) begin
            case (dut.wb_test.test_reg)
                0: ;
                1: test_failures++;
                2: dut_halted = 1;
                default: ;
            endcase
        end
        if (golden.wb_test.test_stb && golden.wb_test.test_reg == 2) ref_halted = 1;
    end

    initial begin
        $dumpfile("diff_cpu.fst");
        $dumpvars(1, diff_cpu);
        repeat (4) @(posedge clk);
        #1 rst = 0;

        wait ((dut_halted && ref_halted) || cycle >= MAX_CYCLES || errors >= 10);
        repeat (5) @(posedge clk);

        $display("diff_cpu: %0d cycles compared, %0d bus mismatches, program reported %0d failed check(s) (1 = the intended initial self-test failure for asm tests)",
                 cycle, errors, test_failures);
        if (!dut_halted || !ref_halted) $display("diff_cpu: program did not halt (dut=%b ref=%b)", dut_halted, ref_halted);
        tb_util::print_result("diff_cpu", errors + ((dut_halted && ref_halted) ? 0 : 1), cycle);
        $finish();
    end

endmodule
