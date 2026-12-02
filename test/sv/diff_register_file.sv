/* ---------------------------------------------------------------------
 * File: diff_register_file.sv
 *
 * Differential test: rtl/register_file.sv against ref_register_file.
 * Random writes (including x0) and random reads, with an occasional reset in between.
 * Read ports are compared twice per cycle: right after the inputs change (asynchronous read)
 * and just before the next rising edge.
 *
 * Run: make test/sv/diff_register_file
 * ---------------------------------------------------------------------
 */



module diff_register_file;
    import clk_params::*;

    logic clk = 1;
    logic rst = 1;

    initial forever #(int'(SIM_CYCLES_PER_SYS_CLK / 2)) clk = ~clk;

    logic [4:0]  read_address1, read_address2, write_address;
    logic [31:0] write_data;
    logic        write_enable;
    logic [31:0] dut_data1, dut_data2, ref_data1, ref_data2;

    register_file dut (
        .clk(clk), .rst(rst),
        .read_address1(read_address1), .read_data1(dut_data1),
        .read_address2(read_address2), .read_data2(dut_data2),
        .write_address(write_address), .write_data(write_data), .write_enable(write_enable)
    );

    ref_register_file golden (
        .clk(clk), .rst(rst),
        .read_address1(read_address1), .read_data1(ref_data1),
        .read_address2(read_address2), .read_data2(ref_data2),
        .write_address(write_address), .write_data(write_data), .write_enable(write_enable)
    );

    int errors = 0;
    int checks = 0;

    task automatic compare(input string when);
        checks++;
        if (dut_data1 !== ref_data1 || dut_data2 !== ref_data2) begin
            errors++;
            if (errors <= 20) begin
                $display("(%0t) MISMATCH %s rst=%b ra1=%0d ra2=%0d | dut %08h %08h | ref %08h %08h",
                         $time, when, rst, read_address1, read_address2,
                         dut_data1, dut_data2, ref_data1, ref_data2);
            end
        end
    endtask

    initial begin
        int seed;
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        read_address1 = 0; read_address2 = 0;
        write_address = 0; write_data = 0; write_enable = 0;

        repeat (3) @(posedge clk);
        for (int cycle = 0; cycle < 50000; cycle++) begin
            #1;
            rst           = ($urandom_range(0, 999) == 0);
            write_enable  = ($urandom_range(0, 2) != 0);
            write_address = 5'($urandom());
            write_data    = $urandom();
            read_address1 = 5'($urandom());
            read_address2 = ($urandom_range(0, 3) == 0) ? write_address : 5'($urandom());
            #1 compare("after input change");
            #(int'(SIM_CYCLES_PER_SYS_CLK) - 3) compare("before clock edge");
            @(posedge clk);
        end

        tb_util::print_result("diff_register_file", errors, checks);
        $finish();
    end

endmodule
