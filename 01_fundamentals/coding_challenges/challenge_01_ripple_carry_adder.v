// =============================================================================
// Challenge 01: N-Bit Ripple Carry Adder
//
// Implementation approach:
//   - A 1-bit full adder computes sum and carry from a, b, and carry-in.
//   - The N-bit ripple carry adder chains WIDTH full adders, where the carry-out
//     of each bit feeds the carry-in of the next.
//   - The generate loop is used to instantiate WIDTH full adders structurally.
//
// The name "ripple carry" comes from the fact that carry ripples from bit 0
// to bit N-1 in series — this creates a critical path proportional to WIDTH.
// For faster addition, use carry-lookahead or carry-select adders.
//
// Parameters:
//   WIDTH: number of bits in each operand (default 8)
//
// Inputs:
//   a[WIDTH-1:0], b[WIDTH-1:0]: operands
//   cin: carry-in (can be used to cascade adders)
//
// Outputs:
//   sum[WIDTH-1:0]: result
//   cout: carry-out (overflow for unsigned addition)
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// 1-bit Full Adder (structural component)
// ---------------------------------------------------------------------------
module full_adder (
    input  a,
    input  b,
    input  cin,
    output sum,
    output cout
);
    // XOR for sum: sum = a XOR b XOR cin
    // Majority function for carry: cout = (a&b) | (b&cin) | (a&cin)
    assign sum  = a ^ b ^ cin;
    assign cout = (a & b) | (b & cin) | (a & cin);
endmodule

// ---------------------------------------------------------------------------
// N-bit Ripple Carry Adder (structural, using generate)
// ---------------------------------------------------------------------------
module ripple_carry_adder #(
    parameter WIDTH = 8
) (
    input  [WIDTH-1:0] a,
    input  [WIDTH-1:0] b,
    input              cin,
    output [WIDTH-1:0] sum,
    output             cout
);
    // Internal carry chain: carry[0] = cin, carry[WIDTH] = cout
    wire [WIDTH:0] carry;
    assign carry[0] = cin;
    assign cout     = carry[WIDTH];

    // Instantiate WIDTH full adders using a generate loop
    genvar i;
    generate
        for (i = 0; i < WIDTH; i = i + 1) begin : gen_fa
            // Hierarchical path: ripple_carry_adder.gen_fa[i].u_fa
            full_adder u_fa (
                .a   (a[i]),
                .b   (b[i]),
                .cin (carry[i]),
                .sum (sum[i]),
                .cout(carry[i+1])
            );
        end
    endgenerate

    // Alternative single-line behavioral implementation (equally synthesisable):
    // assign {cout, sum} = a + b + cin;
    // This is equivalent but uses the operator, not structural gates.
    // For an interview: know both styles.
endmodule

// ---------------------------------------------------------------------------
// 32-bit adder built from two cascaded 16-bit adders
// (demonstrates cin/cout chaining)
// ---------------------------------------------------------------------------
module cascaded_adder_32bit (
    input  [31:0] a, b,
    input         cin,
    output [31:0] sum,
    output        cout
);
    wire mid_carry;

    ripple_carry_adder #(.WIDTH(16)) u_low (
        .a   (a[15:0]),
        .b   (b[15:0]),
        .cin (cin),
        .sum (sum[15:0]),
        .cout(mid_carry)
    );

    ripple_carry_adder #(.WIDTH(16)) u_high (
        .a   (a[31:16]),
        .b   (b[31:16]),
        .cin (mid_carry),
        .sum (sum[31:16]),
        .cout(cout)
    );
endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_ripple_carry_adder;
    // Test parameters
    parameter W = 8;

    // 8-bit DUT
    reg  [W-1:0] a, b;
    reg          cin;
    wire [W-1:0] sum;
    wire         cout;

    ripple_carry_adder #(.WIDTH(W)) dut (
        .a(a), .b(b), .cin(cin), .sum(sum), .cout(cout)
    );

    // 32-bit cascaded DUT
    reg  [31:0] a32, b32;
    wire [31:0] sum32;
    wire        cout32;

    cascaded_adder_32bit u_add32 (
        .a(a32), .b(b32), .cin(1'b0), .sum(sum32), .cout(cout32)
    );

    integer fail_count;

    // Self-checking task
    task check8;
        input [W-1:0]  x, y;
        input          c;
        input [W:0]    expected_full; // W+1 bits: {cout, sum}
        begin
            a = x; b = y; cin = c;
            #10; // combinational settle time
            if ({cout, sum} !== expected_full) begin
                $display("FAIL: %0d + %0d + %0d = %0d (got %0d, cout=%b exp_cout=%b)",
                         x, y, c, expected_full[W-1:0], sum, cout, expected_full[W]);
                fail_count = fail_count + 1;
            end else begin
                $display("PASS: %0d + %0d + %0d = %0d (cout=%b)",
                         x, y, c, sum, cout);
            end
        end
    endtask

    task check32;
        input [31:0] x, y;
        input [32:0] expected; // 33 bits: {cout, sum}
        begin
            a32 = x; b32 = y;
            #10;
            if ({cout32, sum32} !== expected) begin
                $display("FAIL 32b: 0x%08h + 0x%08h = 0x%09h (got 0x%09h)",
                         x, y, expected, {cout32, sum32});
                fail_count = fail_count + 1;
            end else begin
                $display("PASS 32b: 0x%08h + 0x%08h = 0x%09h", x, y, {cout32, sum32});
            end
        end
    endtask

    integer i;

    initial begin
        $dumpfile("tb_rca.vcd");
        $dumpvars(0, tb_ripple_carry_adder);
        fail_count = 0;

        // -------------------------------------------------------------------
        // Directed tests — 8-bit
        // -------------------------------------------------------------------
        $display("--- 8-bit directed tests ---");
        // Zero + zero + no carry
        check8(8'd0,   8'd0,   1'b0, 9'd0);

        // Max + zero + no carry
        check8(8'hFF,  8'h00,  1'b0, 9'h0FF);

        // Max + 1 = overflow
        check8(8'hFF,  8'd1,   1'b0, 9'h100);  // cout=1, sum=0

        // Carry-in contribution
        check8(8'hFF,  8'h00,  1'b1, 9'h100);  // carry-in causes overflow

        // Max + max + carry = 0x1FE + 1 = 0x1FF
        check8(8'hFF,  8'hFF,  1'b1, 9'h1FF);  // cout=1, sum=0xFF

        // Typical values
        check8(8'd100, 8'd55,  1'b0, 9'd155);
        check8(8'd200, 8'd200, 1'b0, 9'd400);   // 400 = 0x190, cout=1, sum=0x90

        // Alternating bits
        check8(8'hAA,  8'h55,  1'b0, 9'hFF);
        check8(8'hAA,  8'h55,  1'b1, 9'h100);

        // -------------------------------------------------------------------
        // Exhaustive test — all 8-bit combinations with cin=0
        // (256*256 = 65536 tests — validates every case)
        // -------------------------------------------------------------------
        $display("--- 8-bit exhaustive test (cin=0) ---");
        begin
            reg [8:0] expected_result;
            integer test_pass, test_fail;
            test_pass = 0; test_fail = 0;
            for (i = 0; i < 256; i = i + 1) begin
                for (a = 0; a < 256; a = a + 1) begin
                    b   = i[7:0];
                    cin = 1'b0;
                    expected_result = {1'b0, a[7:0]} + {1'b0, b};
                    #1;
                    if ({cout, sum} !== expected_result) begin
                        test_fail = test_fail + 1;
                        fail_count = fail_count + 1;
                    end else test_pass = test_pass + 1;
                end
            end
            $display("Exhaustive (cin=0): %0d pass, %0d fail", test_pass, test_fail);
        end

        // -------------------------------------------------------------------
        // Random test — 32-bit
        // -------------------------------------------------------------------
        $display("--- 32-bit random tests ---");
        begin
            reg [31:0] x, y;
            reg [32:0] expected;
            integer j;
            for (j = 0; j < 1000; j = j + 1) begin
                x = {$urandom, $urandom};  // 32-bit random
                y = {$urandom, $urandom};
                expected = {1'b0, x} + {1'b0, y};
                a32 = x; b32 = y;
                #10;
                if ({cout32, sum32} !== expected) begin
                    $display("FAIL 32b random: 0x%08h + 0x%08h = 0x%09h (got 0x%09h)",
                             x, y, expected, {cout32, sum32});
                    fail_count = fail_count + 1;
                end
            end
            $display("32-bit random: 1000 tests complete");
        end

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        if (fail_count == 0) $display("\nALL TESTS PASSED");
        else                 $display("\n%0d FAILURES", fail_count);

        $finish;
    end
endmodule
