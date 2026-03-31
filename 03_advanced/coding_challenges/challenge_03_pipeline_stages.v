// =============================================================================
// Challenge 03: Parameterised N-Stage Pipeline with Valid/Ready Handshaking
//
// Architecture:
//   - AXI-Stream-style handshake: valid/ready per stage boundary.
//   - Transfer occurs only when BOTH valid AND ready are asserted.
//   - Backpressure: if a downstream stage is not ready, upstream stages stall.
//   - Each stage holds its data until the downstream stage accepts it.
//
// Handshake protocol:
//   - Source asserts valid when data is available.
//   - Sink asserts ready when it can accept data.
//   - Transfer: valid & ready both high at the clock edge.
//   - Source must NOT deassert valid until the transfer occurs.
//   - Sink may deassert ready at any time.
//
// Stage operations:
//   - Stage 0: add a constant  (result = data_in + STAGE_ADD)
//   - Stage 1: bit-reverse the lower byte
//   - Stage 2: XOR with a mask (result = data ^ STAGE_XOR)
//   (These are simple, fast operations — the pipeline structure is the key topic.)
//
// Parameters:
//   DATA_WIDTH : width of the data path
//   NUM_STAGES : number of pipeline stages
//   STAGE_ADD  : constant added in stage 0
//   STAGE_XOR  : mask XORed in stage 2
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Single pipeline stage: holds data until downstream is ready
// ---------------------------------------------------------------------------
module pipeline_stage #(
    parameter DATA_WIDTH = 32,
    parameter OPERATION  = 0,  // 0: add 1, 1: bit-reverse byte, 2: XOR mask
    parameter STAGE_PARAM = 32'h0000_0001  // operation-specific constant
) (
    input              clk,
    input              rst_n,
    // Upstream interface
    input              valid_in,
    input  [DATA_WIDTH-1:0] data_in,
    output             ready_in,   // we can accept upstream data
    // Downstream interface
    output reg         valid_out,
    output reg [DATA_WIDTH-1:0] data_out,
    input              ready_out   // downstream can accept our data
);
    // -----------------------------------------------------------------------
    // Stage logic: compute the transformed value
    // -----------------------------------------------------------------------
    function [DATA_WIDTH-1:0] transform;
        input [DATA_WIDTH-1:0] d;
        integer i;
        reg [DATA_WIDTH-1:0] result;
        begin
            case (OPERATION)
                0: transform = d + STAGE_PARAM;  // add constant
                1: begin  // bit-reverse lower 8 bits
                    result = d;
                    for (i = 0; i < 8; i = i + 1)
                        result[i] = d[7-i];
                    transform = result;
                end
                2: transform = d ^ STAGE_PARAM;  // XOR with mask
                default: transform = d;           // pass-through
            endcase
        end
    endfunction

    // -----------------------------------------------------------------------
    // Handshake: this stage can accept new input when:
    //   a) We have no valid output data (output register empty), OR
    //   b) Downstream is accepting our data this cycle (output being consumed)
    // This is the standard elastic pipeline (no "bubble" on backpressure).
    // -----------------------------------------------------------------------
    assign ready_in = !valid_out || ready_out;
    // Explanation:
    // - If valid_out=0: our output register is empty — we can accept new input.
    // - If valid_out=1 and ready_out=1: output is being taken — we can accept new input.
    // - If valid_out=1 and ready_out=0: output not accepted — we must stall (ready_in=0).

    wire transfer_in  = valid_in  && ready_in;   // input transfer this cycle
    wire transfer_out = valid_out && ready_out;   // output transfer this cycle

    // -----------------------------------------------------------------------
    // Stage register: update when:
    //   - Receiving new input (transfer_in), OR
    //   - Clearing output (transfer_out without transfer_in -- flushing)
    // -----------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            valid_out <= 1'b0;
            data_out  <= '0;
        end else begin
            if (transfer_in) begin
                // Accept and process new data
                valid_out <= 1'b1;
                data_out  <= transform(data_in);
            end else if (transfer_out) begin
                // Data was consumed, no new data — clear valid
                valid_out <= 1'b0;
            end
            // Otherwise: hold state (stalling or idle)
        end
    end

endmodule


// ---------------------------------------------------------------------------
// Pipeline top-level: chain NUM_STAGES stages
// ---------------------------------------------------------------------------
module pipeline_top #(
    parameter DATA_WIDTH = 32,
    parameter NUM_STAGES = 3,
    parameter STAGE_ADD  = 32'h0000_0001,
    parameter STAGE_XOR  = 32'hDEAD_BEEF
) (
    input              clk,
    input              rst_n,
    // External input interface
    input              valid_in,
    input  [DATA_WIDTH-1:0] data_in,
    output             ready_in,
    // External output interface
    output             valid_out,
    output [DATA_WIDTH-1:0] data_out,
    input              ready_out
);
    // Inter-stage signals: [0] is input boundary, [NUM_STAGES] is output boundary
    wire [NUM_STAGES:0]           stage_valid;
    wire [DATA_WIDTH-1:0]         stage_data  [0:NUM_STAGES];
    wire [NUM_STAGES:0]           stage_ready;

    // Connect external input to stage[0] input
    assign stage_valid[0]  = valid_in;
    assign stage_data[0]   = data_in;
    assign ready_in        = stage_ready[0];

    // Connect stage[NUM_STAGES] output to external output
    assign valid_out           = stage_valid[NUM_STAGES];
    assign data_out            = stage_data[NUM_STAGES];
    assign stage_ready[NUM_STAGES] = ready_out;

    // Instantiate NUM_STAGES pipeline stages
    genvar i;
    generate
        for (i = 0; i < NUM_STAGES; i = i + 1) begin : gen_stage
            // Assign operation and parameter based on stage index
            localparam OP    = (i == 0) ? 0 : (i == 1) ? 1 : (i == 2) ? 2 : 0;
            localparam PARAM = (i == 0) ? STAGE_ADD : (i == 2) ? STAGE_XOR : 32'd0;

            pipeline_stage #(
                .DATA_WIDTH  (DATA_WIDTH),
                .OPERATION   (OP),
                .STAGE_PARAM (PARAM)
            ) u_stage (
                .clk      (clk),
                .rst_n    (rst_n),
                .valid_in (stage_valid[i]),
                .data_in  (stage_data[i]),
                .ready_in (stage_ready[i]),
                .valid_out(stage_valid[i+1]),
                .data_out (stage_data[i+1]),
                .ready_out(stage_ready[i+1])
            );
        end
    endgenerate

endmodule


// ---------------------------------------------------------------------------
// Reference model: compute expected output for verification
// ---------------------------------------------------------------------------
function [31:0] pipeline_reference;
    input [31:0] din;
    input [31:0] add_val;
    input [31:0] xor_mask;
    integer k;
    reg [31:0] d;
    begin
        // Stage 0: add
        d = din + add_val;
        // Stage 1: bit-reverse lower byte
        begin
            reg [31:0] tmp;
            tmp = d;
            for (k = 0; k < 8; k = k + 1)
                tmp[k] = d[7-k];
            d = tmp;
        end
        // Stage 2: XOR
        d = d ^ xor_mask;
        pipeline_reference = d;
    end
endfunction


// =============================================================================
// Testbench
// =============================================================================
module tb_pipeline_top;
    parameter DW         = 32;
    parameter N_STAGES   = 3;
    parameter STAGE_ADD  = 32'h0000_0003;
    parameter STAGE_XOR  = 32'hA5A5_A5A5;

    reg         clk, rst_n;
    reg         valid_in;
    reg  [DW-1:0] data_in;
    wire        ready_in;
    wire        valid_out;
    wire [DW-1:0] data_out;
    reg         ready_out;

    pipeline_top #(
        .DATA_WIDTH(DW),
        .NUM_STAGES(N_STAGES),
        .STAGE_ADD (STAGE_ADD),
        .STAGE_XOR (STAGE_XOR)
    ) dut (
        .clk(clk), .rst_n(rst_n),
        .valid_in(valid_in), .data_in(data_in), .ready_in(ready_in),
        .valid_out(valid_out), .data_out(data_out), .ready_out(ready_out)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    // -----------------------------------------------------------------------
    // Queue to track in-flight data and expected outputs
    // -----------------------------------------------------------------------
    reg [DW-1:0] expected_queue [0:255];
    integer       eq_wr, eq_rd;

    integer pass_count, fail_count;
    integer total_in, total_out;

    // Monitor output: check every transfer at the output
    always @(posedge clk) begin
        if (valid_out && ready_out) begin
            #1;
            if (eq_rd < eq_wr) begin
                if (data_out !== expected_queue[eq_rd % 256]) begin
                    $display("FAIL [out %0d]: got 0x%08h exp 0x%08h",
                             total_out, data_out, expected_queue[eq_rd % 256]);
                    fail_count = fail_count + 1;
                end else begin
                    pass_count = pass_count + 1;
                end
                eq_rd    = eq_rd + 1;
                total_out = total_out + 1;
            end else begin
                $display("ERROR: output but no expected value in queue");
                fail_count = fail_count + 1;
            end
        end
    end

    // Monitor input: record expected output whenever a new transfer occurs
    always @(posedge clk) begin
        if (valid_in && ready_in) begin
            expected_queue[eq_wr % 256] =
                pipeline_reference(data_in, STAGE_ADD, STAGE_XOR);
            eq_wr = eq_wr + 1;
            total_in = total_in + 1;
        end
    end

    // -----------------------------------------------------------------------
    // Task: send one word into the pipeline
    // -----------------------------------------------------------------------
    task send_word;
        input [DW-1:0] data;
        begin
            @(negedge clk);
            data_in  = data;
            valid_in = 1'b1;
            // Wait until the pipeline accepts the word
            @(posedge clk);
            while (!ready_in) begin
                @(posedge clk);
            end
            #1;
            valid_in = 1'b0;
        end
    endtask

    // -----------------------------------------------------------------------
    // Task: wait for N output transfers
    // -----------------------------------------------------------------------
    task wait_outputs;
        input integer count;
        integer prev_out;
        begin
            prev_out = total_out;
            while (total_out < prev_out + count)
                @(posedge clk);
            @(posedge clk);  // one more for safety
        end
    endtask

    integer i;

    initial begin
        $dumpfile("tb_pipeline.vcd");
        $dumpvars(0, tb_pipeline_top);

        pass_count = 0; fail_count = 0;
        total_in   = 0; total_out  = 0;
        eq_wr = 0; eq_rd = 0;

        valid_in  = 0; data_in   = 0;
        ready_out = 1; rst_n     = 0;

        repeat(4) @(posedge clk);
        @(negedge clk); rst_n = 1;
        repeat(2) @(posedge clk);

        // -------------------------------------------------------------------
        // Test 1: Single word through pipeline
        // -------------------------------------------------------------------
        $display("--- Test 1: Single word ---");
        send_word(32'h0000_0001);
        wait_outputs(1);
        $display("Input %0d, Output %0d", total_in, total_out);

        // -------------------------------------------------------------------
        // Test 2: Continuous stream (no backpressure) — full throughput
        // -------------------------------------------------------------------
        $display("--- Test 2: Continuous stream (ready_out always 1) ---");
        ready_out = 1;
        for (i = 0; i < 10; i = i + 1)
            send_word($urandom);
        wait_outputs(10);
        $display("Continuous: %0d in, %0d out", total_in, total_out);

        // -------------------------------------------------------------------
        // Test 3: Backpressure — ready_out toggling
        // -------------------------------------------------------------------
        $display("--- Test 3: Backpressure (ready_out toggles) ---");
        fork
            begin : sender
                integer j;
                for (j = 0; j < 8; j = j + 1) begin
                    @(negedge clk);
                    data_in  = $urandom;
                    valid_in = 1'b1;
                    @(posedge clk);
                    while (!ready_in) @(posedge clk);
                    #1; valid_in = 1'b0;
                    // Random gap between sends
                    repeat($urandom_range(3, 0)) @(posedge clk);
                end
            end
            begin : backpressure_gen
                integer k;
                // Toggle ready_out randomly
                for (k = 0; k < 40; k = k + 1) begin
                    @(negedge clk);
                    ready_out = $urandom_range(1, 0);
                    @(posedge clk);
                end
                ready_out = 1;
            end
        join
        // Wait for all in-flight words to exit
        wait_outputs(8);
        $display("Backpressure test: %0d in, %0d out", total_in, total_out);

        // -------------------------------------------------------------------
        // Test 4: No valid (pipeline idle) — ready_out should be ignored
        // -------------------------------------------------------------------
        $display("--- Test 4: No valid (idle check) ---");
        valid_in = 1'b0;
        ready_out = 1;
        repeat(N_STAGES + 4) @(posedge clk);
        // All previous outputs should have arrived
        if (eq_wr !== eq_rd)
            $display("FAIL: %0d words still in flight after idle", eq_wr - eq_rd);
        else
            $display("PASS: all words exited pipeline correctly");

        // -------------------------------------------------------------------
        // Test 5: Stall entire pipeline (ready_out = 0) then release
        // -------------------------------------------------------------------
        $display("--- Test 5: Full stall then release ---");
        ready_out = 0;
        // Fill the pipeline
        for (i = 0; i < N_STAGES; i = i + 1) begin
            @(negedge clk);
            data_in  = 32'hBBBB_0000 + i;
            valid_in = 1'b1;
            @(posedge clk);
            while (!ready_in) @(posedge clk);
            #1;
        end
        valid_in = 0;
        // Hold stall for extra cycles
        repeat(5) @(posedge clk);
        $display("Releasing stall");
        ready_out = 1;
        wait_outputs(N_STAGES);
        $display("Stall test: all %0d words received", N_STAGES);

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        $display("\n=== Total: %0d in, %0d out, %0d pass, %0d fail ===",
                 total_in, total_out, pass_count, fail_count);
        if (fail_count == 0) $display("ALL TESTS PASSED");
        else                 $display("%0d FAILURES", fail_count);
        $finish;
    end

    // Watchdog
    initial begin
        #1_000_000;
        $display("ERROR: timeout");
        $finish;
    end
endmodule
