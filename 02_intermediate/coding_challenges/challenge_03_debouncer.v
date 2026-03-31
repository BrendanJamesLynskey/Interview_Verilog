// =============================================================================
// Challenge 03: Button Debouncer with Edge Detection
//
// Problem:
//   Mechanical buttons bounce: when pressed or released, the electrical
//   signal transitions rapidly between 0 and 1 for several milliseconds
//   before settling. This debouncer filters out those spurious transitions.
//
// Design:
//   1. Two-stage synchronizer: synchronise the asynchronous button input
//      to the system clock domain.
//   2. Debounce counter: count DEBOUNCE_CYCLES consecutive stable samples
//      before updating the debounced output.
//   3. Edge detection: generate single-cycle pulses for rising (press)
//      and falling (release) edges of the debounced output.
//
// Parameters:
//   DEBOUNCE_CYCLES: number of consecutive identical samples required.
//                   At 50 MHz with DEBOUNCE_CYCLES=2_500_000, debounce time = 50ms.
//                   For simulation, use a small value (e.g., 8).
//
// Outputs:
//   button_state    : current debounced button state (1=pressed)
//   button_press    : single-cycle pulse on button press (rising edge)
//   button_release  : single-cycle pulse on button release (falling edge)
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// Debouncer
// ---------------------------------------------------------------------------
module debouncer #(
    parameter DEBOUNCE_CYCLES = 100   // number of stable cycles required
) (
    input  clk,
    input  rst_n,
    input  button,          // asynchronous, potentially noisy input
    output button_state,    // debounced state
    output button_press,    // single-cycle pulse: button newly pressed
    output button_release   // single-cycle pulse: button newly released
);
    localparam CNT_W = $clog2(DEBOUNCE_CYCLES + 1);

    // -----------------------------------------------------------------------
    // Stage 1: Two-stage synchronizer
    // Prevents metastability from the asynchronous button input.
    // -----------------------------------------------------------------------
    reg sync_1, sync_2;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync_1 <= 1'b0;
            sync_2 <= 1'b0;
        end else begin
            sync_1 <= button;
            sync_2 <= sync_1;
        end
    end

    // -----------------------------------------------------------------------
    // Stage 2: Debounce counter
    // Count consecutive samples that match the candidate new state.
    // When the count reaches DEBOUNCE_CYCLES, update the output.
    // -----------------------------------------------------------------------
    reg [CNT_W-1:0] count;
    reg             debounced;  // current stable output
    reg             candidate;  // pending new state (what sync_2 is showing)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count     <= '0;
            debounced <= 1'b0;
            candidate <= 1'b0;
        end else begin
            if (sync_2 != candidate) begin
                // Input changed: restart counter tracking new candidate
                candidate <= sync_2;
                count     <= '0;
            end else if (count < DEBOUNCE_CYCLES) begin
                // Input stable: increment counter
                count <= count + 1'b1;
            end else begin
                // Stable long enough: update debounced output
                debounced <= candidate;
            end
        end
    end

    // -----------------------------------------------------------------------
    // Stage 3: Edge detection
    // Register the debounced state one cycle behind to detect transitions.
    // -----------------------------------------------------------------------
    reg debounced_prev;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) debounced_prev <= 1'b0;
        else        debounced_prev <= debounced;
    end

    // Rising edge: debounced went 0->1 (button pressed)
    // Falling edge: debounced went 1->0 (button released)
    assign button_state   = debounced;
    assign button_press   = debounced & ~debounced_prev;
    assign button_release = ~debounced & debounced_prev;

endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_debouncer;
    // Use a small debounce count for fast simulation
    parameter DEBOUNCE_CYCLES = 8;

    reg  clk, rst_n, button;
    wire button_state, button_press, button_release;

    debouncer #(
        .DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)
    ) dut (
        .clk           (clk),
        .rst_n         (rst_n),
        .button        (button),
        .button_state  (button_state),
        .button_press  (button_press),
        .button_release(button_release)
    );

    // 50 MHz clock (20 ns period)
    initial clk = 0;
    always #10 clk = ~clk;

    // -----------------------------------------------------------------------
    // Task: generate realistic bounce pattern
    // -----------------------------------------------------------------------
    // Simulates N bounces over a period of BOUNCE_DURATION_NS nanoseconds,
    // then settles to final_state.
    task bounce_button;
        input         final_state;   // 0=release, 1=press
        input integer num_bounces;   // number of spurious transitions
        input integer bounce_ns;     // duration of each bounce
        integer k;
        begin
            // Start from opposite state
            button = ~final_state;
            for (k = 0; k < num_bounces; k = k + 1) begin
                button = ~button;      // toggle
                #(bounce_ns);
            end
            button = final_state;    // settle
        end
    endtask

    // -----------------------------------------------------------------------
    // Checker: verify that a press/release event is detected exactly once
    // -----------------------------------------------------------------------
    integer press_count, release_count;

    always @(posedge clk) begin
        if (button_press)   press_count   = press_count   + 1;
        if (button_release) release_count = release_count + 1;
    end

    // -----------------------------------------------------------------------
    // Stimulus
    // -----------------------------------------------------------------------
    integer i, fail_count;

    initial begin
        $dumpfile("tb_debouncer.vcd");
        $dumpvars(0, tb_debouncer);

        press_count   = 0;
        release_count = 0;
        fail_count    = 0;

        button = 1'b0;
        rst_n  = 1'b0;
        repeat(4) @(posedge clk);
        @(negedge clk); rst_n = 1'b1;
        repeat(4) @(posedge clk);

        // -------------------------------------------------------------------
        // Test 1: Clean press (no bounce) — button held stable for >DEBOUNCE_CYCLES
        // -------------------------------------------------------------------
        $display("--- Test 1: Clean press ---");
        press_count = 0;
        button = 1'b1;
        // Wait for debounce to complete
        repeat(DEBOUNCE_CYCLES + 5) @(posedge clk);
        if (button_state !== 1'b1) begin
            $display("FAIL: button_state should be 1 after clean press");
            fail_count = fail_count + 1;
        end else $display("PASS: button_state=1 after clean press");
        if (press_count !== 1) begin
            $display("FAIL: expected 1 press event, got %0d", press_count);
            fail_count = fail_count + 1;
        end else $display("PASS: exactly 1 press_event detected");

        // -------------------------------------------------------------------
        // Test 2: Clean release
        // -------------------------------------------------------------------
        $display("--- Test 2: Clean release ---");
        release_count = 0;
        button = 1'b0;
        repeat(DEBOUNCE_CYCLES + 5) @(posedge clk);
        if (button_state !== 1'b0) begin
            $display("FAIL: button_state should be 0 after clean release");
            fail_count = fail_count + 1;
        end else $display("PASS: button_state=0 after clean release");
        if (release_count !== 1) begin
            $display("FAIL: expected 1 release event, got %0d", release_count);
            fail_count = fail_count + 1;
        end else $display("PASS: exactly 1 release event detected");

        // -------------------------------------------------------------------
        // Test 3: Press with bouncing — output should only pulse once
        // -------------------------------------------------------------------
        $display("--- Test 3: Press with 5 bounces ---");
        press_count = 0;
        // Simulate 5 bounces of 2 ns each, then settle high
        bounce_button(1'b1, 5, 2);
        // Wait for debounce to complete
        repeat(DEBOUNCE_CYCLES + 10) @(posedge clk);
        if (button_state !== 1'b1) begin
            $display("FAIL: button_state should be 1 after bouncy press");
            fail_count = fail_count + 1;
        end else $display("PASS: button_state=1 after bouncy press");
        if (press_count !== 1) begin
            $display("FAIL: bounced press produced %0d events (expected 1)", press_count);
            fail_count = fail_count + 1;
        end else $display("PASS: bounces suppressed — exactly 1 press event");

        // -------------------------------------------------------------------
        // Test 4: Release with bouncing
        // -------------------------------------------------------------------
        $display("--- Test 4: Release with 4 bounces ---");
        release_count = 0;
        bounce_button(1'b0, 4, 3);
        repeat(DEBOUNCE_CYCLES + 10) @(posedge clk);
        if (button_state !== 1'b0) begin
            $display("FAIL: button_state should be 0 after bouncy release");
            fail_count = fail_count + 1;
        end else $display("PASS: button_state=0 after bouncy release");
        if (release_count !== 1) begin
            $display("FAIL: bounced release produced %0d events (expected 1)", release_count);
            fail_count = fail_count + 1;
        end else $display("PASS: exactly 1 release event");

        // -------------------------------------------------------------------
        // Test 5: Short glitch (shorter than DEBOUNCE_CYCLES) — should be rejected
        // -------------------------------------------------------------------
        $display("--- Test 5: Short glitch rejection ---");
        press_count = 0;
        // Button idles low. Apply a glitch of only (DEBOUNCE_CYCLES-2) cycles.
        button = 1'b1;
        repeat(DEBOUNCE_CYCLES - 2) @(posedge clk);
        button = 1'b0;  // glitch over before debounce completes
        repeat(DEBOUNCE_CYCLES + 5) @(posedge clk);
        if (button_state !== 1'b0) begin
            $display("FAIL: glitch should have been rejected, state=%b", button_state);
            fail_count = fail_count + 1;
        end else $display("PASS: short glitch correctly rejected");
        if (press_count !== 0) begin
            $display("FAIL: glitch generated %0d press events (expected 0)", press_count);
            fail_count = fail_count + 1;
        end else $display("PASS: no press event generated for short glitch");

        // -------------------------------------------------------------------
        // Test 6: Multiple rapid press/release (each exceeds DEBOUNCE_CYCLES)
        // -------------------------------------------------------------------
        $display("--- Test 6: Multiple valid presses ---");
        press_count = 0; release_count = 0;
        for (i = 0; i < 3; i = i + 1) begin
            button = 1'b1;
            repeat(DEBOUNCE_CYCLES + 4) @(posedge clk);
            button = 1'b0;
            repeat(DEBOUNCE_CYCLES + 4) @(posedge clk);
        end
        if (press_count !== 3) begin
            $display("FAIL: expected 3 presses, got %0d", press_count);
            fail_count = fail_count + 1;
        end else $display("PASS: 3 presses correctly detected");
        if (release_count !== 3) begin
            $display("FAIL: expected 3 releases, got %0d", release_count);
            fail_count = fail_count + 1;
        end else $display("PASS: 3 releases correctly detected");

        // -------------------------------------------------------------------
        // Summary
        // -------------------------------------------------------------------
        if (fail_count == 0) $display("\nALL TESTS PASSED");
        else                 $display("\n%0d TESTS FAILED", fail_count);

        $finish;
    end

    // Watchdog
    initial begin
        #5_000_000;
        $display("ERROR: simulation timeout");
        $finish;
    end
endmodule
