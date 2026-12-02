/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: register_file.sv  -  TUTORIAL SKELETON, Exercise 3 (see tutorial/WORKBOOK.md)
 *
 * 32 x 32-bit register file x0..x31 (Instruction Guide 5.2.2):
 * two asynchronous read ports, one synchronous write port, x0 always reads 0.
 * Answer Q3.1 and Q3.2 in the workbook before you start.
 *
 * Check: make test/sv/test_example        (official example testbench)
 *        make test/sv/diff_register_file  (comparison with ref_register_file)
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

    // TODO(Ex3): the storage array.

    // TODO(Ex3, Q3.2): write port. Decide whether the array is cleared on reset
    //                  (and what that costs on the FPGA). Never write x0.

    // TODO(Ex3, Q3.1): read ports - combinational. Do you need a write-to-read bypass here?

    // TODO: Delete the following line and implement this module.
    ref_register_file golden(.*);

endmodule
