# Verilog Testbench Basics — Interview Preparation

## Topics Covered
Testbench structure, clock/reset generation, `$display`/`$monitor`/`$strobe`, VCD dumps, `$random`/`$urandom`, file I/O (`$fopen`/`$fwrite`), tasks and functions, system tasks (`$time`/`$realtime`/`$finish`/`$stop`), self-checking testbenches.

---

## Fundamentals

### Q1. What is the standard structure of a Verilog testbench?

**Answer:**

A testbench is a Verilog module with no ports that instantiates the design under test (DUT) and drives stimulus.

```verilog
`timescale 1ns/1ps  // time unit / time precision

module tb_counter;  // No ports — testbench is the top-level

    // ==========================================================
    // 1. Signal declarations (mirror the DUT interface)
    // ==========================================================
    reg         clk;
    reg         rst_n;
    reg         en;
    wire [7:0]  count;

    // ==========================================================
    // 2. DUT instantiation
    // ==========================================================
    counter #(
        .WIDTH(8)
    ) dut (
        .clk   (clk),
        .rst_n (rst_n),
        .en    (en),
        .count (count)
    );

    // ==========================================================
    // 3. Clock generation
    // ==========================================================
    initial clk = 1'b0;
    always #5 clk = ~clk;  // 100 MHz: period=10ns, half-period=5ns

    // ==========================================================
    // 4. Stimulus: reset + test sequences
    // ==========================================================
    initial begin
        // Initialise inputs
        rst_n = 1'b0;
        en    = 1'b0;

        // Apply reset for two clock cycles
        repeat(2) @(posedge clk);
        @(negedge clk);  // drive inputs after falling edge to avoid setup issues
        rst_n = 1'b1;

        // Test sequence
        en = 1'b1;
        repeat(10) @(posedge clk);

        en = 1'b0;
        repeat(3) @(posedge clk);

        // Verify final count
        if (count !== 8'd10)
            $display("FAIL: count=%0d expected 10", count);
        else
            $display("PASS: count=%0d", count);

        $finish;  // end simulation
    end

    // ==========================================================
    // 5. Waveform dump
    // ==========================================================
    initial begin
        $dumpfile("tb_counter.vcd");
        $dumpvars(0, tb_counter);  // dump all variables in this scope and below
    end

    // ==========================================================
    // 6. Timeout watchdog
    // ==========================================================
    initial begin
        #100000;  // 100 us — abort if simulation runs too long
        $display("ERROR: simulation timeout at %0t ns", $time);
        $finish;
    end

endmodule
```

---

### Q2. How do you generate a clock with a specific frequency and duty cycle?

**Answer:**

```verilog
module tb_clocks;

    // --- Method 1: simple 50% duty cycle ---
    // Period = 2 * half_period. For 100 MHz: period=10ns, half_period=5ns.
    reg clk_100mhz;
    initial clk_100mhz = 0;
    always #5 clk_100mhz = ~clk_100mhz;

    // --- Method 2: parameterised period ---
    parameter CLK_PERIOD = 10;  // ns
    reg clk_param;
    initial clk_param = 0;
    always #(CLK_PERIOD/2) clk_param = ~clk_param;

    // --- Method 3: asymmetric duty cycle (e.g., 30% high, 70% low) ---
    // Period=10ns, high=3ns, low=7ns
    reg clk_asym;
    initial clk_asym = 0;
    always begin
        #3 clk_asym = 1;
        #7 clk_asym = 0;
    end

    // --- Method 4: phase-offset clock (for CDC testing) ---
    // Generate a second clock with a fractional period offset
    reg clk_a, clk_b;
    initial clk_a = 0;
    always #5 clk_a = ~clk_a;

    initial begin
        #3;             // phase offset
        clk_b = 0;
    end
    always #7 clk_b = ~clk_b;  // different frequency

    // --- Method 5: clock enable (gated clock model) ---
    reg base_clk, clk_en;
    wire gated_clk = base_clk && clk_en;

    initial begin
        $display("CLK_PERIOD = %0d ns, frequency = %0.0f MHz",
                 CLK_PERIOD, 1000.0/CLK_PERIOD);
    end
endmodule
```

**Best practice:** Always drive inputs on the negedge of the clock (setup margin before next posedge) and sample outputs slightly after the posedge (#1 delay). This avoids race conditions between testbench and DUT at the exact clock edge.

---

### Q3. What is the difference between `$display`, `$monitor`, `$strobe`, and `$write`?

**Answer:**

```verilog
module tb_display_demo;
    reg [7:0] a, b, sum;

    initial begin
        a = 8'd10; b = 8'd20;
        sum = a + b;

        // $display: prints immediately when called, appends newline.
        // Executes in the ACTIVE region — may see mid-delta values.
        $display("$display: a=%0d b=%0d sum=%0d", a, b, sum);
        // Output: $display: a=10 b=20 sum=30

        // $write: like $display but NO automatic newline.
        $write("$write: a=%0d ", a);
        $write("b=%0d\n", b);  // manual newline

        // $strobe: prints at the END of the current time step (after all
        // active/NBA events settle). Always sees final values.
        $strobe("$strobe: sum=%0d at time %0t", sum, $time);

        // $monitor: activated once; prints whenever any listed signal changes.
        // Only ONE $monitor can be active at a time (later calls override earlier).
        $monitor("$monitor: a=%0d b=%0d sum=%0d at %0t", a, b, sum, $time);

        #10 a = 8'd5;   // $monitor fires here
        #10 b = 8'd15;  // $monitor fires here
        #10 sum = a + b; // $monitor fires here (sum=20)
        $monitoroff;
        #10 a = 8'd100; // $monitor suppressed
        $monitoron;
        $finish;
    end
endmodule

// Timing of each system task:
// $display  — Active region (immediately when executed)
// $write    — Active region (immediately when executed)
// $strobe   — Postponed region (after all active/NBA events in time step)
// $monitor  — Postponed region (once per time step if any watched signal changed)
//
// Use $strobe when you want to see the FINAL value of signals after all
// non-blocking assignments have settled. Critical for debugging.
```

---

### Q4. How do you create a self-checking testbench?

**Answer:**

```verilog
module tb_alu;
    // DUT inputs/outputs
    reg  [7:0] a, b;
    reg  [2:0] op;
    wire [7:0] result;
    wire       overflow;

    alu dut (.a(a), .b(b), .op(op), .result(result), .overflow(overflow));

    // Counters for pass/fail summary
    integer pass_count, fail_count;
    initial begin
        pass_count = 0;
        fail_count = 0;
    end

    // Self-checking task
    task check;
        input [7:0]  exp_result;
        input        exp_overflow;
        input [63:0] test_id;
        begin
            #1;  // allow combinational logic to settle
            if (result === exp_result && overflow === exp_overflow) begin
                $display("PASS [%0d]: a=%0d op=%0d b=%0d -> result=%0d ovf=%b",
                         test_id, a, op, b, result, overflow);
                pass_count = pass_count + 1;
            end else begin
                $display("FAIL [%0d]: a=%0d op=%0d b=%0d -> got result=%0d ovf=%b | exp result=%0d ovf=%b",
                         test_id, a, op, b, result, overflow, exp_result, exp_overflow);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        // ADD tests
        op = 3'd0;
        a = 8'd10;   b = 8'd20;  check(8'd30,  1'b0, 1);  // normal add
        a = 8'd200;  b = 8'd100; check(8'd44,  1'b1, 2);  // overflow: 300-256=44
        a = 8'd0;    b = 8'd0;   check(8'd0,   1'b0, 3);  // zero

        // AND tests
        op = 3'd1;
        a = 8'hFF;   b = 8'hAA;  check(8'hAA, 1'b0, 4);
        a = 8'h00;   b = 8'hFF;  check(8'h00, 1'b0, 5);

        // Summary
        $display("\n=== TEST SUMMARY: %0d passed, %0d failed ===",
                 pass_count, fail_count);
        if (fail_count == 0) $display("ALL TESTS PASSED");
        else                 $display("FAILURES DETECTED");
        $finish;
    end
endmodule
```

---

### Q5. How do you use `$random` and `$urandom` for constrained random stimulus?

**Answer:**

```verilog
module tb_random;
    reg [31:0] rnd;
    reg [7:0]  bounded;
    reg        clk;
    integer    seed;

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        seed = 42;  // fixed seed for reproducibility

        // $random: returns a 32-bit signed random number
        // Seeded: same seed always produces same sequence
        rnd = $random(seed);
        $display("$random with seed: %0d", rnd);

        // Unseed: $random without seed uses internal state
        repeat(5) begin
            rnd = $random;
            $display("$random: %0d (unsigned: %0d)", rnd, $unsigned(rnd));
        end

        // $urandom: unsigned 32-bit random (Verilog-2001+)
        rnd = $urandom;
        $display("$urandom: %0d", rnd);

        // $urandom_range(max, min): uniform distribution in [min, max]
        repeat(5) begin
            bounded = $urandom_range(8'd200, 8'd100);  // 100..200
            $display("bounded random: %0d", bounded);
        end

        // Constrained generation without $urandom_range:
        // Get value in [0, 255] — modulo approach (slight bias at boundaries)
        bounded = $urandom % 256;  // unsigned modulo

        // COMMON TESTBENCH PATTERN: drive random data on each clock edge
        repeat(20) begin
            @(negedge clk);
            rnd = $urandom;
            // Apply rnd to DUT inputs
        end

        $finish;
    end
endmodule
```

---

### Q6. How do you use Verilog file I/O in a testbench?

**Answer:**

```verilog
module tb_file_io;
    integer log_file;    // file handle
    integer vec_file;
    reg [31:0] test_data;
    integer scan_result;

    initial begin
        // Open a log file for writing
        log_file = $fopen("sim_log.txt", "w");
        if (log_file == 0) begin
            $display("ERROR: cannot open log file");
            $finish;
        end

        // Write to file and to stdout simultaneously
        $fwrite(log_file, "Simulation started at %0t ns\n", $time);
        $display("Simulation started at %0t ns", $time);

        // $fdisplay: like $display but to a file (adds newline)
        $fdisplay(log_file, "Test vector 1: data=0x%0h", 32'hDEAD_BEEF);

        // $fstrobe: like $strobe but to a file
        // $fmonitor: like $monitor but to a file

        // Open a file for reading test vectors
        vec_file = $fopen("test_vectors.txt", "r");
        if (vec_file == 0) begin
            $fdisplay(log_file, "WARNING: no test vector file");
        end else begin
            // Read values with $fscanf
            // $fscanf returns the number of items successfully read
            scan_result = $fscanf(vec_file, "%h\n", test_data);
            while (scan_result == 1) begin
                $fdisplay(log_file, "Read vector: 0x%08h", test_data);
                scan_result = $fscanf(vec_file, "%h\n", test_data);
            end
            $fclose(vec_file);
        end

        $fdisplay(log_file, "Simulation ended at %0t ns", $time);
        $fclose(log_file);
        $finish;
    end
endmodule

// test_vectors.txt format (one hex value per line):
// DEADBEEF
// CAFEBABE
// 12345678
```

---

## Intermediate

### Q7. How do you write a reusable task for clock-synchronised driving?

**Answer:**

Tasks in Verilog can contain timing controls (`@`, `#`, `wait`) and are called procedurally. They cannot return values — use functions for that.

```verilog
module tb_with_tasks;
    reg        clk, rst_n, wr_en;
    reg  [7:0] addr, data;
    wire [7:0] rd_data;

    // DUT instantiation omitted for brevity

    initial clk = 0;
    always #5 clk = ~clk;

    // Task: write to DUT
    task write_byte;
        input [7:0] t_addr;
        input [7:0] t_data;
        begin
            @(negedge clk);
            addr  = t_addr;
            data  = t_data;
            wr_en = 1'b1;
            @(posedge clk);  // latch on rising edge
            #1;
            wr_en = 1'b0;
            $display("[%0t] WRITE addr=0x%02h data=0x%02h", $time, t_addr, t_data);
        end
    endtask

    // Task: read from DUT and verify
    task read_and_check;
        input [7:0] t_addr;
        input [7:0] t_expected;
        begin
            @(negedge clk);
            addr  = t_addr;
            wr_en = 1'b0;
            @(posedge clk);
            #1;
            if (rd_data !== t_expected)
                $display("[%0t] FAIL READ addr=0x%02h got=0x%02h exp=0x%02h",
                         $time, t_addr, rd_data, t_expected);
            else
                $display("[%0t] PASS READ addr=0x%02h data=0x%02h",
                         $time, t_addr, rd_data);
        end
    endtask

    // Task: apply reset
    task apply_reset;
        input integer cycles;
        begin
            rst_n = 1'b0;
            repeat(cycles) @(posedge clk);
            @(negedge clk);
            rst_n = 1'b1;
            $display("[%0t] Reset released", $time);
        end
    endtask

    initial begin
        wr_en = 0; addr = 0; data = 0;
        apply_reset(3);

        // Use tasks to sequence tests cleanly
        write_byte(8'h00, 8'hAA);
        write_byte(8'h01, 8'h55);
        write_byte(8'h02, 8'hF0);
        read_and_check(8'h00, 8'hAA);
        read_and_check(8'h01, 8'h55);

        $finish;
    end
endmodule
```

---

### Q8. What is the difference between a task and a function in Verilog?

**Answer:**

```verilog
module task_vs_function;

    // FUNCTION rules:
    // - Must return exactly one value
    // - Cannot contain timing controls (no @, #, wait)
    // - Cannot call tasks (but can call other functions)
    // - Executes in zero simulation time
    // - Can be used in continuous assignments and expressions

    function [7:0] reverse_bits;
        input [7:0] in;
        integer i;
        begin
            for (i = 0; i < 8; i = i + 1)
                reverse_bits[i] = in[7-i];
        end
    endfunction

    // Using function in a continuous assignment — valid
    wire [7:0] original = 8'b10110001;
    wire [7:0] reversed;
    assign reversed = reverse_bits(original);  // 10001101

    // TASK rules:
    // - Can have zero or more inputs, outputs, inouts
    // - Can contain timing controls
    // - Cannot be used in expressions — called as a statement
    // - Executes over simulated time

    reg done;
    task wait_for_event;
        input  [31:0] timeout_cycles;
        output        timed_out;
        begin
            timed_out = 1'b0;
            repeat(timeout_cycles) begin
                @(posedge clk);
                if (done) disable wait_for_event;
            end
            timed_out = 1'b1;  // only reached if done never went high
        end
    endtask

    reg clk;
    initial clk = 0;
    always #5 clk = ~clk;

    reg to;
    initial begin
        done = 0;
        #47 done = 1;

        // Call task — note different call syntax from function
        wait_for_event(20, to);
        if (to)    $display("Timed out waiting for done");
        else       $display("done received before timeout");

        $display("reversed = %b", reversed);  // use function result
        $finish;
    end
endmodule
```

---

### Q9. How do you implement a clock gating check in a testbench?

**Answer:**

```verilog
// A clock gating check verifies that the clock enable is stable
// when the clock edge arrives (no glitching)
module tb_clock_gate_check;
    reg base_clk, clk_en;
    wire gated_clk = base_clk & clk_en;

    reg prev_clk_en;
    real last_edge_time;

    initial begin
        base_clk = 0;
        clk_en   = 0;
    end
    always #5 base_clk = ~base_clk;

    // Monitor for clock enable changes while base clock is high
    // (this would cause a glitch on gated_clk)
    always @(clk_en) begin
        if (base_clk === 1'b1)
            $display("WARNING at %0t: clk_en changed to %b while base_clk is high! Glitch possible.",
                     $time, clk_en);
    end

    // Also monitor gated_clk for glitches (spurious edges)
    always @(posedge gated_clk) begin
        if (base_clk !== 1'b1)
            $display("ERROR at %0t: gated_clk rose but base_clk=%b (glitch!)",
                     $time, base_clk);
    end

    initial begin
        #12 clk_en = 1;  // change during low phase — safe
        #20 clk_en = 0;
        #3  clk_en = 1;  // BAD: change while clock might be high
        #50 $finish;
    end
endmodule
```

---

### Q10. How do you use `$dumpfile` and `$dumpvars` for waveform capture?

**Answer:**

```verilog
module tb_vcd_demo;
    reg clk, a, b;
    wire c;
    assign c = a & b;

    initial clk = 0;
    always #5 clk = ~clk;

    initial begin
        // Full VCD dump
        $dumpfile("waves.vcd");

        // $dumpvars(level, scope)
        // level=0: dump ALL variables in scope and all sub-scopes
        // level=1: dump only variables in the specified scope (no recursion)
        // level=N: dump N levels deep
        $dumpvars(0, tb_vcd_demo);        // all vars, full hierarchy

        // Selective dump — more efficient for large designs
        $dumpvars(1, tb_vcd_demo);                    // only tb_vcd_demo level
        $dumpvars(0, tb_vcd_demo.dut);                // full DUT hierarchy
        $dumpvars(1, tb_vcd_demo.dut.submodule.sig);  // single signal

        // VCD dump control during simulation
        $dumpon;    // enable dump (default)
        $dumpoff;   // pause dump (reduces file size during uninteresting periods)
        $dumpall;   // force-dump current values of all variables now

        a = 0; b = 0;
        @(posedge clk); a = 1;
        @(posedge clk); b = 1;
        $dumpoff;
        @(posedge clk); a = 0;  // this change NOT recorded (dumpoff)
        $dumpon;
        @(posedge clk); b = 0;  // this change recorded again
        $finish;
    end

    // VCD alternatives supported by tools:
    // $fsdbDumpfile / $fsdbDumpvars — Synopsys FSDB format (smaller, faster)
    // VPD — Cadence format
    // GTKWave reads VCD natively.
endmodule
```

---

## Advanced

### Q11. How do you build a self-checking testbench with a reference model?

**Answer:**

```verilog
// Reference model: pure behavioral (may use constructs not synthesizable)
// DUT: RTL implementation under test
// Compare outputs cycle by cycle
module tb_reference_model;
    parameter W = 8;

    reg         clk, rst_n, en;
    reg  [W-1:0] data_in;
    wire [W-1:0] dut_out;

    // DUT
    moving_average #(.WIDTH(W)) dut (
        .clk(clk), .rst_n(rst_n), .en(en),
        .data_in(data_in), .avg_out(dut_out)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    // Reference model: implemented in the testbench
    // 4-sample moving average
    reg [W-1:0] history [0:3];
    reg [W+1:0] ref_sum;
    reg [W-1:0] ref_out;
    integer     k;

    task ref_model_tick;
        input [W-1:0] new_sample;
        begin
            // Shift history
            for (k = 3; k > 0; k = k - 1)
                history[k] = history[k-1];
            history[0] = new_sample;
            // Compute average
            ref_sum = history[0] + history[1] + history[2] + history[3];
            ref_out = ref_sum[W+1:2];  // divide by 4 (right shift 2)
        end
    endtask

    integer pass_cnt, fail_cnt;
    initial begin
        pass_cnt = 0; fail_cnt = 0;
        for (k = 0; k < 4; k = k + 1) history[k] = 0;
        ref_out = 0;

        rst_n = 0; en = 0; data_in = 0;
        repeat(3) @(posedge clk);
        @(negedge clk); rst_n = 1;

        en = 1;
        repeat(100) begin
            @(negedge clk);
            data_in = $urandom % 256;
            ref_model_tick(data_in);
            @(posedge clk); #1;
            if (dut_out !== ref_out) begin
                $display("FAIL at %0t: dut=%0d ref=%0d", $time, dut_out, ref_out);
                fail_cnt = fail_cnt + 1;
            end else begin
                pass_cnt = pass_cnt + 1;
            end
        end

        $display("\nSUMMARY: %0d pass, %0d fail", pass_cnt, fail_cnt);
        $finish;
    end
endmodule
```

---

### Q12. What are `disable` and `fork`/`join` and how are they used in testbenches?

**Answer:**

```verilog
module tb_fork_join;
    reg clk;
    initial clk = 0;
    always #5 clk = ~clk;

    // fork-join: all statements in the fork block run in parallel.
    // Execution continues after join when ALL forked threads complete.
    initial begin
        // Sequential: takes 30 time units
        #10; #10; #10;

        // Parallel fork-join: all three run simultaneously, takes 15 time units
        fork
            #10 $display("Thread A done at %0t", $time);
            #15 $display("Thread B done at %0t", $time);
            #5  $display("Thread C done at %0t", $time);
        join  // waits for ALL threads to finish (15 time units total)
        $display("After fork-join at %0t", $time);
    end

    // disable: abort a named block or task
    // Used to implement timeout in fork-join
    initial begin
        fork
            begin : wait_for_done
                @(posedge clk);
                @(posedge clk);
                $display("Normal completion");
            end
            begin : timeout_block
                #1000;  // timeout
                $display("TIMEOUT! Disabling wait_for_done");
                disable wait_for_done;
            end
        join
        disable timeout_block;  // cancel timeout if done first
    end

    // fork-join with timeout pattern (common testbench idiom)
    task wait_with_timeout;
        input [31:0] max_cycles;
        output       timed_out;
        reg done;
        begin
            done = 0;
            timed_out = 0;
            fork
                begin : wait_task
                    // Wait for some event (simplified)
                    repeat(5) @(posedge clk);
                    done = 1;
                end
                begin : timeout_task
                    repeat(max_cycles) @(posedge clk);
                    if (!done) begin
                        timed_out = 1;
                        disable wait_task;
                    end
                end
            join
            disable timeout_task;
        end
    endtask

    reg t_out;
    initial begin
        wait_with_timeout(100, t_out);
        if (t_out) $display("Timed out");
        else       $display("Completed normally");
        $finish;
    end
endmodule
```

---

### Q13. What are `$time`, `$realtime`, and `$stime`? When does the difference matter?

**Answer:**

```verilog
`timescale 1ns/1ps
module tb_time;
    initial begin
        // $time: 64-bit integer. Scaled to the timescale's time unit.
        // At 1.5ns: $time returns 1 (truncated to integer time units).
        #1.5;
        $display("$time    = %0t", $time);      // 1 (truncated)

        // $realtime: real (floating point). Preserves fractional time.
        // At 1.5ns with `timescale 1ns/1ps: $realtime = 1.5
        $display("$realtime = %0t", $realtime); // 1.5

        // $stime: 32-bit unsigned version of $time. Wraps at 2^32 time units.
        // Use $time (64-bit) for long simulations.
        $display("$stime   = %0t", $stime);     // 1

        // Practical difference: fractions matter for precise timing checks
        #0.3;  // now at 1.8ns
        $display("$time = %0t, $realtime = %0f", $time, $realtime);
        // $time=1, $realtime=1.800000

        #0.2;  // now at 2.0ns
        $display("$time = %0t, $realtime = %0f", $time, $realtime);
        // $time=2, $realtime=2.000000

        // For setup/hold timing checks, $realtime is the correct choice.
        // For counting clock cycles, $time is sufficient.
        $finish;
    end
endmodule
```

---

### Q14. How do you generate a pseudo-random test that is reproducible?

**Answer:**

```verilog
module tb_reproducible_random;
    // To reproduce a failing test:
    // 1. Use a deterministic seed
    // 2. Print the seed at the start
    // 3. Allow the seed to be overridden at simulation invocation

    integer seed;

    initial begin
        // Default seed — use $time for non-reproducible runs,
        // or a fixed constant for reproducible runs
        seed = 12345;  // fixed: always same sequence

        // In a real flow, pass seed via plusarg:
        // vsim tb +SEED=98765
        // vvp tb +SEED=98765
        if ($test$plusargs("SEED"))
            $value$plusargs("SEED=%d", seed);

        $display("=== Simulation seed = %0d ===", seed);

        // Use seed explicitly in $random
        repeat(10) begin
            $display("Random: %0d", $random(seed));
        end

        // After seeding $random once, subsequent calls use the updated seed
        // No need to pass seed to every call
        repeat(10) begin
            $display("Continuing: %0d", $random);
        end

        $finish;
    end

    // Running: vvp tb_sim +SEED=42  -- gives reproducible sequence for seed=42
    // Running: vvp tb_sim           -- uses default seed 12345
endmodule
```

---

### Q15. How do you write a testbench that tests a design across multiple parameter configurations?

**Answer:**

```verilog
// Approach: use `define to swap parameter values, or use a loop
// with $cast (SystemVerilog). In plain Verilog, the simplest approach
// is to instantiate multiple DUT configurations.

`timescale 1ns/1ps
module tb_multi_config;

    // Config 1: 8-bit adder
    reg  [7:0] a8, b8;
    wire [8:0] sum8;
    ripple_carry_adder #(.WIDTH(8)) u_add8 (.a(a8), .b(b8), .cin(1'b0), .sum(sum8[7:0]), .cout(sum8[8]));

    // Config 2: 16-bit adder
    reg  [15:0] a16, b16;
    wire [16:0] sum16;
    ripple_carry_adder #(.WIDTH(16)) u_add16 (.a(a16), .b(b16), .cin(1'b0), .sum(sum16[15:0]), .cout(sum16[16]));

    // Config 3: 32-bit adder
    reg  [31:0] a32, b32;
    wire [32:0] sum32;
    ripple_carry_adder #(.WIDTH(32)) u_add32 (.a(a32), .b(b32), .cin(1'b0), .sum(sum32[31:0]), .cout(sum32[32]));

    integer i, fail_cnt;

    task test_adder_8;
        input [7:0] x, y;
        input [8:0] expected;
        begin
            a8 = x; b8 = y; #1;
            if (sum8 !== expected) begin
                $display("FAIL 8b: %0d + %0d = %0d (exp %0d)", x, y, sum8, expected);
                fail_cnt = fail_cnt + 1;
            end
        end
    endtask

    initial begin
        fail_cnt = 0;

        // 8-bit tests
        test_adder_8(8'd0,   8'd0,   9'd0);
        test_adder_8(8'd127, 8'd127, 9'd254);
        test_adder_8(8'd255, 8'd1,   9'd256);  // carry out
        test_adder_8(8'd200, 8'd200, 9'd400);

        // 16-bit: exhaustive is too slow, use random
        for (i = 0; i < 1000; i = i + 1) begin
            a16 = $urandom; b16 = $urandom;
            #1;
            if (sum16 !== ({1'b0,a16} + {1'b0,b16})) begin
                $display("FAIL 16b: %0d + %0d = %0d", a16, b16, sum16);
                fail_cnt = fail_cnt + 1;
            end
        end

        // 32-bit: random
        for (i = 0; i < 1000; i = i + 1) begin
            a32 = $urandom; b32 = $urandom;
            #1;
            if (sum32 !== ({1'b0,a32} + {1'b0,b32})) begin
                $display("FAIL 32b: %h + %h = %h", a32, b32, sum32);
                fail_cnt = fail_cnt + 1;
            end
        end

        if (fail_cnt == 0) $display("ALL PASSED");
        else               $display("%0d FAILURES", fail_cnt);
        $finish;
    end
endmodule
```

---

### Q16. What is the purpose of `$stop` versus `$finish`?

**Answer:**

```verilog
module tb_stop_vs_finish;
    initial begin
        #100;
        // $stop: pauses simulation and enters interactive debug mode.
        // The simulator prompt appears — you can inspect signals, step, etc.
        // Simulation state is preserved — you can $run to continue.
        // Use $stop during debugging when you want to inspect mid-simulation.
        $stop;

        // Simulation resumes here after $run in interactive mode
        #100;

        // $finish: terminates simulation entirely and exits the simulator.
        // Use $finish at the end of a test or on fatal errors.
        // Optionally: $finish(0) = normal exit, $finish(1) = print time+resources,
        //             $finish(2) = print time+resources+memory
        $finish(1);

        // $fatal: (Verilog-2005+) terminates simulation with an error message
        // and non-zero exit code. Used for testbench assertions.
        // $fatal(1, "FATAL: unexpected state %0d at %0t", state, $time);
    end
endmodule
```

---

### Q17. How do you write a testbench for an FSM with constrained random inputs?

**Answer:**

```verilog
`timescale 1ns/1ps
module tb_fsm_random;
    parameter NUM_CYCLES = 10000;

    reg clk, rst_n, in;
    wire detected;

    moore_101_detector dut (.clk(clk), .rst_n(rst_n), .in(in), .detected(detected));

    initial clk = 0;
    always #5 clk = ~clk;

    // Reference model tracking state
    reg [1:0] ref_state;
    reg ref_detected;
    localparam S_IDLE=2'd0, S_1=2'd1, S_10=2'd2, S_101=2'd3;

    task ref_tick;
        input in_val;
        begin
            case (ref_state)
                S_IDLE: ref_state = in_val ? S_1   : S_IDLE;
                S_1:    ref_state = in_val ? S_1   : S_10;
                S_10:   ref_state = in_val ? S_101 : S_IDLE;
                S_101:  ref_state = in_val ? S_1   : S_10;
            endcase
            ref_detected = (ref_state == S_101);
        end
    endtask

    integer i, errors;
    initial begin
        errors = 0;
        ref_state = S_IDLE;

        rst_n = 0; in = 0;
        repeat(3) @(posedge clk);
        @(negedge clk); rst_n = 1;

        for (i = 0; i < NUM_CYCLES; i = i + 1) begin
            @(negedge clk);
            in = $urandom_range(1, 0);  // random 0 or 1
            ref_tick(in);
            @(posedge clk); #1;

            if (detected !== ref_detected) begin
                $display("MISMATCH at cycle %0d: in=%b dut=%b ref=%b",
                         i, in, detected, ref_detected);
                errors = errors + 1;
                if (errors > 10) begin
                    $display("Too many errors, aborting");
                    $finish;
                end
            end
        end

        $display("Random test done: %0d cycles, %0d errors", NUM_CYCLES, errors);
        $finish;
    end
endmodule
```

---

### Q18. What is coverage in simulation and how do you track toggle coverage manually?

**Answer:**

Formal coverage tools (like Synopsys VCS, Cadence Xcelium) have built-in coverage. In plain Verilog, you can track simple toggle coverage manually:

```verilog
module tb_manual_coverage;
    parameter N_SIGNALS = 8;

    reg [7:0] dut_outputs;  // hypothetical 8-bit bus

    // Track whether each bit has toggled 0->1 and 1->0
    reg [7:0] seen_high;  // bit went high at least once
    reg [7:0] seen_low;   // bit went low at least once
    reg [7:0] prev_val;

    integer i;
    integer clk_count;

    always @(dut_outputs) begin
        for (i = 0; i < 8; i = i + 1) begin
            if (dut_outputs[i] &&  !prev_val[i]) seen_high[i] = 1;
            if (!dut_outputs[i] && prev_val[i])  seen_low[i]  = 1;
        end
        prev_val = dut_outputs;
    end

    task print_coverage;
        integer j;
        real coverage;
        integer covered_bits;
        begin
            covered_bits = 0;
            $display("\n=== Toggle Coverage Report ===");
            for (j = 0; j < 8; j = j + 1) begin
                $display("  Bit %0d: saw_high=%b saw_low=%b %s",
                         j, seen_high[j], seen_low[j],
                         (seen_high[j] & seen_low[j]) ? "FULL" : "PARTIAL");
                if (seen_high[j] & seen_low[j]) covered_bits = covered_bits + 1;
            end
            coverage = (covered_bits * 100.0) / 8.0;
            $display("Toggle coverage: %0.1f%% (%0d/8 bits fully toggled)",
                     coverage, covered_bits);
        end
    endtask

    initial begin
        seen_high = 0; seen_low = 0; prev_val = 0; clk_count = 0;
        // ... run stimulus ...
        dut_outputs = 8'b0101_0101;
        #10 dut_outputs = 8'b1010_1010;
        #10 dut_outputs = 8'b1111_0000;
        #10 dut_outputs = 8'b0000_1111;
        print_coverage;
        $finish;
    end
endmodule
```
