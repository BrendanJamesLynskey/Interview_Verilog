// =============================================================================
// Challenge 02: Universal Shift Register
//
// A universal shift register supports four operating modes:
//   Mode 0 (HOLD):        Output unchanged — hold current value
//   Mode 1 (SHIFT_LEFT):  Shift left by 1; serial_in feeds bit 0
//   Mode 2 (SHIFT_RIGHT): Shift right by 1; serial_in feeds bit WIDTH-1
//   Mode 3 (LOAD):        Parallel load from data_in
//
// This file also demonstrates:
//   a) Simple SIPO (Serial-In, Parallel-Out) shift register
//   b) Simple PISO (Parallel-In, Serial-Out) shift register
//   c) Universal shift register (full-featured)
//
// Design notes:
//   - Always use nonblocking assignments (<=) in sequential always blocks.
//   - Serial input: a single bit that enters the shift register from one end.
//   - Serial output: the bit leaving the other end during shift.
//   - The WIDTH parameter controls the register size.
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// (a) SIPO: Serial-In, Parallel-Out shift register
//     - Data enters one bit at a time at serial_in
//     - After WIDTH clock cycles, the entire word is available on data_out
// ---------------------------------------------------------------------------
module sipo #(
    parameter WIDTH = 8
) (
    input              clk,
    input              rst_n,
    input              shift_en,  // enable shifting
    input              serial_in, // 1-bit serial input
    output [WIDTH-1:0] data_out   // parallel output
);
    reg [WIDTH-1:0] shift_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            shift_reg <= {WIDTH{1'b0}};
        else if (shift_en)
            shift_reg <= {shift_reg[WIDTH-2:0], serial_in}; // shift left, new bit at LSB
    end

    assign data_out = shift_reg;
endmodule

// ---------------------------------------------------------------------------
// (b) PISO: Parallel-In, Serial-Out shift register
//     - Load parallel data on load pulse
//     - Shift out one bit per clock cycle; MSB exits first
// ---------------------------------------------------------------------------
module piso #(
    parameter WIDTH = 8
) (
    input              clk,
    input              rst_n,
    input              load,        // 1=parallel load, 0=shift out
    input  [WIDTH-1:0] data_in,     // parallel input
    output             serial_out,  // 1-bit serial output (MSB first)
    output             empty        // all bits shifted out
);
    reg [WIDTH-1:0] shift_reg;
    reg [$clog2(WIDTH):0] bit_count; // how many bits have been shifted

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shift_reg <= {WIDTH{1'b0}};
            bit_count <= '0;
        end else if (load) begin
            shift_reg <= data_in;
            bit_count <= '0;
        end else if (!empty) begin
            shift_reg <= {shift_reg[WIDTH-2:0], 1'b0}; // shift left; MSB exits
            bit_count <= bit_count + 1'b1;
        end
    end

    assign serial_out = shift_reg[WIDTH-1]; // MSB goes out first
    assign empty      = (bit_count == WIDTH);
endmodule

// ---------------------------------------------------------------------------
// (c) Universal Shift Register
//     mode[1:0]:
//       00: HOLD        — output unchanged
//       01: SHIFT_LEFT  — shift left; serial_in enters at bit [0]
//       10: SHIFT_RIGHT — shift right; serial_in enters at bit [WIDTH-1]
//       11: LOAD        — parallel load from data_in
// ---------------------------------------------------------------------------
module shift_register #(
    parameter WIDTH = 8
) (
    input              clk,
    input              rst_n,
    input  [1:0]       mode,        // operating mode
    input              serial_in,   // serial input for shift modes
    input  [WIDTH-1:0] data_in,     // parallel input for load mode
    output [WIDTH-1:0] data_out,    // parallel output (always visible)
    output             serial_out_l, // serial output: left-shift exit bit (MSB)
    output             serial_out_r  // serial output: right-shift exit bit (LSB)
);
    localparam HOLD        = 2'b00;
    localparam SHIFT_LEFT  = 2'b01;
    localparam SHIFT_RIGHT = 2'b10;
    localparam LOAD        = 2'b11;

    reg [WIDTH-1:0] shift_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shift_reg <= {WIDTH{1'b0}};
        end else begin
            case (mode)
                HOLD:        shift_reg <= shift_reg;                                   // hold
                SHIFT_LEFT:  shift_reg <= {shift_reg[WIDTH-2:0], serial_in};           // shift left
                SHIFT_RIGHT: shift_reg <= {serial_in, shift_reg[WIDTH-1:1]};           // shift right
                LOAD:        shift_reg <= data_in;                                      // parallel load
                default:     shift_reg <= shift_reg;
            endcase
        end
    end

    assign data_out     = shift_reg;
    assign serial_out_l = shift_reg[WIDTH-1]; // exits at MSB during left shift
    assign serial_out_r = shift_reg[0];       // exits at LSB during right shift
endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_shift_register;
    parameter W = 8;

    // Universal shift register DUT
    reg          clk, rst_n;
    reg  [1:0]   mode;
    reg          serial_in;
    reg  [W-1:0] data_in;
    wire [W-1:0] data_out;
    wire         sol, sor;  // serial out left/right

    shift_register #(.WIDTH(W)) dut (
        .clk(clk), .rst_n(rst_n),
        .mode(mode), .serial_in(serial_in), .data_in(data_in),
        .data_out(data_out), .serial_out_l(sol), .serial_out_r(sor)
    );

    // SIPO DUT
    reg  sipo_en, sipo_in;
    wire [W-1:0] sipo_out;
    sipo #(.WIDTH(W)) u_sipo (
        .clk(clk), .rst_n(rst_n), .shift_en(sipo_en),
        .serial_in(sipo_in), .data_out(sipo_out)
    );

    // PISO DUT
    reg  piso_load;
    reg  [W-1:0] piso_in;
    wire piso_out, piso_empty;
    piso #(.WIDTH(W)) u_piso (
        .clk(clk), .rst_n(rst_n), .load(piso_load),
        .data_in(piso_in), .serial_out(piso_out), .empty(piso_empty)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    integer fail_count;

    task check;
        input [W-1:0] expected;
        input [31:0]  test_id;
        begin
            #1;
            if (data_out !== expected) begin
                $display("FAIL [%0d]: got 0x%02h expected 0x%02h (mode=%b serial=%b)",
                         test_id, data_out, expected, mode, serial_in);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS [%0d]: data_out=0x%02h", test_id, data_out);
            end
        end
    endtask

    integer i;
    reg [W-1:0] expected_reg;

    initial begin
        $dumpfile("tb_shift_reg.vcd");
        $dumpvars(0, tb_shift_register);

        fail_count = 0;
        mode = 2'b00; serial_in = 0; data_in = 0;
        sipo_en = 0; sipo_in = 0;
        piso_load = 0; piso_in = 0;
        rst_n = 0;

        repeat(3) @(posedge clk);
        @(negedge clk); rst_n = 1;
        repeat(2) @(posedge clk);

        // -------------------------------------------------------------------
        // Test 1: Parallel Load
        // -------------------------------------------------------------------
        $display("--- Test 1: Parallel Load ---");
        @(negedge clk);
        mode     = 2'b11;   // LOAD
        data_in  = 8'hA5;
        @(posedge clk);
        check(8'hA5, 1);

        // -------------------------------------------------------------------
        // Test 2: Hold mode — value should not change
        // -------------------------------------------------------------------
        $display("--- Test 2: Hold ---");
        @(negedge clk); mode = 2'b00;  // HOLD
        repeat(3) @(posedge clk);
        check(8'hA5, 2);  // still 0xA5

        // -------------------------------------------------------------------
        // Test 3: Shift left with serial_in=0
        // 0xA5 = 1010_0101
        // Left shift: 0100_1010 -> 1001_0100 -> 0010_1000 -> 0101_0000
        // -------------------------------------------------------------------
        $display("--- Test 3: Shift left (serial_in=0) ---");
        mode      = 2'b01;  // SHIFT_LEFT
        serial_in = 1'b0;
        expected_reg = 8'hA5;
        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk);
            // Check serial_out_l BEFORE the shift (it's the current MSB)
            @(posedge clk); #1;
            expected_reg = {expected_reg[W-2:0], 1'b0};  // left shift
            if (data_out !== expected_reg) begin
                $display("FAIL shift_left[%0d]: got 0x%02h exp 0x%02h", i, data_out, expected_reg);
                fail_count++;
            end
        end
        $display("After 4 left shifts (0xA5 -> 0x50): 0x%02h", data_out);

        // -------------------------------------------------------------------
        // Test 4: Shift left with serial_in=1 (shift in ones)
        // -------------------------------------------------------------------
        $display("--- Test 4: Shift left (serial_in=1) ---");
        // Load 0x00 first
        @(negedge clk); mode = 2'b11; data_in = 8'h00;
        @(posedge clk); #1;
        @(negedge clk); mode = 2'b01; serial_in = 1'b1;  // SHIFT_LEFT, in=1

        expected_reg = 8'h00;
        for (i = 0; i < W; i = i + 1) begin
            @(posedge clk); #1;
            expected_reg = {expected_reg[W-2:0], 1'b1};  // shift in ones from right
            @(negedge clk);
        end
        if (data_out !== 8'hFF) begin
            $display("FAIL: after %0d left shifts of 1s, expected 0xFF, got 0x%02h", W, data_out);
            fail_count++;
        end else $display("PASS: shift left 1s gives 0xFF");

        // -------------------------------------------------------------------
        // Test 5: Shift right
        // Load 0xFF, shift right with serial_in=0
        // Each shift: MSB fills with 0, LSB exits
        // -------------------------------------------------------------------
        $display("--- Test 5: Shift right (serial_in=0) ---");
        @(negedge clk); mode = 2'b11; data_in = 8'hFF;
        @(posedge clk); #1;
        @(negedge clk); mode = 2'b10; serial_in = 1'b0;  // SHIFT_RIGHT

        expected_reg = 8'hFF;
        for (i = 0; i < W; i = i + 1) begin
            @(posedge clk); #1;
            expected_reg = {1'b0, expected_reg[W-1:1]};
            @(negedge clk);
        end
        if (data_out !== 8'h00) begin
            $display("FAIL: after %0d right shifts, expected 0x00, got 0x%02h", W, data_out);
            fail_count++;
        end else $display("PASS: shift right zeros gives 0x00");

        // -------------------------------------------------------------------
        // Test 6: Serial output verification (left shift)
        // Load 0xAB = 1010_1011, shift left, check MSB exits correctly
        // -------------------------------------------------------------------
        $display("--- Test 6: Serial output (left shift) ---");
        @(negedge clk); mode = 2'b11; data_in = 8'hAB;
        @(posedge clk); #1;
        begin
            reg [W-1:0] expected_serial;
            expected_serial = 8'hAB;
            @(negedge clk); mode = 2'b01; serial_in = 1'b0;

            for (i = 0; i < W; i = i + 1) begin
                // sol is the MSB BEFORE the shift
                if (sol !== expected_serial[W-1]) begin
                    $display("FAIL serial_out_l[%0d]: got %b exp %b", i, sol, expected_serial[W-1]);
                    fail_count++;
                end
                @(posedge clk); #1;
                expected_serial = {expected_serial[W-2:0], 1'b0};
                @(negedge clk);
            end
            $display("Serial output test complete");
        end

        // -------------------------------------------------------------------
        // Test 7: SIPO — shift in 0xC3 (1100_0011) MSB first
        // -------------------------------------------------------------------
        $display("--- Test 7: SIPO ---");
        @(negedge clk); rst_n = 0;
        @(posedge clk); @(negedge clk); rst_n = 1;
        sipo_en = 1;
        begin
            reg [W-1:0] test_data;
            test_data = 8'hC3;  // 1100_0011
            for (i = W-1; i >= 0; i = i - 1) begin
                @(negedge clk);
                sipo_in = test_data[i];  // MSB first
                @(posedge clk);
            end
            #1;
            if (sipo_out !== 8'hC3) begin
                $display("FAIL SIPO: got 0x%02h expected 0xC3", sipo_out);
                fail_count++;
            end else $display("PASS SIPO: received 0x%02h", sipo_out);
        end
        sipo_en = 0;

        // -------------------------------------------------------------------
        // Test 8: PISO — load 0x5A, shift out and verify
        // -------------------------------------------------------------------
        $display("--- Test 8: PISO ---");
        @(negedge clk);
        piso_in   = 8'h5A;  // 0101_1010
        piso_load = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); piso_load = 1'b0;

        begin
            reg [W-1:0] received;
            received = 8'h00;
            for (i = 0; i < W; i = i + 1) begin
                @(negedge clk);
                @(posedge clk); #1;
                received = {received[W-2:0], piso_out};  // MSB first
            end
            // After W shifts, received should equal 5A (MSB first output)
            // received[W-1] = bit W-1 of 5A, ..., received[0] = bit 0 of 5A
            if (received !== 8'h5A) begin
                $display("FAIL PISO: shifted out 0x%02h expected 0x5A", received);
                fail_count++;
            end else $display("PASS PISO: shifted out 0x5A correctly");
            if (!piso_empty) begin
                $display("FAIL PISO: empty flag not set after %0d shifts", W);
                fail_count++;
            end else $display("PASS PISO: empty flag set after all shifts");
        end

        // -------------------------------------------------------------------
        // Test 9: Random test — load random, shift left N times, compare
        // -------------------------------------------------------------------
        $display("--- Test 9: Random shift-left test ---");
        begin
            reg [W-1:0] rnd_val, expected_val;
            integer j;
            for (j = 0; j < 20; j = j + 1) begin
                rnd_val = $urandom % 256;
                // Load
                @(negedge clk); mode = 2'b11; data_in = rnd_val;
                @(posedge clk); #1;

                expected_val = rnd_val;
                @(negedge clk); mode = 2'b01; serial_in = 1'b0;

                // Shift left W/2 times
                repeat(W/2) begin
                    @(posedge clk); #1;
                    expected_val = {expected_val[W-2:0], 1'b0};
                    @(negedge clk);
                end
                if (data_out !== expected_val) begin
                    $display("FAIL random[%0d]: 0x%02h << %0d => got 0x%02h exp 0x%02h",
                             j, rnd_val, W/2, data_out, expected_val);
                    fail_count++;
                end
            end
            $display("Random shift test: 20 tests complete");
        end

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        if (fail_count == 0) $display("\nALL TESTS PASSED");
        else                 $display("\n%0d FAILURES", fail_count);
        $finish;
    end

    // Watchdog
    initial begin
        #500_000;
        $display("ERROR: timeout");
        $finish;
    end
endmodule
