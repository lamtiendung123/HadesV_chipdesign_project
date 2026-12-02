/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: cpu.sv  -  TUTORIAL SKELETON, Exercise 1 (see tutorial/WORKBOOK.md)
 *
 * Wire the five pipeline stages of Figure 5.1 together:
 *
 *   Fetch -> Decode -> Execute -> Memory -> Writeback
 *
 *   forwards  (left to right) : data + status_forwards     (registered in each stage)
 *   backwards (right to left) : status_backwards + jump_address (combinational chain)
 *   forwarding                : Execute, Memory, Writeback -> Decode
 *
 * Answer Q1.1 - Q1.3 in the workbook before you start.
 */



module cpu (
    input logic clk,
    input logic rst,

    wishbone_interface.master memory_fetch_port,
    wishbone_interface.master memory_mem_port,

    input logic external_interrupt_in,
    input logic timer_interrupt_in
);

    // --------------------------------------------------------------------------------------------
    // |                                   Inter-stage signals                                    |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex1): declare one signal per stage output. A naming scheme that scales:
    //            <producing stage>_<signal>, e.g. fetch_instruction, decode_rs1_data,
    //            execute_forwarding, memory_status_backwards (what Memory sends to Execute).
    //
    //   Fetch  -> Decode   : instruction, program counter, status_forwards
    //   Decode -> Execute  : rs1/rs2 data, program counter, decoded instruction, status_forwards
    //   Execute -> Memory  : source data, rd data, instruction, pc, next pc, status_forwards
    //   Memory -> Writeback: same as Execute -> Memory
    //   forwarding         : execute_forwarding, memory_forwarding, writeback_forwarding
    //   backwards          : decode/execute/memory/writeback _status_backwards and _jump_address

    // --------------------------------------------------------------------------------------------
    // |                                         Stages                                           |
    // --------------------------------------------------------------------------------------------

    // TODO(Ex1): instantiate fetch_stage, decode_stage, execute_stage, memory_stage and
    //            writeback_stage. Connect every port explicitly (Appendix B.2), e.g.
    //
    //   fetch_stage fetch (
    //       .clk(clk),
    //       .rst(rst),
    //       .wb(memory_fetch_port),
    //       ...
    //   );
    //
    //   Checks before you simulate:
    //     - each stage's status_backwards_in comes from the stage AFTER it
    //     - Writeback has no status_backwards_in / jump_address_backwards_in (Q7.7: why?)
    //     - Decode receives the forwarding outputs of all three later stages

    // TODO: Delete the following line and implement this module.
    ref_cpu golden(.*);

endmodule
