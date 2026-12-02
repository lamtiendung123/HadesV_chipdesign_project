/* ---------------------------------------------------------------------
 * File: diff_memory_stage.sv
 *
 * Differential test: rtl/memory_stage.sv against ref_memory_stage.
 * The testbench plays the Execute Stage (random loads/stores of every width with aligned and
 * misaligned addresses, mixed with other instructions, held while Memory stalls) and the
 * Writeback Stage (READY, sometimes JUMP). Each module talks to its own Wishbone slave model
 * that answers after 0..3 cycles or with an error.
 * Compared every cycle: registered outputs, forwarding_out, backwards status and the bus.
 *
 * Run: make test/sv/diff_memory_stage
 * ---------------------------------------------------------------------
 */



module diff_memory_stage;
    import clk_params::*;

    localparam int PERIOD = int'(SIM_CYCLES_PER_SYS_CLK);

    logic clk = 1;
    logic rst = 1;
    initial forever #(PERIOD / 2) clk = ~clk;

    // Shared inputs
    logic [31:0]   source_data, rd_data, program_counter, next_program_counter;
    instruction::t instruction;
    pipeline_status::forwards_t  status_forwards;
    pipeline_status::backwards_t status_backwards;
    logic [31:0]   jump_address;

    // Buses and slaves
    wishbone_interface dut_bus();
    wishbone_interface ref_bus();
    tb_wishbone_slave #(.MAX_LATENCY(3), .SLOW_PERCENT(40), .ERROR_PERCENT(8))
        dut_slave (.clk(clk), .rst(rst), .wb(dut_bus.slave));
    tb_wishbone_slave #(.MAX_LATENCY(3), .SLOW_PERCENT(40), .ERROR_PERCENT(8))
        ref_slave (.clk(clk), .rst(rst), .wb(ref_bus.slave));

    // Outputs
    logic [31:0]   dut_source, dut_rd, dut_pc, dut_next_pc, ref_source, ref_rd, ref_pc, ref_next_pc;
    instruction::t dut_instruction, ref_instruction;
    forwarding::t  dut_forwarding, ref_forwarding;
    pipeline_status::forwards_t  dut_status_forwards, ref_status_forwards;
    pipeline_status::backwards_t dut_status_backwards, ref_status_backwards;
    logic [31:0]   dut_jump_address, ref_jump_address;

    memory_stage dut (
        .clk(clk), .rst(rst), .wb(dut_bus.master),
        .source_data_in(source_data), .rd_data_in(rd_data), .instruction_in(instruction),
        .program_counter_in(program_counter), .next_program_counter_in(next_program_counter),
        .source_data_reg_out(dut_source), .rd_data_reg_out(dut_rd),
        .instruction_reg_out(dut_instruction), .program_counter_reg_out(dut_pc),
        .next_program_counter_reg_out(dut_next_pc), .forwarding_out(dut_forwarding),
        .status_forwards_in(status_forwards), .status_forwards_out(dut_status_forwards),
        .status_backwards_in(status_backwards), .status_backwards_out(dut_status_backwards),
        .jump_address_backwards_in(jump_address), .jump_address_backwards_out(dut_jump_address)
    );

    ref_memory_stage golden (
        .clk(clk), .rst(rst), .wb(ref_bus.master),
        .source_data_in(source_data), .rd_data_in(rd_data), .instruction_in(instruction),
        .program_counter_in(program_counter), .next_program_counter_in(next_program_counter),
        .source_data_reg_out(ref_source), .rd_data_reg_out(ref_rd),
        .instruction_reg_out(ref_instruction), .program_counter_reg_out(ref_pc),
        .next_program_counter_reg_out(ref_next_pc), .forwarding_out(ref_forwarding),
        .status_forwards_in(status_forwards), .status_forwards_out(ref_status_forwards),
        .status_backwards_in(status_backwards), .status_backwards_out(ref_status_backwards),
        .jump_address_backwards_in(jump_address), .jump_address_backwards_out(ref_jump_address)
    );

    // --------------------------------------------------------------------------------------------
    int errors = 0;
    int checks = 0;

    task automatic report(input string what);
        errors++;
        if (errors <= 30) begin
            $display("(%0t) MISMATCH %s", $time, what);
            $display("     in : status=%-12s op=%-8s rd=%0d addr=%08h src=%08h back=%s",
                     status_forwards.name(), instruction.op.name(), instruction.rd_address,
                     rd_data, source_data, status_backwards.name());
            $display("     dut: status=%-16s back=%-5s fw(%0d,%b,%08h) rd=%08h | cyc=%b stb=%b adr=%08h sel=%b we=%b mosi=%08h ack=%b err=%b",
                     dut_status_forwards.name(), dut_status_backwards.name(),
                     dut_forwarding.address, dut_forwarding.data_valid, dut_forwarding.data, dut_rd,
                     dut_bus.cyc, dut_bus.stb, dut_bus.adr, dut_bus.sel, dut_bus.we, dut_bus.dat_mosi,
                     dut_bus.ack, dut_bus.err);
            $display("     ref: status=%-16s back=%-5s fw(%0d,%b,%08h) rd=%08h | cyc=%b stb=%b adr=%08h sel=%b we=%b mosi=%08h ack=%b err=%b",
                     ref_status_forwards.name(), ref_status_backwards.name(),
                     ref_forwarding.address, ref_forwarding.data_valid, ref_forwarding.data, ref_rd,
                     ref_bus.cyc, ref_bus.stb, ref_bus.adr, ref_bus.sel, ref_bus.we, ref_bus.dat_mosi,
                     ref_bus.ack, ref_bus.err);
        end
    endtask

    function automatic logic [31:0] lane_mask(input logic [3:0] sel);
        return {{8{sel[3]}}, {8{sel[2]}}, {8{sel[1]}}, {8{sel[0]}}};
    endfunction

    task automatic compare();
        checks++;
        if (dut_bus.cyc !== ref_bus.cyc || dut_bus.stb !== ref_bus.stb) report("wishbone cyc/stb");
        else if (ref_bus.cyc && ref_bus.stb &&
                 (dut_bus.adr !== ref_bus.adr || dut_bus.we !== ref_bus.we || dut_bus.sel !== ref_bus.sel))
            report("wishbone adr/we/sel");
        else if (ref_bus.cyc && ref_bus.stb && ref_bus.we &&
                 ((dut_bus.dat_mosi & lane_mask(ref_bus.sel)) !== (ref_bus.dat_mosi & lane_mask(ref_bus.sel))))
            report("wishbone dat_mosi");
        else if (dut_status_backwards !== ref_status_backwards) report("status_backwards_out");
        else if (dut_forwarding.address !== ref_forwarding.address) report("forwarding_out.address");
        else if (ref_forwarding.address != 0 && dut_forwarding.data_valid !== ref_forwarding.data_valid)
            report("forwarding_out.data_valid");
        else if (ref_forwarding.address != 0 && ref_forwarding.data_valid && dut_forwarding.data !== ref_forwarding.data)
            report("forwarding_out.data");
        else if (dut_status_forwards !== ref_status_forwards) report("status_forwards_out");
        else if (ref_status_forwards != pipeline_status::BUBBLE && dut_pc !== ref_pc)
            report("program_counter_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID &&
                 (dut_instruction !== ref_instruction || dut_next_pc !== ref_next_pc))
            report("instruction/next_pc_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_rd !== ref_rd)
            report("rd_data_reg_out");
        else if (ref_status_forwards == pipeline_status::VALID && dut_source !== ref_source)
            report("source_data_reg_out");
    endtask

    // --------------------------------------------------------------------------------------------
    localparam op::t MEMORY_OPS [8] = '{op::LB, op::LH, op::LW, op::LBU, op::LHU, op::SB, op::SH, op::SW};
    localparam op::t OTHER_OPS  [6] = '{op::ADDI, op::LUI, op::JAL, op::CSRRW, op::CSRRSI, op::BEQ};

    task automatic new_execute_output();
        int unsigned dice = $urandom_range(0, 99);
        instruction             = instruction::NOP;
        instruction.op          = ($urandom_range(0, 9) < 7) ? MEMORY_OPS[$urandom_range(0, 7)]
                                                             : OTHER_OPS[$urandom_range(0, 5)];
        instruction.rd_address  = 5'($urandom_range(0, 7));
        instruction.rs1_address = 5'($urandom_range(0, 7));
        instruction.immediate   = $urandom();
        // word address 0..1023 (some answer with err), random byte offset 25% of the time
        rd_data                 = {20'b0, 10'($urandom()), ($urandom_range(0, 3) == 0) ? 2'($urandom()) : 2'b00};
        source_data             = $urandom();
        program_counter         = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};
        next_program_counter    = program_counter + 4;
        if      (dice < 80) status_forwards = pipeline_status::VALID;
        else if (dice < 92) status_forwards = pipeline_status::BUBBLE;
        else                status_forwards = pipeline_status::ILLEGAL_INSTRUCTION;
    endtask

    initial begin
        int seed;
        pipeline_status::backwards_t accepted;
        if (!$value$plusargs("seed=%d", seed)) seed = 1;
        void'($urandom(seed));

        status_backwards = pipeline_status::READY;
        jump_address     = 0;
        new_execute_output();
        repeat (3) @(posedge clk);
        accepted = pipeline_status::READY;

        for (int cycle = 0; cycle < 200000; cycle++) begin
            #1;
            rst = ($urandom_range(0, 1999) == 0);
            if (accepted == pipeline_status::JUMP) begin
                new_execute_output();
                status_forwards = pipeline_status::BUBBLE;
            end
            else if (accepted == pipeline_status::READY) begin
                new_execute_output();
            end
            // The Writeback Stage never stalls. It can only jump while it holds an instruction,
            // i.e. when our output register is not a BUBBLE (so never during a transfer).
            status_backwards = (ref_status_forwards != pipeline_status::BUBBLE && $urandom_range(0, 99) < 25)
                             ? pipeline_status::JUMP : pipeline_status::READY;
            jump_address     = {30'($urandom_range(0, 32'h3FFF_FFFF)), 2'b00};

            #(PERIOD * 3 / 4 - 1) compare();
            accepted = rst ? pipeline_status::READY : ref_status_backwards;
            @(posedge clk);
        end

        tb_util::print_result("diff_memory_stage", errors, checks);
        $finish();
    end

endmodule
