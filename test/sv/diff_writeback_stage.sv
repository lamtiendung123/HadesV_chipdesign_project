/* ---------------------------------------------------------------------
 * File: diff_writeback_stage.sv
 *
 * Differential test: rtl/writeback_stage.sv against ref_writeback_stage.
 * The testbench plays the Memory Stage: a random stream of CSR instructions (on every
 * implemented CSR and some others), MRET, FENCE.I, ordinary register writes, bubbles and all
 * kinds of exceptions, plus randomly toggling interrupt lines. The CSR state is not visible
 * at the ports, so many CSR reads are mixed in: any difference in the CSR state shows up as
 * a different value in forwarding_out.
 *
 * Run: make test/sv/diff_writeback_stage
 * ---------------------------------------------------------------------
 */



module diff_writeback_stage;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    // Shared inputs
    logic [31:0]   source_data, rd_data, program_counter, next_program_counter;
    instruction::t instruction;
    pipeline_status::forwards_t status_forwards;
    logic external_interrupt = 0;
    logic timer_interrupt    = 0;

    // Outputs
    forwarding::t dut_forwarding, ref_forwarding;
    pipeline_status::backwards_t dut_status_backwards, ref_status_backwards;
    logic [31:0] dut_jump_address, ref_jump_address;

    writeback_stage dut (
        .clk(clk), .rst(rst),
        .source_data_in(source_data), .rd_data_in(rd_data), .instruction_in(instruction),
        .program_counter_in(program_counter), .next_program_counter_in(next_program_counter),
        .external_interrupt_in(external_interrupt), .timer_interrupt_in(timer_interrupt),
        .forwarding_out(dut_forwarding), .status_forwards_in(status_forwards),
        .status_backwards_out(dut_status_backwards), .jump_address_backwards_out(dut_jump_address)
    );

    ref_writeback_stage golden (
        .clk(clk), .rst(rst),
        .source_data_in(source_data), .rd_data_in(rd_data), .instruction_in(instruction),
        .program_counter_in(program_counter), .next_program_counter_in(next_program_counter),
        .external_interrupt_in(external_interrupt), .timer_interrupt_in(timer_interrupt),
        .forwarding_out(ref_forwarding), .status_forwards_in(status_forwards),
        .status_backwards_out(ref_status_backwards), .jump_address_backwards_out(ref_jump_address)
    );

    // --------------------------------------------------------------------------------------------
    int errors = 0;
    int checks = 0;

    task automatic report(input string what);
        errors++;
        if (errors <= 30) begin
            $display("(%0t) MISMATCH %s", $time, what);
            $display("     in : status=%-19s op=%-8s rd=%0d rs1=%0d csr=%03h imm=%08h src=%08h rd_data=%08h pc=%08h next=%08h irq(ext=%b,tim=%b)",
                     status_forwards.name(), instruction.op.name(), instruction.rd_address,
                     instruction.rs1_address, instruction.csr, instruction.immediate, source_data,
                     rd_data, program_counter, next_program_counter, external_interrupt, timer_interrupt);
            $display("     dut: back=%-5s jump=%08h fw(%0d,%b,%08h)", dut_status_backwards.name(),
                     dut_jump_address, dut_forwarding.address, dut_forwarding.data_valid, dut_forwarding.data);
            $display("     ref: back=%-5s jump=%08h fw(%0d,%b,%08h)", ref_status_backwards.name(),
                     ref_jump_address, ref_forwarding.address, ref_forwarding.data_valid, ref_forwarding.data);
        end
    endtask

    task automatic compare();
        checks++;
        if (dut_status_backwards !== ref_status_backwards) report("status_backwards_out");
        else if (ref_status_backwards == pipeline_status::JUMP && dut_jump_address !== ref_jump_address)
            report("jump_address_backwards_out");
        else if (dut_forwarding.address !== ref_forwarding.address) report("forwarding_out.address");
        else if (ref_forwarding.address != 0 && dut_forwarding.data_valid !== ref_forwarding.data_valid)
            report("forwarding_out.data_valid");
        else if (ref_forwarding.address != 0 && ref_forwarding.data_valid && dut_forwarding.data !== ref_forwarding.data)
            report("forwarding_out.data");
    endtask

    // --------------------------------------------------------------------------------------------
    localparam op::t CSR_OPS [6] = '{op::CSRRW, op::CSRRS, op::CSRRC, op::CSRRWI, op::CSRRSI, op::CSRRCI};
    localparam pipeline_status::forwards_t EXCEPTIONS [9] = '{
        pipeline_status::FETCH_MISALIGNED, pipeline_status::FETCH_FAULT,
        pipeline_status::ILLEGAL_INSTRUCTION, pipeline_status::LOAD_MISALIGNED,
        pipeline_status::LOAD_FAULT, pipeline_status::STORE_MISALIGNED,
        pipeline_status::STORE_FAULT, pipeline_status::ECALL, pipeline_status::EBREAK
    };

    function automatic logic [31:0] random_csr_operand();
        case ($urandom_range(0, 4))
            0:       return 32'h0000_0888 & $urandom();   // MIE/MPIE, MEIE/MTIE bits
            1:       return 32'($urandom_range(0, 31));
            2:       return 32'hFFFF_FFFF;
            default: return $urandom();
        endcase
    endfunction

    task automatic new_memory_output();
        int unsigned dice = $urandom_range(0, 99);
        instruction            = instruction::NOP;
        instruction.rd_address = 5'($urandom_range(0, 7));
        source_data            = random_csr_operand();
        rd_data                = $urandom();
        program_counter        = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};
        next_program_counter   = ($urandom_range(0, 3) == 0) ? {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00}
                                                             : program_counter + 4;
        status_forwards        = pipeline_status::VALID;
        if (dice < 45) begin
            instruction.op          = CSR_OPS[$urandom_range(0, 5)];
            instruction.csr         = csr::t'(tb_util::random_csr_address());
            instruction.rs1_address = ($urandom_range(0, 2) == 0) ? 5'b0 : 5'($urandom_range(1, 7));
            instruction.immediate   = ($urandom_range(0, 2) == 0) ? 32'b0 : source_data & 32'h1F;
            // Known, intentional difference: "csrrwi rd, csr, 0" must return the old CSR value
            // (RISC-V ISA); the reference returns 0. Keep uimm non-zero for CSRRWI.
            if (instruction.op == op::CSRRWI && instruction.immediate == 0) instruction.immediate = 32'd1;
            if (instruction.op inside {op::CSRRWI, op::CSRRSI, op::CSRRCI}) begin
                instruction.rs1_address = 5'b0;
                source_data             = instruction.immediate;
            end
            // The Execute Stage sends rd_data = 0 with every CSR instruction. (For read-only
            // zero CSRs the reference echoes rd_data_in, this RTL returns an explicit 0; with
            // the real Execute Stage in front both read 0.)
            rd_data = 32'b0;
        end
        else if (dice < 50) begin
            instruction.op         = op::MRET;
            instruction.rd_address = 5'b0;          // the decoder never sets rd for MRET/WFI
        end
        else if (dice < 54) instruction.op = op::FENCE_I;
        else if (dice < 57) begin
            instruction.op         = op::WFI;
            instruction.rd_address = 5'b0;
        end
        else if (dice < 60) instruction.op = op::FENCE;
        else if (dice < 75) instruction.op = op::ADD;
        else if (dice < 80) instruction.op = op::LW;
        else if (dice < 90) status_forwards = pipeline_status::BUBBLE;
        else begin
            status_forwards = EXCEPTIONS[$urandom_range(0, 8)];
            instruction.op  = (status_forwards == pipeline_status::ECALL)  ? op::ECALL  :
                              (status_forwards == pipeline_status::EBREAK) ? op::EBREAK : op::ADDI;
        end
    endtask

    initial begin
        int seed;
        pipeline_status::backwards_t accepted;  // what the Memory Stage saw at the last edge
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        new_memory_output();
        repeat (3) @(posedge clk);
        accepted = pipeline_status::READY;

        for (int cycle = 0; cycle < 300000; cycle++) begin
            #1;
            rst = ($urandom_range(0, 4999) == 0);
            // After a jump the pipeline in front is flushed: the next input is a BUBBLE.
            new_memory_output();
            if (accepted == pipeline_status::JUMP) begin
                status_forwards = pipeline_status::BUBBLE;
            end
            if ($urandom_range(0, 99) < 4) external_interrupt = ~external_interrupt;
            if ($urandom_range(0, 99) < 4) timer_interrupt    = ~timer_interrupt;

            #(PERIOD * 3 / 4 - 1) compare();
            accepted = ref_status_backwards;
            @(posedge clk);
        end

        tb_util::print_result("diff_writeback_stage", errors, checks);
        $finish();
    end

endmodule
