/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: register_file.sv
 *
 * The 32 x 32-bit integer register file x0..x31 (Exercise 3).
 *
 *   read_address1/2, read_data1/2 : two asynchronous (combinational) read ports
 *   write_address/data/enable     : one synchronous write port (rising clock edge)
 *
 * x0 is hard-wired to zero: writes to it are ignored and reads always return 0.
 * There is no write-to-read bypass here; a value written in cycle n is visible on the read
 * ports from cycle n+1. The Decode Stage covers that cycle through its forwarding unit
 * (wb_forwarding_in), so the register file itself stays a plain RAM.
 *
 * The array is cleared on reset (one write per clock edge is all a LUT-RAM could do,
 * so a reset here makes Vivado build the registers from flip-flops instead).
 */



module register_file (
    input logic clk,
    input logic rst,
    // read ports
    input  logic [4:0]  read_address1,
    output logic [31:0] read_data1,
    input  logic [4:0]  read_address2,
    output logic [31:0] read_data2,
    // write port
    input  logic [4:0]  write_address,
    input  logic [31:0] write_data,
    input  logic        write_enable
);

    // Entry 0 exists only to keep the indexing simple: it is never written and never read,
    // so synthesis removes it.
    logic [31:0] register_bank [32];

    always_ff @(posedge clk) begin
        if (rst) begin
            for (int i = 0; i < 32; i++) begin
                register_bank[i] <= 32'b0;
            end
        end
        else begin
            if (write_enable && write_address != 5'b0) begin
                register_bank[write_address] <= write_data;
            end
        end
    end

    assign read_data1 = (read_address1 == 5'b0) ? 32'b0 : register_bank[read_address1];
    assign read_data2 = (read_address2 == 5'b0) ? 32'b0 : register_bank[read_address2];

endmodule
