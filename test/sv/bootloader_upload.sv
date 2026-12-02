/* ---------------------------------------------------------------------
 * File: bootloader_upload.sv
 *
 * End-to-end firmware test of the complete MCU (rtl/mcu.sv with the student CPU):
 *   1. the RAM is initialised with the bootloader (build/test/c/bootloader/init.mem), exactly
 *      like the FPGA bitstream produced by "make synthesis"
 *   2. the testbench waits for the bootloader's "Ready" message on uart_tx
 *   3. it sends an Intel HEX file (plusarg +hex=<file>, default payload.hex) on uart_rx,
 *      one character at a time (it waits until the CPU has read each byte - like hardware
 *      flow control - so the simulation runs at full speed without overrunning the 1-byte
 *      receive buffer)
 *   4. the bootloader programs the RAM, executes fence.i and jumps to the payload
 *   5. the payload's self-checks are counted (test peripheral) until it halts
 * Bootloader messages are printed as they arrive.
 *
 * Run: test/run_bootloader_upload.sh test/c/firmware_selftest
 * ---------------------------------------------------------------------
 */



module bootloader_upload;
    import clk_params::*;

    localparam int PERIOD        = int'(SIM_CYCLES_PER_SYS_CLK);
    localparam int BAUD_RATE     = int'((SYS_CLK_FREQUENCY_MHZ * 1_000_000) / 15);
    // The UART modules count from CLKS_PER_BIT down to 0, i.e. one bit lasts CLKS_PER_BIT + 1.
    localparam int CLKS_PER_BIT  = int'(SYS_CLK_FREQUENCY_MHZ * 1_000_000.0 / BAUD_RATE) + 1;
    localparam int MAX_CYCLES    = 30_000_000;

    logic clk = 1;
    logic clk_vga = 1;
    initial forever #(PERIOD / 2) clk = ~clk;
    initial forever #(int'(SIM_CYCLES_PER_VGA_CLK / 2)) clk_vga = ~clk_vga;

    logic uart_rx = 1;
    logic uart_tx;

    /* verilator lint_off UNUSEDSIGNAL */
    logic [15:0] leds;
    logic [7:0]  segments;
    logic [3:0]  segments_select, vga_red, vga_green, vga_blue;
    logic        vga_hsync, vga_vsync;
    /* verilator lint_on UNUSEDSIGNAL */

    mcu #(
        .CLK_FREQUENCY_MHZ(SYS_CLK_FREQUENCY_MHZ),
        .UART_BAUD_RATE(BAUD_RATE)
    ) mcu (
        .clk(clk), .clk_mem(~clk), .clk_vga(clk_vga),
        .switches_async(16'h0), .leds(leds), .segments(segments), .segments_select(segments_select),
        .buttons_async(5'b0), .vga_red(vga_red), .vga_blue(vga_blue), .vga_green(vga_green),
        .vga_hsync(vga_hsync), .vga_vsync(vga_vsync), .uart_rx_async(uart_rx), .uart_tx(uart_tx)
    );

    // --------------------------------------------------------------------------------------------
    // |                         UART monitor: print what the MCU sends                           |
    // --------------------------------------------------------------------------------------------

    string line = "";
    bit    ready_seen = 0;
    int    error_messages = 0;

    initial begin
        logic [7:0] character;
        forever begin
            @(negedge uart_tx);                              // start bit
            repeat (CLKS_PER_BIT + CLKS_PER_BIT / 2) @(posedge clk);
            for (int b = 0; b < 8; b++) begin
                character[b] = uart_tx;
                repeat (CLKS_PER_BIT) @(posedge clk);
            end
            if (character == 8'h0A) begin
                $display("[uart] %s", line);
                if (line.substr(0, 4) == "ERROR") error_messages++;
                if (line == "INFO: Ready to receive .hex file...") ready_seen = 1;
                line = "";
            end
            else begin
                line = {line, string'(character)};
            end
        end
    end

    // --------------------------------------------------------------------------------------------
    // |                                UART sender (flow controlled)                             |
    // --------------------------------------------------------------------------------------------

    task automatic send_byte(input logic [7:0] value);
        uart_rx = 0;                                         // start bit
        repeat (CLKS_PER_BIT) @(posedge clk);
        for (int b = 0; b < 8; b++) begin
            uart_rx = value[b];
            repeat (CLKS_PER_BIT) @(posedge clk);
        end
        uart_rx = 1;                                         // stop bit
        repeat (CLKS_PER_BIT) @(posedge clk);
        // Wait until the CPU has read the receive buffer. Characters after the end-of-file
        // record are never read (the bootloader has jumped to the payload): give up after
        // a while instead of waiting forever.
        for (int waited = 0; waited < 5000; waited++) begin
            @(posedge clk);
            if (mcu.wb_uart.wb_read_rx_buffer) break;
        end
    endtask

    // --------------------------------------------------------------------------------------------
    // |                            Test peripheral (same as sim/top.sv)                          |
    // --------------------------------------------------------------------------------------------

    int  error_count = 0;
    int  pass_count  = 0;
    bit  halted      = 0;
    int  cycle       = 0;

    always_ff @(posedge clk) begin
        cycle <= cycle + 1;
        if (mcu.wb_test.test_stb) begin
            case (mcu.wb_test.test_reg)
                0: pass_count  <= pass_count + 1;
                1: error_count <= error_count + 1;
                2: halted      <= 1;
                default: ;
            endcase
        end
    end

    // --------------------------------------------------------------------------------------------
    initial begin
        string hex_file;
        int    file, character, sent;
        if (!$value$plusargs("hex=%s", hex_file)) hex_file = "payload.hex";

        wait (ready_seen || cycle >= MAX_CYCLES);
        if (!ready_seen) begin
            $display("bootloader never became ready");
            tb_util::print_result("bootloader_upload", 1, 0);
            $finish();
        end

        file = $fopen(hex_file, "r");
        if (file == 0) begin
            $display("cannot open %s", hex_file);
            tb_util::print_result("bootloader_upload", 1, 0);
            $finish();
        end
        $display("[tb] cycle %0d: uploading %s", cycle, hex_file);
        sent = 0;
        character = $fgetc(file);
        while (character != -1) begin
            if (character != 13) begin                       // send LF line endings only
                send_byte(8'(character));
                sent++;
            end
            character = $fgetc(file);
        end
        $fclose(file);
        $display("[tb] cycle %0d: %0d characters sent", cycle, sent);

        wait (halted || cycle >= MAX_CYCLES);
        repeat (10) @(posedge clk);
        $display("[tb] cycle %0d: payload %s, %0d checks passed, %0d failed (1 = intended initial self-test)",
                 cycle, halted ? "halted" : "did NOT halt", pass_count, error_count);
        tb_util::print_result("bootloader_upload",
                              (halted && error_count == 1 && error_messages == 0 && pass_count > 0) ? 0 : 1,
                              pass_count + error_count);
        $finish();
    end

endmodule
