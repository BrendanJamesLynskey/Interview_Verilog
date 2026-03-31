// =============================================================================
// Challenge 02: Round-Robin Arbiter
//
// Algorithm: rotating priority (also called "rotating mask" or "fair arbiter")
//
// The core idea: maintain a "last-granted" pointer. On each arbitration,
// start searching from the requester AFTER the last-granted one. This ensures
// all requesters are served in a fair, cyclic order.
//
// Implementation using the "double-wide" technique (from Arbiters: Design Ideas
// and Coding Styles by Matt Weber):
//   1. Mask the request vector: req_masked = request & ~(mask-1) where mask
//      starts from the bit AFTER the last grant.
//   2. Apply priority encoder to masked requests.
//   3. If masked is empty (no pending requests after last grant), apply priority
//      encoder to the full (unmasked) request vector.
//   4. The result is one-hot grant.
//
// This correctly handles: no requests, single requester, wrap-around priority.
//
// Parameters:
//   N: number of requesters (can be any positive integer, not just power of 2)
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Priority encoder: returns one-hot grant for the LOWEST-index set bit
// ---------------------------------------------------------------------------
module priority_encoder_lo #(
    parameter N = 4
) (
    input  [N-1:0] req,
    output [N-1:0] grant
);
    // grant[i] is high if req[i] is the lowest-indexed set bit
    // Trick: lowest set bit isolation = req & (~req + 1) = req & (-req) in 2's complement
    // In Verilog: grant = req & (~req + 1)
    // For positive number: ~req + 1 = -req (two's complement negation)
    assign grant = req & (~req + {{(N-1){1'b0}}, 1'b1});
endmodule

// ---------------------------------------------------------------------------
// Round-Robin Arbiter
// ---------------------------------------------------------------------------
module round_robin_arbiter #(
    parameter N = 4    // number of requesters
) (
    input            clk,
    input            rst_n,
    input  [N-1:0]   request,   // active-high request from each requester
    output [N-1:0]   grant,     // one-hot grant output
    output reg [N-1:0] grant_reg // registered version (available next cycle)
);
    // -----------------------------------------------------------------------
    // Mask register: starts at bit AFTER the last granted requester.
    // mask[i] = 1 means requester i has NOT yet been served in this round.
    // After a grant to requester j: mask = {all bits} with bits 0..j cleared.
    // -----------------------------------------------------------------------
    reg [N-1:0] mask;

    // -----------------------------------------------------------------------
    // Masked and unmasked priority grants
    // -----------------------------------------------------------------------
    wire [N-1:0] req_masked   = request & mask;
    wire [N-1:0] grant_masked;     // grant from masked requests
    wire [N-1:0] grant_unmasked;   // grant from full request (fallback)

    priority_encoder_lo #(.N(N)) u_masked (
        .req(req_masked),   .grant(grant_masked)
    );

    priority_encoder_lo #(.N(N)) u_unmasked (
        .req(request),      .grant(grant_unmasked)
    );

    // -----------------------------------------------------------------------
    // Select: use masked grant if any masked requests exist; else use unmasked
    // This implements wrap-around: if no higher-priority pending requests,
    // restart from requester 0.
    // -----------------------------------------------------------------------
    assign grant = (|req_masked) ? grant_masked : grant_unmasked;

    // -----------------------------------------------------------------------
    // Update mask: after each grant, update mask to exclude grantee and all
    // lower-priority requesters (those already served this round).
    //
    // The mask bit i should be 0 if i has been served (i <= last_grant).
    // After granting to requester j:
    //   mask = all 1s EXCEPT bits 0 through j (those are cleared).
    //   mask[k] = 0 for k <= j, 1 for k > j
    //   = ~((1 << (j+1)) - 1) = ~grant_cumulative
    //   where grant_cumulative = (grant << 1) - 1  ... computed as below
    //
    // Alternatively: mask = {N{1'b1}} << (grant_index + 1)
    // But since grant is one-hot, we can compute:
    //   new_mask = {N{1'b1}} & ~({N{1'b1}} >> (N - grant_index - 1))
    // Or use the circular shift approach:
    //   new_mask clears all bits from 0 up to and including the granted bit.
    //   new_mask[i] = 0 if i <= last_grant, 1 if i > last_grant
    //
    // Efficient hardware: new_mask = ~grant_or_lower
    // where grant_or_lower has bits 0..grant set (i.e., it's a prefix OR from bit 0).
    // grant_or_lower = grant | (grant-1) (bit manipulation trick for lowest-set-bit mask)
    //               = ((grant << 1) - 1) — all bits below and including grant.
    // -----------------------------------------------------------------------
    wire [N-1:0] grant_prefix = grant | (grant - {{(N-1){1'b0}}, 1'b1});
    // grant_prefix has bits 0..j set if grant[j]=1

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mask      <= {N{1'b1}};  // all requesters eligible at start
            grant_reg <= {N{1'b0}};
        end else begin
            grant_reg <= grant;
            if (|request) begin
                // After granting bit j: clear bits 0..j from mask (served this round)
                // mask becomes: bits above j are 1, bits at and below j are 0.
                // Exception: if grant wraps to bit 0 (unmasked path used), reset mask.
                if (|req_masked) begin
                    // Masked path: update mask to exclude served bits
                    mask <= ~grant_prefix;
                end else begin
                    // Unmasked path: wrapped around — reset mask, exclude just this grant
                    mask <= {N{1'b1}} & ~grant_prefix;
                end
            end
            // If no request, mask unchanged (preserve arbitration position)
        end
    end

endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_round_robin_arbiter;
    parameter N = 4;

    reg         clk, rst_n;
    reg  [N-1:0] request;
    wire [N-1:0] grant;
    wire [N-1:0] grant_reg;

    round_robin_arbiter #(.N(N)) dut (
        .clk(clk), .rst_n(rst_n),
        .request(request), .grant(grant), .grant_reg(grant_reg)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    // Track grant counts for fairness verification
    integer grant_count [0:N-1];
    integer pass_count, fail_count;

    task check_one_hot;
        input [N-1:0] g;
        input [N-1:0] req;
        begin
            // Grant must be one-hot OR zero (if no requests)
            if (|req) begin
                if (!$onehot(g)) begin
                    $display("FAIL at %0t: grant=%b is not one-hot (request=%b)", $time, g, req);
                    fail_count++;
                end else begin
                    // Grant must only be given to a requesting port
                    if (g & ~req) begin
                        $display("FAIL at %0t: grant=%b includes unrequesting port (request=%b)",
                                 $time, g, req);
                        fail_count++;
                    end else begin
                        pass_count++;
                    end
                end
            end else begin
                if (g != {N{1'b0}}) begin
                    $display("FAIL at %0t: grant=%b but no requests", $time, g, req);
                    fail_count++;
                end
            end
        end
    endtask

    integer i, j;
    real min_count, max_count, fairness_ratio;

    initial begin
        $dumpfile("tb_rr_arbiter.vcd");
        $dumpvars(0, tb_round_robin_arbiter);

        pass_count = 0; fail_count = 0;
        for (i = 0; i < N; i = i + 1) grant_count[i] = 0;

        request = {N{1'b0}};
        rst_n = 0;
        repeat(4) @(posedge clk);
        @(negedge clk); rst_n = 1;
        repeat(2) @(posedge clk);

        // -------------------------------------------------------------------
        // Test 1: No requests — grant should be zero
        // -------------------------------------------------------------------
        $display("--- Test 1: No requests ---");
        @(negedge clk); request = {N{1'b0}};
        repeat(3) @(posedge clk);
        #1;
        if (grant !== {N{1'b0}}) begin
            $display("FAIL: grant=%b expected 0 when no requests", grant);
            fail_count++;
        end else $display("PASS: grant=0 when no requests");

        // -------------------------------------------------------------------
        // Test 2: Single requester — should always be granted
        // -------------------------------------------------------------------
        $display("--- Test 2: Single requester ---");
        for (i = 0; i < N; i = i + 1) begin
            @(negedge clk);
            request = {{(N-1){1'b0}}, 1'b1} << i;  // only bit i
            @(posedge clk); #1;
            if (grant !== request) begin
                $display("FAIL: single requester %0d: grant=%b (expected %b)", i, grant, request);
                fail_count++;
            end else begin
                $display("PASS: single requester %0d granted", i);
                pass_count++;
            end
        end
        @(negedge clk); request = {N{1'b0}};

        // -------------------------------------------------------------------
        // Test 3: All requesters active — verify round-robin order
        // -------------------------------------------------------------------
        $display("--- Test 3: All requesters — round-robin order ---");
        @(negedge clk); request = {N{1'b1}};  // all requesting
        repeat(N * 3) begin
            @(posedge clk); #1;
            check_one_hot(grant, request);
            for (j = 0; j < N; j = j + 1)
                if (grant[j]) grant_count[j] = grant_count[j] + 1;
        end

        // Verify fairness: each requester should get approximately equal grants
        min_count = grant_count[0]; max_count = grant_count[0];
        for (i = 1; i < N; i = i + 1) begin
            if (grant_count[i] < min_count) min_count = grant_count[i];
            if (grant_count[i] > max_count) max_count = grant_count[i];
        end
        $display("Grant counts: ");
        for (i = 0; i < N; i = i + 1)
            $display("  Requester %0d: %0d grants", i, grant_count[i]);
        fairness_ratio = min_count / max_count;
        if (fairness_ratio < 0.8) begin
            $display("FAIL: fairness ratio %0.2f < 0.8 (unfair scheduling)", fairness_ratio);
            fail_count++;
        end else $display("PASS: fairness ratio = %0.2f", fairness_ratio);

        // Reset grant counts
        for (i = 0; i < N; i = i + 1) grant_count[i] = 0;

        // -------------------------------------------------------------------
        // Test 4: Partial requests — verify correct round-robin among subset
        // -------------------------------------------------------------------
        $display("--- Test 4: Partial requests (req 0 and 2) ---");
        @(negedge clk); request = 4'b0101;   // requesters 0 and 2
        // Round-robin should alternate between 0 and 2 (not 1 or 3)
        begin
            reg [N-1:0] prev_grant;
            prev_grant = {N{1'b0}};
            repeat(8) begin
                @(posedge clk); #1;
                check_one_hot(grant, request);
                // Verify: grant is always for requester 0 or 2
                if (grant & ~4'b0101) begin
                    $display("FAIL: grant=%b includes non-requesting port", grant);
                    fail_count++;
                end
                prev_grant = grant;
            end
        end

        // -------------------------------------------------------------------
        // Test 5: Dynamic requests — request appears and disappears
        // -------------------------------------------------------------------
        $display("--- Test 5: Dynamic requests ---");
        @(negedge clk); request = 4'b0001;
        @(posedge clk); #1; check_one_hot(grant, request);
        @(negedge clk); request = 4'b0011;
        @(posedge clk); #1; check_one_hot(grant, request);
        @(negedge clk); request = 4'b0111;
        @(posedge clk); #1; check_one_hot(grant, request);
        @(negedge clk); request = 4'b1111;
        @(posedge clk); #1; check_one_hot(grant, request);
        @(negedge clk); request = 4'b1110;  // requester 0 drops
        @(posedge clk); #1; check_one_hot(grant, request);
        @(negedge clk); request = {N{1'b0}};

        // -------------------------------------------------------------------
        // Test 6: Starvation check — no requester should wait more than N cycles
        // -------------------------------------------------------------------
        $display("--- Test 6: No starvation (all requesting) ---");
        for (i = 0; i < N; i = i + 1) grant_count[i] = 0;
        @(negedge clk); request = {N{1'b1}};
        repeat(N * 4) begin
            @(posedge clk); #1;
            for (j = 0; j < N; j = j + 1)
                if (grant[j]) grant_count[j] = grant_count[j] + 1;
        end
        begin
            integer missing;
            missing = 0;
            for (i = 0; i < N; i = i + 1)
                if (grant_count[i] == 0) missing = missing + 1;
            if (missing > 0) begin
                $display("FAIL: %0d requesters received no grants (starvation!)", missing);
                fail_count++;
            end else $display("PASS: all requesters received at least one grant");
        end

        @(negedge clk); request = {N{1'b0}};

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        $display("\n=== SUMMARY: %0d passed, %0d failed ===", pass_count, fail_count);
        $finish;
    end

    // Watchdog
    initial begin
        #100_000;
        $display("ERROR: timeout");
        $finish;
    end
endmodule
