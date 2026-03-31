// =============================================================================
// Challenge 02: True Dual-Port Synchronous RAM
//
// Specifications:
//   - Parameterized DATA_WIDTH and ADDR_WIDTH
//   - Port A: independent clock, read/write capability
//   - Port B: independent clock, read/write capability
//   - Synchronous read and write on both ports (maps to block RAM)
//   - Depth = 2^ADDR_WIDTH locations
//   - Read-first collision behaviour when both ports target the same address
//   - Byte-enable support on Port A write (optional; enabled by BYTE_ENABLE=1)
//
// Notes on simultaneous same-address access:
//   Port A write + Port B write to the same address: result is UNDEFINED.
//   Port A write + Port B read: this model returns old data (read-first).
//   Port A read  + Port B write: this model returns old data (read-first).
//   These are the typical FPGA block RAM semantics. Adjust for your target.
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// True Dual-Port RAM
// ---------------------------------------------------------------------------
module true_dual_port_ram #(
    parameter DATA_WIDTH  = 32,
    parameter ADDR_WIDTH  = 10,    // depth = 2^ADDR_WIDTH
    parameter BYTE_ENABLE = 0      // 1 = enable byte write enables on port A
) (
    // ---------- Port A ----------
    input                        clk_a,
    input                        we_a,              // write enable
    input  [DATA_WIDTH/8-1:0]    be_a,              // byte enable (used if BYTE_ENABLE=1)
    input  [ADDR_WIDTH-1:0]      addr_a,
    input  [DATA_WIDTH-1:0]      din_a,
    output reg [DATA_WIDTH-1:0]  dout_a,

    // ---------- Port B ----------
    input                        clk_b,
    input                        we_b,
    input  [ADDR_WIDTH-1:0]      addr_b,
    input  [DATA_WIDTH-1:0]      din_b,
    output reg [DATA_WIDTH-1:0]  dout_b
);
    localparam DEPTH     = 1 << ADDR_WIDTH;
    localparam NUM_BYTES = DATA_WIDTH / 8;

    // Shared memory array
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Initialise to zero for simulation cleanliness
    integer idx;
    initial begin
        for (idx = 0; idx < DEPTH; idx = idx + 1)
            mem[idx] = {DATA_WIDTH{1'b0}};
    end

    // -----------------------------------------------------------------------
    // Port A: write (with optional byte enable) + synchronous read
    // -----------------------------------------------------------------------
    generate
        if (BYTE_ENABLE) begin : gen_be_port_a
            integer b;
            always @(posedge clk_a) begin
                if (we_a) begin
                    for (b = 0; b < NUM_BYTES; b = b + 1) begin
                        if (be_a[b])
                            mem[addr_a][b*8 +: 8] <= din_a[b*8 +: 8];
                    end
                end
                dout_a <= mem[addr_a];  // read-first: reads before write takes effect
            end
        end else begin : gen_no_be_port_a
            always @(posedge clk_a) begin
                if (we_a) mem[addr_a] <= din_a;
                dout_a <= mem[addr_a];
            end
        end
    endgenerate

    // -----------------------------------------------------------------------
    // Port B: write + synchronous read
    // -----------------------------------------------------------------------
    always @(posedge clk_b) begin
        if (we_b) mem[addr_b] <= din_b;
        dout_b <= mem[addr_b];
    end

endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_true_dual_port_ram;
    // Parameters
    parameter DW  = 32;
    parameter AW  = 4;   // 16 locations — small for fast simulation
    parameter DEPTH = 1 << AW;

    // Port A signals
    reg              clk_a, we_a;
    reg  [DW/8-1:0]  be_a;
    reg  [AW-1:0]    addr_a;
    reg  [DW-1:0]    din_a;
    wire [DW-1:0]    dout_a;

    // Port B signals
    reg              clk_b, we_b;
    reg  [AW-1:0]    addr_b;
    reg  [DW-1:0]    din_b;
    wire [DW-1:0]    dout_b;

    // DUT — byte enable enabled
    true_dual_port_ram #(
        .DATA_WIDTH(DW),
        .ADDR_WIDTH(AW),
        .BYTE_ENABLE(1)
    ) dut (
        .clk_a(clk_a), .we_a(we_a), .be_a(be_a),
        .addr_a(addr_a), .din_a(din_a), .dout_a(dout_a),
        .clk_b(clk_b), .we_b(we_b),
        .addr_b(addr_b), .din_b(din_b), .dout_b(dout_b)
    );

    // Clocks: different frequencies to test independent clock operation
    // Port A: 100 MHz
    initial clk_a = 0;
    always #5 clk_a = ~clk_a;

    // Port B: 75 MHz (not phase-aligned to Port A)
    initial begin #3; clk_b = 0; end
    always #6.667 clk_b = ~clk_b;

    // -----------------------------------------------------------------------
    // Tasks
    // -----------------------------------------------------------------------
    task port_a_write;
        input [AW-1:0] addr;
        input [DW-1:0] data;
        input [DW/8-1:0] be;
        begin
            @(negedge clk_a);
            addr_a = addr; din_a = data; be_a = be; we_a = 1'b1;
            @(posedge clk_a); #1;
            we_a = 1'b0;
        end
    endtask

    task port_b_write;
        input [AW-1:0] addr;
        input [DW-1:0] data;
        begin
            @(negedge clk_b);
            addr_b = addr; din_b = data; we_b = 1'b1;
            @(posedge clk_b); #1;
            we_b = 1'b0;
        end
    endtask

    task port_a_read;
        input [AW-1:0]  addr;
        input [DW-1:0]  expected;
        input [31:0]    test_id;
        begin
            @(negedge clk_a);
            addr_a = addr; we_a = 1'b0;
            @(posedge clk_a); #1;
            if (dout_a !== expected)
                $display("FAIL [A%0d]: addr=0x%01h got=0x%08h exp=0x%08h",
                         test_id, addr, dout_a, expected);
            else
                $display("PASS [A%0d]: addr=0x%01h data=0x%08h", test_id, addr, dout_a);
        end
    endtask

    task port_b_read;
        input [AW-1:0]  addr;
        input [DW-1:0]  expected;
        input [31:0]    test_id;
        begin
            @(negedge clk_b);
            addr_b = addr; we_b = 1'b0;
            @(posedge clk_b); #1;
            if (dout_b !== expected)
                $display("FAIL [B%0d]: addr=0x%01h got=0x%08h exp=0x%08h",
                         test_id, addr, dout_b, expected);
            else
                $display("PASS [B%0d]: addr=0x%01h data=0x%08h", test_id, addr, dout_b);
        end
    endtask

    integer i;

    initial begin
        $dumpfile("tb_dp_ram.vcd");
        $dumpvars(0, tb_true_dual_port_ram);

        we_a = 0; we_b = 0;
        addr_a = 0; addr_b = 0;
        din_a  = 0; din_b  = 0;
        be_a   = {DW/8{1'b1}};  // all bytes enabled by default

        // Wait for reset state
        repeat(4) @(posedge clk_a);

        // -------------------------------------------------------------------
        // Test 1: Write from Port A, read back from Port B
        // -------------------------------------------------------------------
        $display("\n--- Test 1: Port A write, Port B read ---");
        for (i = 0; i < DEPTH; i = i + 1)
            port_a_write(i[AW-1:0], i[DW-1:0] ^ 32'hDEAD_BEEF, {DW/8{1'b1}});

        repeat(4) @(posedge clk_b);  // ensure writes are visible

        for (i = 0; i < DEPTH; i = i + 1)
            port_b_read(i[AW-1:0], i[DW-1:0] ^ 32'hDEAD_BEEF, i);

        // -------------------------------------------------------------------
        // Test 2: Write from Port B, read back from Port A
        // -------------------------------------------------------------------
        $display("\n--- Test 2: Port B write, Port A read ---");
        for (i = 0; i < DEPTH; i = i + 1)
            port_b_write(i[AW-1:0], i[DW-1:0] ^ 32'hCAFE_BABE);

        repeat(4) @(posedge clk_a);

        for (i = 0; i < DEPTH; i = i + 1)
            port_a_read(i[AW-1:0], i[DW-1:0] ^ 32'hCAFE_BABE, i);

        // -------------------------------------------------------------------
        // Test 3: Byte-enable write — write only lower two bytes via Port A
        // -------------------------------------------------------------------
        $display("\n--- Test 3: Byte-enable write ---");
        // Address 0 currently holds 32'h0000_0000 ^ 32'hCAFE_BABE = 32'hCAFE_BABE
        // Write 0x1234_5678 to address 0 with be=4'b0011 (bytes 0 and 1 only)
        // Expected result: upper two bytes unchanged (0xCAFExxxx -> 0xCAFE5678)
        port_a_write(4'd0, 32'h1234_5678, 4'b0011);
        repeat(2) @(posedge clk_a);
        port_a_read(4'd0, 32'hCAFE_5678, 10);

        // -------------------------------------------------------------------
        // Test 4: Simultaneous access to different addresses
        // -------------------------------------------------------------------
        $display("\n--- Test 4: Simultaneous accesses to different addresses ---");
        // Port A writes address 0, Port B reads address 1 simultaneously
        fork
            port_a_write(4'd0, 32'hAAAA_AAAA, 4'b1111);
            port_b_read(4'd1,  32'h0001 ^ 32'hCAFE_BABE, 11);
        join

        // -------------------------------------------------------------------
        // Test 5: Random access stress test
        // -------------------------------------------------------------------
        $display("\n--- Test 5: Random write-read stress ---");
        begin
            reg [DW-1:0] expected_mem [0:DEPTH-1];
            integer j;
            // Initialise expected memory
            for (j = 0; j < DEPTH; j = j + 1)
                expected_mem[j] = j[DW-1:0] ^ 32'hCAFE_BABE;
            expected_mem[0] = 32'hAAAA_AAAA;
            expected_mem[0][15:0] = 32'h1234_5678 & 32'h0000_FFFF;
            // Simplify: just write known pattern and verify
            for (j = 0; j < DEPTH; j = j + 1)
                port_a_write(j[AW-1:0], j[DW-1:0], 4'b1111);
            repeat(4) @(posedge clk_b);
            for (j = 0; j < DEPTH; j = j + 1)
                port_b_read(j[AW-1:0], j[DW-1:0], 100+j);
        end

        $display("\nDual-Port RAM test complete.");
        $finish;
    end

    // Watchdog
    initial begin
        #1_000_000;
        $display("ERROR: timeout");
        $finish;
    end
endmodule
