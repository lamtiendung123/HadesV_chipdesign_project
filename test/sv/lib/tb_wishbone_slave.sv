/* ---------------------------------------------------------------------
 * File: tb_wishbone_slave.sv
 *
 * Wishbone slave model for the differential testbenches.
 *
 * Latency and error behaviour are derived from a hash of the word address only, so two
 * masters that issue identical requests see identical slaves. That is what makes it possible
 * to compare a module against its golden reference cycle by cycle.
 *
 *   latency 0  : ack/err in the same cycle as the request (like the RAM, which answers on the
 *                falling edge, or the combinational test peripheral)
 *   latency n  : ack/err n cycles later (registered peripherals, stall registers)
 *   addresses outside [VALID_LOW, VALID_HIGH) always answer with err
 *
 * A small 256-word memory makes stores visible to later loads.
 * ---------------------------------------------------------------------
 */



module tb_wishbone_slave #(
    parameter int          MAX_LATENCY   = 3,
    parameter int          SLOW_PERCENT  = 30,  // share of addresses with latency > 0
    parameter int          ERROR_PERCENT = 5,   // share of addresses that answer with err
    parameter logic [31:0] VALID_LOW     = 32'h0000_0000,
    parameter logic [31:0] VALID_HIGH    = 32'hFFFF_FFFF
) (
    input logic clk,
    input logic rst,
    wishbone_interface.slave wb
);

    logic        request;
    logic [31:0] hash;
    logic [7:0]  latency;
    logic        error_response;
    logic [7:0]  counter;

    assign request = wb.cyc && wb.stb;
    assign hash    = wb.adr * 32'h9E37_79B1;

    always_comb begin
        if (MAX_LATENCY == 0 || int'(hash[31:24]) % 100 >= SLOW_PERCENT) begin
            latency = 8'd0;
        end
        else begin
            latency = 8'(1 + int'(hash[23:16]) % MAX_LATENCY);
        end
    end

    assign error_response = (wb.adr < VALID_LOW) || (wb.adr >= VALID_HIGH)
                         || (int'(hash[15:8]) % 100 < ERROR_PERCENT);

    always_ff @(posedge clk) begin
        if (rst || !request || wb.ack || wb.err) begin
            counter <= 8'd0;
        end
        else begin
            counter <= counter + 8'd1;
        end
    end

    assign wb.ack = request && !error_response && (counter == latency);
    assign wb.err = request &&  error_response && (counter == latency);

    // Backing store: 256 words, initialised from the address hash.
    logic [31:0] memory [256];

    initial begin
        for (int i = 0; i < 256; i++) begin
            memory[i] = 32'(i) * 32'h0101_0101 ^ 32'hA5C3_0F96;
        end
    end

    always_ff @(posedge clk) begin
        if (wb.ack && wb.we) begin
            for (int b = 0; b < 4; b++) begin
                if (wb.sel[b]) memory[wb.adr[7:0]][8*b +: 8] <= wb.dat_mosi[8*b +: 8];
            end
        end
    end

    assign wb.dat_miso = (wb.ack && !wb.we) ? memory[wb.adr[7:0]] : 32'b0;

endmodule
