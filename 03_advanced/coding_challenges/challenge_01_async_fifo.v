// =============================================================================
// Challenge 01: Asynchronous FIFO with Gray-Code Pointers
//
// This is the canonical dual-clock FIFO design, following the methodology
// described in Clifford Cummings' SNUG-2002 paper:
// "Simulation and Synthesis Techniques for Asynchronous FIFO Design".
//
// Key design decisions:
//   - Gray-coded pointers: adjacent values differ by exactly 1 bit,
//     so only one bit changes per pointer increment. This means only
//     one bit needs to be synchronised at a time, avoiding multi-bit CDC.
//   - Extra MSB in pointers: the N+1-bit pointer distinguishes full from
//     empty when the N-bit address is the same:
//       empty = (wr_ptr == rd_ptr) — all bits equal
//       full  = (wr_ptr[N] != rd_ptr[N]) && (wr_ptr[N-1:0] == rd_ptr[N-1:0])
//     In gray code form, the full condition checks the top TWO bits (inverted)
//     and all lower bits equal.
//   - Dual reset: write and read domains each have their own reset (rst_n_w, rst_n_r).
//     In real designs both should come from a reset synchronizer in their domain.
//
// Parameters:
//   DATA_WIDTH: width of each FIFO entry (default 32)
//   ADDR_WIDTH: log2(depth). Depth = 2^ADDR_WIDTH (default 4 = 16 entries)
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Asynchronous FIFO
// ---------------------------------------------------------------------------
module async_fifo #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4    // depth = 2^4 = 16 entries
) (
    // Write side
    input                    clk_w,
    input                    rst_n_w,
    input                    wr_en,
    input  [DATA_WIDTH-1:0]  din,
    output                   full,

    // Read side
    input                    clk_r,
    input                    rst_n_r,
    input                    rd_en,
    output [DATA_WIDTH-1:0]  dout,
    output                   empty
);
    localparam DEPTH = 1 << ADDR_WIDTH;

    // -----------------------------------------------------------------------
    // Shared memory (written from write domain, read from read domain)
    // -----------------------------------------------------------------------
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // -----------------------------------------------------------------------
    // Write domain: binary and gray-coded write pointer
    // -----------------------------------------------------------------------
    reg [ADDR_WIDTH:0] wr_ptr_bin;   // binary, ADDR_WIDTH+1 bits
    wire [ADDR_WIDTH:0] wr_ptr_gray; // gray-coded version

    // Gray code: g[i] = b[i] ^ b[i+1]
    assign wr_ptr_gray = wr_ptr_bin ^ (wr_ptr_bin >> 1);

    // Read pointer gray code synchronised into write domain (2-FF sync)
    (* ASYNC_REG = "TRUE" *)
    reg [ADDR_WIDTH:0] rd_gray_sync1_w, rd_gray_sync2_w;

    // Write domain state
    always @(posedge clk_w or negedge rst_n_w) begin
        if (!rst_n_w) begin
            wr_ptr_bin    <= '0;
            rd_gray_sync1_w <= '0;
            rd_gray_sync2_w <= '0;
        end else begin
            // Synchronise read pointer gray code into write domain
            rd_gray_sync1_w <= rd_ptr_gray;   // rd_ptr_gray: defined in read domain below
            rd_gray_sync2_w <= rd_gray_sync1_w;
            // Increment write pointer if write is enabled and FIFO is not full
            if (wr_en && !full)
                wr_ptr_bin <= wr_ptr_bin + 1'b1;
        end
    end

    // Write memory
    always @(posedge clk_w) begin
        if (wr_en && !full)
            mem[wr_ptr_bin[ADDR_WIDTH-1:0]] <= din;
    end

    // Full flag: generated in write domain
    // In gray code, full when write pointer has wrapped one more time than read pointer.
    // The standard formula for gray-code full:
    //   full = (wr_ptr_gray[N]   != rd_gray_sync[N]) &&
    //          (wr_ptr_gray[N-1] != rd_gray_sync[N-1]) &&
    //          (wr_ptr_gray[N-2:0] == rd_gray_sync[N-2:0])
    // Which simplifies to: compare top 2 bits inverted, rest same.
    assign full = (wr_ptr_gray[ADDR_WIDTH]   != rd_gray_sync2_w[ADDR_WIDTH]) &&
                  (wr_ptr_gray[ADDR_WIDTH-1] != rd_gray_sync2_w[ADDR_WIDTH-1]) &&
                  (wr_ptr_gray[ADDR_WIDTH-2:0] == rd_gray_sync2_w[ADDR_WIDTH-2:0]);

    // -----------------------------------------------------------------------
    // Read domain: binary and gray-coded read pointer
    // -----------------------------------------------------------------------
    reg [ADDR_WIDTH:0] rd_ptr_bin;
    wire [ADDR_WIDTH:0] rd_ptr_gray;

    assign rd_ptr_gray = rd_ptr_bin ^ (rd_ptr_bin >> 1);

    // Write pointer gray code synchronised into read domain (2-FF sync)
    (* ASYNC_REG = "TRUE" *)
    reg [ADDR_WIDTH:0] wr_gray_sync1_r, wr_gray_sync2_r;

    // Read domain state
    always @(posedge clk_r or negedge rst_n_r) begin
        if (!rst_n_r) begin
            rd_ptr_bin    <= '0;
            wr_gray_sync1_r <= '0;
            wr_gray_sync2_r <= '0;
        end else begin
            // Synchronise write pointer gray code into read domain
            wr_gray_sync1_r <= wr_ptr_gray;
            wr_gray_sync2_r <= wr_gray_sync1_r;
            // Increment read pointer if read is enabled and FIFO is not empty
            if (rd_en && !empty)
                rd_ptr_bin <= rd_ptr_bin + 1'b1;
        end
    end

    // Empty flag: generated in read domain
    // Empty when read and write gray-coded pointers are equal (both at same position)
    assign empty = (rd_ptr_gray == wr_gray_sync2_r);

    // Memory read: asynchronous for immediate data availability
    // For block RAM synthesis, change to registered read and add FWFT logic.
    assign dout = mem[rd_ptr_bin[ADDR_WIDTH-1:0]];

endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_async_fifo;
    parameter DW  = 8;
    parameter AW  = 3;    // 8-entry FIFO
    parameter DEPTH = 1 << AW;

    // Write domain
    reg         clk_w, rst_n_w, wr_en;
    reg  [DW-1:0] din;
    wire        full;

    // Read domain
    reg         clk_r, rst_n_r, rd_en;
    wire [DW-1:0] dout;
    wire        empty;

    async_fifo #(.DATA_WIDTH(DW), .ADDR_WIDTH(AW)) dut (
        .clk_w(clk_w), .rst_n_w(rst_n_w), .wr_en(wr_en), .din(din), .full(full),
        .clk_r(clk_r), .rst_n_r(rst_n_r), .rd_en(rd_en), .dout(dout), .empty(empty)
    );

    // Asynchronous clocks: write=100 MHz, read=75 MHz, different phases
    initial clk_w = 0;
    always #5 clk_w = ~clk_w;    // 100 MHz

    initial begin #3; clk_r = 0; end
    always #6.67 clk_r = ~clk_r; // 75 MHz

    // Reference model: simple queue for comparing data
    reg [DW-1:0] ref_queue [0:255];
    integer      ref_wr_idx, ref_rd_idx;
    integer      pass_count, fail_count;

    task ref_push;
        input [DW-1:0] data;
        begin
            ref_queue[ref_wr_idx] = data;
            ref_wr_idx = ref_wr_idx + 1;
        end
    endtask

    task ref_pop;
        output [DW-1:0] data;
        begin
            data = ref_queue[ref_rd_idx];
            ref_rd_idx = ref_rd_idx + 1;
        end
    endtask

    initial begin
        $dumpfile("tb_async_fifo.vcd");
        $dumpvars(0, tb_async_fifo);

        pass_count  = 0; fail_count = 0;
        ref_wr_idx  = 0; ref_rd_idx = 0;
        wr_en = 0; rd_en = 0; din = 0;
        rst_n_w = 0; rst_n_r = 0;

        repeat(4) @(posedge clk_w);
        repeat(4) @(posedge clk_r);
        @(negedge clk_w); rst_n_w = 1;
        @(negedge clk_r); rst_n_r = 1;

        // -----------------------------------------------------------------------
        // Test 1: Verify empty at reset
        // -----------------------------------------------------------------------
        @(posedge clk_r); #1;
        if (!empty) begin
            $display("FAIL: FIFO should be empty after reset"); fail_count++;
        end else $display("PASS: FIFO empty after reset");

        // -----------------------------------------------------------------------
        // Test 2: Write DEPTH entries (fill FIFO), verify full
        // -----------------------------------------------------------------------
        $display("--- Test 2: Fill FIFO ---");
        repeat(DEPTH) begin
            @(negedge clk_w);
            din   = $urandom % 256;
            wr_en = 1'b1;
            @(posedge clk_w); #1;
            wr_en = 1'b0;
            ref_push(din);
        end

        // Wait for write pointers to propagate to read domain
        repeat(5) @(posedge clk_r);
        if (!full) begin
            $display("FAIL: FIFO should be full"); fail_count++;
        end else $display("PASS: FIFO full flag correct");

        // -----------------------------------------------------------------------
        // Test 3: Write while full should be ignored
        // -----------------------------------------------------------------------
        $display("--- Test 3: Write while full ---");
        @(negedge clk_w);
        din   = 8'hFF;
        wr_en = 1'b1;
        @(posedge clk_w); #1;
        wr_en = 1'b0;
        // Data should NOT have been written (FIFO full)
        // Verify by reading all entries and checking against reference

        // -----------------------------------------------------------------------
        // Test 4: Read all entries and verify correctness
        // -----------------------------------------------------------------------
        $display("--- Test 4: Read and verify all entries ---");
        begin
            reg [DW-1:0] expected;
            repeat(DEPTH) begin
                @(negedge clk_r);
                rd_en = 1'b1;
                @(posedge clk_r); #1;
                rd_en = 1'b0;
                ref_pop(expected);
                repeat(3) @(posedge clk_r);  // allow synchroniser to settle
                if (dout !== expected) begin
                    $display("FAIL: got %0h, expected %0h", dout, expected);
                    fail_count++;
                end else begin
                    pass_count++;
                end
            end
        end

        // Verify empty after reading all entries
        repeat(5) @(posedge clk_r);
        if (!empty) begin
            $display("FAIL: FIFO should be empty after reading all"); fail_count++;
        end else $display("PASS: FIFO empty after reading all");

        // -----------------------------------------------------------------------
        // Test 5: Simultaneous read and write
        // -----------------------------------------------------------------------
        $display("--- Test 5: Simultaneous read and write ---");
        ref_wr_idx = 0; ref_rd_idx = 0;
        begin
            integer i;
            reg [DW-1:0] wr_val;

            // Write 4 entries first
            for (i = 0; i < 4; i = i + 1) begin
                @(negedge clk_w);
                wr_val = $urandom % 256;
                din    = wr_val;
                wr_en  = 1'b1;
                @(posedge clk_w); #1;
                wr_en  = 1'b0;
                ref_push(wr_val);
            end

            repeat(4) @(posedge clk_r); // allow sync

            // Now simultaneously write and read for 8 cycles
            fork
                begin : wr_thread
                    integer j;
                    for (j = 0; j < 8; j = j + 1) begin
                        @(negedge clk_w);
                        wr_val = $urandom % 256;
                        din    = wr_val;
                        wr_en  = !full;
                        @(posedge clk_w); #1;
                        if (wr_en) ref_push(wr_val);
                        wr_en = 0;
                    end
                end
                begin : rd_thread
                    reg [DW-1:0] exp_val;
                    integer k;
                    for (k = 0; k < 8; k = k + 1) begin
                        repeat(2) @(posedge clk_r);
                        @(negedge clk_r);
                        rd_en = !empty;
                        @(posedge clk_r); #1;
                        if (rd_en) begin
                            ref_pop(exp_val);
                            if (dout !== exp_val) begin
                                $display("FAIL [simultaneous]: got %0h exp %0h", dout, exp_val);
                                fail_count++;
                            end else pass_count++;
                        end
                        rd_en = 0;
                    end
                end
            join
        end

        // -----------------------------------------------------------------------
        // Summary
        // -----------------------------------------------------------------------
        $display("\n=== SUMMARY: %0d passed, %0d failed ===", pass_count, fail_count);
        $finish;
    end

    // Watchdog
    initial begin
        #1_000_000;
        $display("ERROR: simulation timeout");
        $finish;
    end
endmodule
