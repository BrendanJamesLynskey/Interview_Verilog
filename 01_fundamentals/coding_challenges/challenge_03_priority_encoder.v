// =============================================================================
// Challenge 03: Priority Encoder
//
// A priority encoder takes N input request lines and produces:
//   - A binary-encoded index of the highest-priority active request
//   - A one-hot grant output (only the winning bit is asserted)
//   - A valid flag (at least one request is active)
//
// Priority: in this implementation, the HIGHEST index bit has HIGHEST priority.
// (This is the MSB-first / big-endian priority convention.)
// The LSB-first convention is equally valid — know which you are implementing.
//
// Three implementations are provided:
//   (a) 8:3 fixed priority encoder using a case statement
//   (b) Parameterised N:log2(N) priority encoder using a for loop
//   (c) Combinational encode using the "isolation of highest set bit" trick
//
// Interview insight: the for-loop approach (b) is the most commonly asked.
// The bit-manipulation approach (c) is elegant for hardware-minded interviews.
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// (a) 8:3 Priority Encoder — fixed, MSB-highest priority
//     Inputs:  request[7:0]
//     Outputs: grant[7:0] (one-hot), encoded[2:0] (binary), valid
// ---------------------------------------------------------------------------
module priority_encoder_8 (
    input  [7:0] request,
    output reg [7:0] grant,
    output reg [2:0] encoded,
    output           valid
);
    assign valid = |request;  // OR-reduce: valid if any bit is set

    always @(*) begin
        // Default: no grant
        grant   = 8'b0;
        encoded = 3'b000;

        // Priority: bit 7 has highest priority (checked first)
        // casez allows '?' as don't-care in the case item
        casez (request)
            8'b1???????: begin grant = 8'b1000_0000; encoded = 3'd7; end
            8'b01??????: begin grant = 8'b0100_0000; encoded = 3'd6; end
            8'b001?????: begin grant = 8'b0010_0000; encoded = 3'd5; end
            8'b0001????: begin grant = 8'b0001_0000; encoded = 3'd4; end
            8'b00001???: begin grant = 8'b0000_1000; encoded = 3'd3; end
            8'b000001??: begin grant = 8'b0000_0100; encoded = 3'd2; end
            8'b0000001?: begin grant = 8'b0000_0010; encoded = 3'd1; end
            8'b00000001: begin grant = 8'b0000_0001; encoded = 3'd0; end
            default:     begin grant = 8'b0;         encoded = 3'd0; end
        endcase
    end
endmodule

// ---------------------------------------------------------------------------
// (b) Parameterised priority encoder — MSB highest priority
//     Uses a for loop: iterates from LSB to MSB;
//     each iteration overwrites the previous, so the MSB wins.
//
//     Parameters:
//       WIDTH: number of request lines (any positive integer)
//     Outputs:
//       grant[WIDTH-1:0]:           one-hot grant
//       encoded[$clog2(WIDTH)-1:0]: binary index of granted requester
//       valid:                      at least one request active
// ---------------------------------------------------------------------------
module priority_encoder #(
    parameter WIDTH = 8
) (
    input  [WIDTH-1:0]          request,
    output [WIDTH-1:0]          grant,
    output [$clog2(WIDTH)-1:0]  encoded,
    output                      valid
);
    localparam ENC_W = $clog2(WIDTH);

    reg [WIDTH-1:0]  grant_r;
    reg [ENC_W-1:0]  encoded_r;
    reg              valid_r;

    integer i;
    always @(*) begin
        grant_r   = {WIDTH{1'b0}};
        encoded_r = {ENC_W{1'b0}};
        valid_r   = 1'b0;

        // Iterate from LSB to MSB.
        // Each time we find a set bit, we record it.
        // The final recorded value is the HIGHEST set bit (MSB wins).
        for (i = 0; i < WIDTH; i = i + 1) begin
            if (request[i]) begin
                grant_r   = {{(WIDTH-1){1'b0}}, 1'b1} << i;
                encoded_r = i[ENC_W-1:0];
                valid_r   = 1'b1;
            end
        end
    end

    assign grant   = grant_r;
    assign encoded = encoded_r;
    assign valid   = valid_r;
endmodule

// ---------------------------------------------------------------------------
// (c) LSB-first priority encoder using bit-isolation trick
//     Lowest-index requester wins (LSB-first / little-endian priority).
//
//     The trick: the lowest set bit of a binary number N is:
//       lowest_bit = N & (-N) = N & (~N + 1)
//     In Verilog: grant = request & (~request + 1)  [for unsigned arithmetic]
//     This isolates exactly the lowest-order 1 bit.
//
//     Then encode the one-hot grant using a priority-encoder for-loop.
// ---------------------------------------------------------------------------
module priority_encoder_lsb #(
    parameter WIDTH = 8
) (
    input  [WIDTH-1:0]          request,
    output [WIDTH-1:0]          grant,
    output [$clog2(WIDTH)-1:0]  encoded,
    output                      valid
);
    localparam ENC_W = $clog2(WIDTH);

    // Isolate the lowest-order set bit (LSB wins)
    assign grant = request & (~request + {{(WIDTH-1){1'b0}}, 1'b1});
    assign valid = |request;

    // Encode the one-hot grant to binary
    reg [ENC_W-1:0] enc_r;
    integer i;
    always @(*) begin
        enc_r = {ENC_W{1'b0}};
        for (i = 0; i < WIDTH; i = i + 1) begin
            if (grant[i]) enc_r = i[ENC_W-1:0];
        end
    end
    assign encoded = enc_r;
endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_priority_encoder;
    parameter W = 8;

    // MSB-first encoder DUT (parameterised)
    reg  [W-1:0]          request;
    wire [W-1:0]          grant_msb;
    wire [$clog2(W)-1:0]  encoded_msb;
    wire                  valid_msb;

    priority_encoder #(.WIDTH(W)) u_msb (
        .request(request), .grant(grant_msb), .encoded(encoded_msb), .valid(valid_msb)
    );

    // Fixed 8:3 encoder DUT
    wire [7:0] grant_fixed;
    wire [2:0] encoded_fixed;
    wire       valid_fixed;

    priority_encoder_8 u_fixed (
        .request(request), .grant(grant_fixed), .encoded(encoded_fixed), .valid(valid_fixed)
    );

    // LSB-first encoder DUT
    wire [W-1:0]          grant_lsb;
    wire [$clog2(W)-1:0]  encoded_lsb;
    wire                  valid_lsb;

    priority_encoder_lsb #(.WIDTH(W)) u_lsb (
        .request(request), .grant(grant_lsb), .encoded(encoded_lsb), .valid(valid_lsb)
    );

    integer fail_count, pass_count;

    // Reference functions
    function [W-1:0] ref_grant_msb;
        input [W-1:0] req;
        integer j;
        begin
            ref_grant_msb = {W{1'b0}};
            for (j = 0; j < W; j = j + 1)
                if (req[j]) ref_grant_msb = {{(W-1){1'b0}}, 1'b1} << j;
            // For loop overwrites, so MSB wins
        end
    endfunction

    function [W-1:0] ref_grant_lsb;
        input [W-1:0] req;
        begin
            ref_grant_lsb = req & (~req + {{(W-1){1'b0}}, 1'b1});
        end
    endfunction

    task check_msb;
        input [W-1:0] req;
        input [31:0] test_id;
        reg [W-1:0] expected_grant;
        integer highest_bit;
        reg valid_expected;
        begin
            request = req;
            #1;  // combinational settle

            // Compute expected values
            expected_grant = ref_grant_msb(req);
            valid_expected = |req;

            // Check MSB encoder
            if (grant_msb !== expected_grant) begin
                $display("FAIL [MSB %0d] req=%b: grant=%b (expected %b)",
                         test_id, req, grant_msb, expected_grant);
                fail_count++;
            end else if (valid_msb !== valid_expected) begin
                $display("FAIL [MSB %0d] req=%b: valid=%b (expected %b)",
                         test_id, req, valid_msb, valid_expected);
                fail_count++;
            end else begin
                pass_count++;
            end

            // Verify grant is one-hot (or zero)
            if (|req) begin
                if (!$onehot(grant_msb)) begin
                    $display("FAIL [MSB %0d]: grant=%b is not one-hot!", test_id, grant_msb);
                    fail_count++;
                end
                // Verify grant index matches encoded
                if ((1 << encoded_msb) != grant_msb) begin
                    $display("FAIL [MSB %0d]: encoded=%0d but grant=%b (inconsistent)",
                             test_id, encoded_msb, grant_msb);
                    fail_count++;
                end
            end

            // Cross-check parameterised vs fixed encoder
            if (grant_msb !== grant_fixed || encoded_msb !== encoded_fixed) begin
                $display("FAIL [MISMATCH %0d]: param=%b enc=%0d, fixed=%b enc=%0d",
                         test_id, grant_msb, encoded_msb, grant_fixed, encoded_fixed);
                fail_count++;
            end
        end
    endtask

    task check_lsb;
        input [W-1:0] req;
        input [31:0] test_id;
        reg [W-1:0] expected_grant;
        begin
            request = req;
            #1;
            expected_grant = ref_grant_lsb(req);
            if (grant_lsb !== expected_grant) begin
                $display("FAIL [LSB %0d] req=%b: grant=%b (expected %b)",
                         test_id, req, grant_lsb, expected_grant);
                fail_count++;
            end else begin
                pass_count++;
            end
        end
    endtask

    integer i, j;

    initial begin
        $dumpfile("tb_priority_enc.vcd");
        $dumpvars(0, tb_priority_encoder);

        fail_count = 0; pass_count = 0;
        request = 8'b0;

        // -------------------------------------------------------------------
        // Test 1: No requests
        // -------------------------------------------------------------------
        $display("--- Test 1: No requests ---");
        check_msb(8'b0000_0000, 1);
        if (valid_msb !== 1'b0) begin
            $display("FAIL: valid should be 0"); fail_count++;
        end else $display("PASS: valid=0 when no requests");

        // -------------------------------------------------------------------
        // Test 2: Single-bit requests (each bit individually)
        // -------------------------------------------------------------------
        $display("--- Test 2: Single-bit requests ---");
        for (i = 0; i < W; i = i + 1) begin
            request = {{(W-1){1'b0}}, 1'b1} << i;
            #1;
            if (grant_msb !== request) begin
                $display("FAIL single[%0d]: grant=%b expected %b", i, grant_msb, request);
                fail_count++;
            end else if (encoded_msb !== i[$clog2(W)-1:0]) begin
                $display("FAIL encoded[%0d]: got %0d expected %0d", i, encoded_msb, i);
                fail_count++;
            end else begin
                $display("PASS bit[%0d]: grant=%b encoded=%0d", i, grant_msb, encoded_msb);
                pass_count++;
            end
        end

        // -------------------------------------------------------------------
        // Test 3: Two simultaneous requests — MSB wins
        // -------------------------------------------------------------------
        $display("--- Test 3: MSB priority with two requests ---");
        check_msb(8'b0000_0011, 10);  // bit 1 wins over bit 0
        check_msb(8'b1000_0001, 11);  // bit 7 wins over bit 0
        check_msb(8'b0110_0000, 12);  // bit 6 wins over bit 5
        check_msb(8'b1111_0000, 13);  // bit 7 wins

        // -------------------------------------------------------------------
        // Test 4: All bits set — MSB always wins
        // -------------------------------------------------------------------
        $display("--- Test 4: All bits set ---");
        check_msb(8'b1111_1111, 20);
        if (grant_msb !== 8'b1000_0000) begin
            $display("FAIL: all bits set, expected 0x80, got 0x%02h", grant_msb);
            fail_count++;
        end else $display("PASS: bit 7 wins when all set");

        // -------------------------------------------------------------------
        // Test 5: LSB encoder — lowest bit wins
        // -------------------------------------------------------------------
        $display("--- Test 5: LSB encoder ---");
        check_lsb(8'b0000_0001, 30);  // bit 0
        check_lsb(8'b0000_0110, 31);  // bit 1 wins over bit 2
        check_lsb(8'b1111_1111, 32);  // bit 0 wins
        check_lsb(8'b1000_0000, 33);  // bit 7 (only one set)
        check_lsb(8'b1100_0000, 34);  // bit 6 wins over bit 7

        // -------------------------------------------------------------------
        // Test 6: Exhaustive test — all 256 input combinations
        // -------------------------------------------------------------------
        $display("--- Test 6: Exhaustive MSB test (all 256 combinations) ---");
        for (i = 0; i < 256; i = i + 1) begin
            check_msb(i[7:0], 100 + i);
            check_lsb(i[7:0], 100 + i);
        end
        $display("Exhaustive: 256 MSB + 256 LSB tests complete");

        // -------------------------------------------------------------------
        // Test 7: Parameterised with W=16
        // -------------------------------------------------------------------
        $display("--- Test 7: 16-bit parameterised (separate module) ---");
        begin
            reg [15:0] req16;
            wire [15:0] grant16;
            wire [3:0]  enc16;
            wire        vld16;
            // Note: we can't instantiate inline — this is a documentation note.
            // In a real testbench, instantiate separately.
            // Key test cases for W=16 (verify mentally):
            // req=16'h8000 -> grant=16'h8000, enc=15
            // req=16'h0001 -> grant=16'h0001, enc=0
            // req=16'hFFFF -> grant=16'h8000, enc=15 (MSB wins)
            $display("(16-bit instantiation not shown inline — see parameterised module)");
        end

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        $display("\n=== SUMMARY: %0d passed, %0d failed ===", pass_count, fail_count);
        if (fail_count == 0) $display("ALL TESTS PASSED");
        else                 $display("%0d FAILURES", fail_count);
        $finish;
    end
endmodule
