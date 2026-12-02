/* Copyright (c) 2024 Tobias Scheipel, David Beikircher, Florian Riedl
 * Embedded Architectures & Systems Group, Graz University of Technology
 * SPDX-License-Identifier: MIT
 * ---------------------------------------------------------------------
 * File: writeback_stage.sv
 *
 * Writeback Stage (Exercise 7): register write-back, CSRs, exceptions and interrupts.
 *
 *   rd_data_in, source_data_in        : result for rd / CSR operand from the Memory Stage
 *   instruction_in, program_counter_in: the instruction that completes in this cycle
 *   next_program_counter_in           : where execution continues after it
 *   external/timer_interrupt_in       : level-sensitive interrupt requests (MEIP / MTIP)
 *   forwarding_out                    : register write of this cycle (also the register file
 *                                       write port in the Decode Stage)
 *   status_backwards_out              : JUMP on a trap, MRET or FENCE.I; never STALL
 *   jump_address_backwards_out        : mtvec, mepc or next PC
 *
 * Every cycle in which a non-BUBBLE instruction arrives, this stage computes the CSR state
 * after the instruction (CSR write, MRET), then checks for a trap on top of it:
 *   exception (status is an error) -> mepc = PC of the instruction, nothing else committed
 *   interrupt (MIE and MEIE/MTIE and MEIP/MTIP, with the updated flags) -> the instruction
 *       completes normally and mepc = the PC that would have run next
 * Exceptions win over interrupts. External interrupts win over timer interrupts.
 */



module writeback_stage (
    input logic clk,
    input logic rst,

    // Inputs
    input logic [31:0]   source_data_in,
    input logic [31:0]   rd_data_in,
    input instruction::t instruction_in,
    input logic [31:0]   program_counter_in,
    input logic [31:0]   next_program_counter_in,

    // Interrupt signals
    input logic external_interrupt_in,
    input logic timer_interrupt_in,

    // Outputs
    output forwarding::t forwarding_out,

    // Pipeline control
    input  pipeline_status::forwards_t  status_forwards_in,
    output pipeline_status::backwards_t status_backwards_out,
    output logic [31:0] jump_address_backwards_out
);

    // --------------------------------------------------------------------------------------------
    // |                                  Bit positions and codes                                 |
    // --------------------------------------------------------------------------------------------

    localparam int MSTATUS_MIE  = 3;
    localparam int MSTATUS_MPIE = 7;
    localparam int MIE_MTIE     = 7;   // also MIP.MTIP
    localparam int MIE_MEIE     = 11;  // also MIP.MEIP

    localparam logic [31:0] CAUSE_MACHINE_TIMER    = {1'b1, 31'd7};
    localparam logic [31:0] CAUSE_MACHINE_EXTERNAL = {1'b1, 31'd11};

    function automatic logic [31:0] exception_cause(input pipeline_status::forwards_t status);
        case (status)
            pipeline_status::FETCH_MISALIGNED:    return 32'd0;
            pipeline_status::FETCH_FAULT:         return 32'd1;
            pipeline_status::ILLEGAL_INSTRUCTION: return 32'd2;
            pipeline_status::EBREAK:              return 32'd3;
            pipeline_status::LOAD_MISALIGNED:     return 32'd4;
            pipeline_status::LOAD_FAULT:          return 32'd5;
            pipeline_status::STORE_MISALIGNED:    return 32'd6;
            pipeline_status::STORE_FAULT:         return 32'd7;
            pipeline_status::ECALL:               return 32'd11;
            default:                              return 32'd2;
        endcase
    endfunction

    // --------------------------------------------------------------------------------------------
    // |                                      CSR registers                                       |
    // --------------------------------------------------------------------------------------------

    logic        mstatus_mie;
    logic        mstatus_mpie;
    logic        mie_meie;
    logic        mie_mtie;
    logic        mip_meip;   // registered copy of external_interrupt_in
    logic        mip_mtip;   // registered copy of timer_interrupt_in
    logic [31:0] mtvec;
    logic [31:0] mscratch;
    logic [31:0] mepc;
    logic [31:0] mcause;
    logic [63:0] mcycle;
    logic [63:0] minstret;

    // --------------------------------------------------------------------------------------------
    // |                                 Instruction classification                               |
    // --------------------------------------------------------------------------------------------

    logic completes;       // an instruction (valid or faulting) leaves the pipeline
    logic valid;           // ... and it executed without exception
    logic exception;

    assign completes = (status_forwards_in != pipeline_status::BUBBLE);
    assign valid     = (status_forwards_in == pipeline_status::VALID);
    assign exception = completes && !valid;

    logic is_csr;
    logic is_mret;
    logic is_fence_i;
    logic writes_register; // the instruction architecturally writes rd

    always_comb begin
        is_csr          = 1'b0;
        is_mret         = 1'b0;
        is_fence_i      = 1'b0;
        writes_register = 1'b0;
        case (instruction_in.op)
            op::CSRRW, op::CSRRS, op::CSRRC,
            op::CSRRWI, op::CSRRSI, op::CSRRCI: begin
                is_csr          = 1'b1;
                writes_register = 1'b1;
            end
            op::LUI, op::AUIPC, op::JAL, op::JALR,
            op::LB, op::LH, op::LW, op::LBU, op::LHU,
            op::ADDI, op::SLTI, op::SLTIU, op::XORI, op::ORI, op::ANDI,
            op::SLLI, op::SRLI, op::SRAI,
            op::ADD, op::SUB, op::SLL, op::SLT, op::SLTU,
            op::XOR, op::SRL, op::SRA, op::OR, op::AND:  writes_register = 1'b1;
            op::MRET:                                    is_mret         = 1'b1;
            // FENCE.I (and FENCE) carry a reserved rd field that must be ignored.
            op::FENCE_I:                                 is_fence_i      = 1'b1;
            default: ;
        endcase
    end

    // --------------------------------------------------------------------------------------------
    // |                                        CSR read                                          |
    // --------------------------------------------------------------------------------------------

    logic [31:0] mstatus_value;
    logic [31:0] mie_value;
    logic [31:0] mip_value;

    always_comb begin
        mstatus_value = 32'b0;
        mstatus_value[MSTATUS_MIE]  = mstatus_mie;
        mstatus_value[MSTATUS_MPIE] = mstatus_mpie;

        mie_value = 32'b0;
        mie_value[MIE_MEIE] = mie_meie;
        mie_value[MIE_MTIE] = mie_mtie;

        mip_value = 32'b0;
        mip_value[MIE_MEIE] = mip_meip;
        mip_value[MIE_MTIE] = mip_mtip;
    end

    logic [31:0] csr_read_value;

    always_comb begin
        case (instruction_in.csr)
            csr::MSTATUS:   csr_read_value = mstatus_value;
            csr::MIE:       csr_read_value = mie_value;
            csr::MIP:       csr_read_value = mip_value;
            csr::MTVEC:     csr_read_value = mtvec;
            csr::MSCRATCH:  csr_read_value = mscratch;
            csr::MEPC:      csr_read_value = mepc;
            csr::MCAUSE:    csr_read_value = mcause;
            csr::MCYCLE:    csr_read_value = mcycle[31:0];
            csr::MCYCLEH:   csr_read_value = mcycle[63:32];
            csr::MINSTRET:  csr_read_value = minstret[31:0];
            csr::MINSTRETH: csr_read_value = minstret[63:32];
            default:        csr_read_value = 32'b0; // all other CSRs are read-only zero
        endcase
    end

    // --------------------------------------------------------------------------------------------
    // |                                        CSR write                                         |
    // --------------------------------------------------------------------------------------------

    logic        csr_write;
    logic [31:0] csr_write_value;

    always_comb begin
        csr_write       = 1'b0;
        csr_write_value = source_data_in;
        if (valid && is_csr) begin
            case (instruction_in.op)
                op::CSRRW, op::CSRRWI: begin
                    csr_write       = 1'b1;
                    csr_write_value = source_data_in;
                end
                op::CSRRS: begin
                    csr_write       = (instruction_in.rs1_address != 5'b0);
                    csr_write_value = csr_read_value | source_data_in;
                end
                op::CSRRC: begin
                    csr_write       = (instruction_in.rs1_address != 5'b0);
                    csr_write_value = csr_read_value & ~source_data_in;
                end
                op::CSRRSI: begin
                    csr_write       = (instruction_in.immediate[4:0] != 5'b0);
                    csr_write_value = csr_read_value | source_data_in;
                end
                op::CSRRCI: begin
                    csr_write       = (instruction_in.immediate[4:0] != 5'b0);
                    csr_write_value = csr_read_value & ~source_data_in;
                end
                default: ;
            endcase
        end
    end

    function automatic logic writes(input logic enable, input csr::t written, input csr::t target);
        return enable && (written == target);
    endfunction

    // --------------------------------------------------------------------------------------------
    // |                        CSR state after the instruction (before traps)                    |
    // --------------------------------------------------------------------------------------------

    logic        mstatus_mie_next;
    logic        mstatus_mpie_next;
    logic        mie_meie_next;
    logic        mie_mtie_next;
    logic [31:0] mtvec_next;
    logic [31:0] mscratch_next;
    logic [31:0] mepc_next;
    logic [31:0] mcause_next;
    logic [63:0] mcycle_next;
    logic [63:0] minstret_next;

    always_comb begin
        // CSR instruction
        mstatus_mie_next  = writes(csr_write, instruction_in.csr, csr::MSTATUS)
                          ? csr_write_value[MSTATUS_MIE] : mstatus_mie;
        mstatus_mpie_next = writes(csr_write, instruction_in.csr, csr::MSTATUS)
                          ? csr_write_value[MSTATUS_MPIE] : mstatus_mpie;
        mie_meie_next     = writes(csr_write, instruction_in.csr, csr::MIE)
                          ? csr_write_value[MIE_MEIE] : mie_meie;
        mie_mtie_next     = writes(csr_write, instruction_in.csr, csr::MIE)
                          ? csr_write_value[MIE_MTIE] : mie_mtie;
        mtvec_next        = writes(csr_write, instruction_in.csr, csr::MTVEC)
                          ? {csr_write_value[31:2], 2'b00} : mtvec;
        mscratch_next     = writes(csr_write, instruction_in.csr, csr::MSCRATCH)
                          ? csr_write_value : mscratch;
        mepc_next         = writes(csr_write, instruction_in.csr, csr::MEPC)
                          ? {csr_write_value[31:2], 2'b00} : mepc;
        mcause_next       = writes(csr_write, instruction_in.csr, csr::MCAUSE)
                          ? csr_write_value : mcause;

        // Counters: count first, then a CSR write replaces the written half. mcycle counts every
        // clock, minstret every instruction that completes without exception.
        mcycle_next   = mcycle + 64'd1;
        minstret_next = minstret + {63'b0, valid};

        if (writes(csr_write, instruction_in.csr, csr::MCYCLE)) begin
            mcycle_next[31:0] = csr_write_value;
        end
        if (writes(csr_write, instruction_in.csr, csr::MCYCLEH)) begin
            mcycle_next[63:32] = csr_write_value;
        end
        if (writes(csr_write, instruction_in.csr, csr::MINSTRET)) begin
            minstret_next[31:0] = csr_write_value;
        end
        if (writes(csr_write, instruction_in.csr, csr::MINSTRETH)) begin
            minstret_next[63:32] = csr_write_value;
        end

        // MRET: return from trap
        if (valid && is_mret) begin
            mstatus_mie_next  = mstatus_mpie;
            mstatus_mpie_next = 1'b1;
        end
    end

    // --------------------------------------------------------------------------------------------
    // |                                     Trap decision                                        |
    // --------------------------------------------------------------------------------------------

    logic external_pending;
    logic timer_pending;
    logic interrupt;
    logic trap;

    assign external_pending = mip_meip && mie_meie_next && mstatus_mie_next;
    assign timer_pending    = mip_mtip && mie_mtie_next && mstatus_mie_next;
    assign interrupt        = completes && (external_pending || timer_pending);
    assign trap             = exception || interrupt;

    // Where the program continues after this instruction if no trap is taken.
    logic [31:0] continue_address;
    assign continue_address = is_mret ? mepc : next_program_counter_in;

    // --------------------------------------------------------------------------------------------
    // |                                      CSR registers                                       |
    // --------------------------------------------------------------------------------------------

    // Only mstatus.MIE and mcause are reset (Instruction Guide 5.5.1, privileged spec 3.4: "all
    // other hart state is unspecified"). Software must set up mtvec, mie, ... before it enables
    // interrupts, and MIE = 0 guarantees that nothing can trap before it has done so.
    always_ff @(posedge clk) begin
        if (rst) begin
            mstatus_mie  <= 1'b0;
            mcause       <= 32'b0;
        end
        else begin
            // MIP follows the interrupt lines with one cycle of delay. The register keeps the
            // peripheral logic (e.g. the 64-bit mtime >= mtimecmp compare) out of the
            // combinational path trap -> backwards status -> memory bus.
            mip_meip     <= external_interrupt_in;
            mip_mtip     <= timer_interrupt_in;

            mie_meie     <= mie_meie_next;
            mie_mtie     <= mie_mtie_next;
            mtvec        <= mtvec_next;
            mscratch     <= mscratch_next;

            if (trap) begin
                // Enter the trap handler on top of the instruction's own effects
                // (for an exception the instruction had none, so *_next == current value).
                mstatus_mpie <= mstatus_mie_next;
                mstatus_mie  <= 1'b0;
                if (exception) begin
                    mepc   <= program_counter_in;   // always 4-byte aligned
                    mcause <= exception_cause(status_forwards_in);
                end
                else begin
                    mepc   <= continue_address;     // always 4-byte aligned
                    mcause <= external_pending ? CAUSE_MACHINE_EXTERNAL : CAUSE_MACHINE_TIMER;
                end
            end
            else begin
                mstatus_mie  <= mstatus_mie_next;
                mstatus_mpie <= mstatus_mpie_next;
                mepc         <= mepc_next;
                mcause       <= mcause_next;
            end
        end
    end

    // The counters are not reset: the privileged spec leaves their value after reset arbitrary,
    // and dropping the reset removes a 64-bit reset multiplexer from each of them. They start at
    // 0 after FPGA configuration and simply keep counting through a button reset (the golden
    // reference behaves the same way).
    always_ff @(posedge clk) begin
        mcycle   <= mcycle_next;
        minstret <= minstret_next;
    end

    // --------------------------------------------------------------------------------------------
    // |                                       Forwarding                                         |
    // --------------------------------------------------------------------------------------------

    always_comb begin
        forwarding_out.address    = valid ? instruction_in.rd_address : 5'b0;
        forwarding_out.data       = is_csr ? csr_read_value : rd_data_in;
        forwarding_out.data_valid = valid && writes_register;
    end

    // rs2 is never needed this late in the pipeline.
    /* verilator lint_off UNUSEDSIGNAL */
    logic unused_rs2;
    assign unused_rs2 = |instruction_in.rs2_address;
    /* verilator lint_on UNUSEDSIGNAL */

    // --------------------------------------------------------------------------------------------
    // |                                    Backwards status                                      |
    // --------------------------------------------------------------------------------------------

    always_comb begin
        if (trap) begin
            // mtvec_next equals mtvec unless the completing instruction itself wrote mtvec.
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = mtvec_next;
        end
        else if (valid && (is_mret || is_fence_i)) begin
            status_backwards_out       = pipeline_status::JUMP;
            jump_address_backwards_out = continue_address;
        end
        else begin
            status_backwards_out       = pipeline_status::READY;
            jump_address_backwards_out = next_program_counter_in;
        end
    end

endmodule
