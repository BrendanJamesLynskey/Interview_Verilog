# Verilog Always Blocks and Assignments — Interview Preparation

## Topics Covered
`always @(*)` for combinational logic, `always @(posedge clk)` for sequential logic, continuous assignment (`assign`), `initial` blocks (simulation only), sensitivity lists, procedural assignment.

---

## Fundamentals

### Q1. What are the three primary ways to drive a signal in Verilog? When do you use each?

**Answer:**

```verilog
module driving_methods (
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] a, b,
    output wire [7:0] comb_out,   // driven by continuous assign
    output reg  [7:0] ff_out,     // driven by clocked always
    output reg  [7:0] comb_reg    // driven by combinational always
);

    // METHOD 1: Continuous assignment (assign)
    // - LHS must be wire (net type)
    // - Evaluated continuously whenever RHS changes
    // - Models combinational logic
    assign comb_out = a & b;

    // METHOD 2: Clocked always block
    // - LHS must be reg (variable type)
    // - Triggered by clock edge
    // - Models sequential (flip-flop) logic
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            ff_out <= 8'h00;
        else
            ff_out <= a + b;
    end

    // METHOD 3: Combinational always block
    // - LHS must be reg, but synthesizes to gates (no flip-flop)
    // - Triggered whenever any input in sensitivity list changes
    always @(*) begin
        comb_reg = a | b;    // blocking assignment appropriate here
    end

endmodule
```

**Rule for choosing:**
- Pure combinational with simple expression: use `assign`
- Combinational with complex control flow (if/case): use `always @(*)`
- Sequential (clocked): use `always @(posedge clk)`

---

### Q2. What is a sensitivity list and what happens if it is incomplete?

**Answer:**

The sensitivity list in `always @(...)` defines which signal changes trigger re-evaluation of the block. An incomplete sensitivity list is a classic simulation-synthesis mismatch bug.

```verilog
module incomplete_sensitivity;
    reg [7:0] a, b, sel;
    reg [7:0] out_bad, out_good;

    // BAD: incomplete sensitivity list
    // 'b' is missing — if only 'b' changes, block does NOT re-evaluate
    // Simulation: out_bad may be stale when b changes
    // Synthesis: synthesizes CORRECTLY (infers full sensitivity from logic)
    // Result: SIMULATION MISMATCH with synthesized hardware!
    always @(a or sel) begin    // 'b' missing!
        if (sel)
            out_bad = a;
        else
            out_bad = b;        // b read but not in sensitivity list
    end

    // GOOD: complete sensitivity list using @(*) wildcard (Verilog-2001)
    // @(*) automatically includes every signal read in the block
    always @(*) begin
        if (sel)
            out_good = a;
        else
            out_good = b;       // b automatically in sensitivity
    end

endmodule
```

**Key point:** `always @(*)` was introduced in Verilog-2001 specifically to eliminate incomplete sensitivity list bugs. Always use `@(*)` for combinational blocks — never manually list signals.

**Interview warning:** "What happens if I write `always @(a, b)` and forget `sel`?" Answer: In simulation, the mux output won't update when `sel` changes. In synthesis, the hardware works correctly (synthesis infers full sensitivity). This is a simulation-synthesis mismatch that can mask bugs in simulation.

---

### Q3. What are `initial` blocks? Why are they not synthesizable?

**Answer:**

```verilog
module initial_demo;
    reg [7:0] count = 0;    // inline initialization (equivalent to initial)
    reg [7:0] data;
    reg       clk;

    // initial block: executes once at time 0, then never again
    // Used for: testbench setup, simulation-only initialization, waveform gen
    initial begin
        clk  = 0;
        data = 8'hAA;
        #10 data = 8'hBB;
        #10 data = 8'hCC;
        $display("Initial block done at time %0t", $time);
    end

    // Clock generation — initial + always
    initial clk = 0;
    always #5 clk = ~clk;

    // SYNTHESIS: initial blocks are not synthesizable because:
    // 1. Real hardware has no concept of "time 0 for all signals"
    // 2. Reset is the hardware mechanism for initialization
    // 3. FPGA exception: some tools support initial blocks for BRAM init
    //    and flip-flop initial values (vendor extension)

    // Correct synthesizable initialization: use synchronous or asynchronous reset
    reg [7:0] synth_reg;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            synth_reg <= 8'h00;  // reset = initialization for synthesis
        else
            synth_reg <= data;
    end
endmodule
```

**FPGA exception:** Xilinx and Intel FPGA tools do support `initial` blocks for FPGA primitive initialization (flip-flop power-up state, BRAM contents). This is a vendor extension beyond the Verilog standard. ASIC synthesis tools ignore `initial` blocks.

**Rule:** Never rely on `initial` blocks for synthesizable design intent. Use reset. Only use `initial` in testbenches.

---

### Q4. What is a continuous assignment (`assign`)? What are its rules and limitations?

**Answer:**

```verilog
module assign_rules;
    wire [7:0] a, b;
    wire [7:0] result;
    wire       enable;
    reg  [7:0] reg_sig;

    // LEGAL: wire on LHS, expression on RHS
    assign result = a & b;

    // LEGAL: conditional (ternary) — models a mux
    wire [7:0] mux_out;
    assign mux_out = enable ? a : b;

    // LEGAL: part-select on LHS
    wire [3:0] upper_nibble;
    assign upper_nibble = result[7:4];

    // LEGAL: concatenation on LHS
    wire sign_bit, [6:0] magnitude;
    assign {sign_bit, magnitude} = result[7:0];  // split bus

    // ILLEGAL: reg on LHS of assign
    // assign reg_sig = a;  // compile error: reg cannot be on LHS of assign

    // ILLEGAL: assign cannot be inside always/initial
    // always @(*) begin
    //     assign result2 = a;  // procedural assign — different concept, avoid!
    // end

    // Multiple assign to same wire: LEGAL but creates multiple drivers
    // assign result = a;
    // assign result = b;  // conflict: both drive result — x if a != b

    // Assign with delay (synthesis ignores delay, simulation uses it)
    wire [7:0] delayed_out;
    assign #5 delayed_out = a;  // 5-time-unit propagation delay

endmodule
```

**Continuous assignment characteristics:**
- Evaluated any time the RHS changes
- Zero delay by default (unless `#delay` specified)
- LHS must be a net (wire, tri, etc.) — never a reg
- No ordering dependence — multiple assigns are concurrent

---

### Q5. How do you model a synchronous reset vs an asynchronous reset?

**Answer:**

```verilog
module reset_types (
    input  wire       clk,
    input  wire       rst_n,    // active-low reset
    input  wire [7:0] d,
    output reg  [7:0] q_sync,
    output reg  [7:0] q_async
);

    // SYNCHRONOUS RESET:
    // - rst_n NOT in sensitivity list
    // - Reset only takes effect on clock edge
    // - Synthesis: reset is part of the combinational input to FF's D
    // - Advantage: glitch-immune (short rst_n pulse has no effect)
    // - Disadvantage: need at least one clock cycle for reset to take effect
    always @(posedge clk) begin
        if (!rst_n)
            q_sync <= 8'h00;
        else
            q_sync <= d;
    end

    // ASYNCHRONOUS RESET:
    // - rst_n IS in sensitivity list (negedge for active-low)
    // - Reset takes effect immediately, regardless of clock
    // - Synthesis: FF has dedicated asynchronous clear/preset pin
    // - Advantage: immediate effect, can reset without a running clock
    // - Disadvantage: deassertion must be synchronized to clock (reset removal problem)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q_async <= 8'h00;   // async reset: triggered by rst_n falling edge
        else
            q_async <= d;       // normal operation: triggered by clk rising edge
    end

endmodule
```

**Industry practice:** Most modern ASIC designs use **synchronous reset** for the following reasons:
- Easier static timing analysis (reset is a normal logic path)
- No metastability risk from reset deassertion
- Cleaner synthesis results

Asynchronous reset is used when:
- Clock may not be running at reset time
- Specific sequential elements require async clear (e.g., power-on reset circuits)
- Required by the flip-flop library (some FPGA FFs only have async reset)

---

### Q6. What is the sensitivity list syntax for Verilog-1995 vs Verilog-2001?

**Answer:**

```verilog
module sensitivity_syntax;
    reg a, b, c, out;

    // Verilog-1995 style: comma or 'or' as separator
    always @(a or b or c)       // 'or' keyword
        out = a & b | c;

    always @(a, b, c)           // comma separator (same meaning)
        out = a & b | c;

    // Verilog-2001: @(*) wildcard — infers complete sensitivity list
    always @(*)
        out = a & b | c;        // a, b, c automatically included

    // Clock edge syntax (no change between versions):
    always @(posedge clk)       // rising edge only
        q <= d;

    always @(negedge clk)       // falling edge only
        q <= d;

    // Both edges (unusual — models both edges of clock):
    always @(posedge clk or negedge clk)
        q <= d;

    // Mixed: async reset + clock
    always @(posedge clk or posedge rst)   // active-high async reset
        if (rst) q <= 0;
        else     q <= d;

    always @(posedge clk or negedge rst_n)  // active-low async reset
        if (!rst_n) q <= 0;
        else        q <= d;

endmodule
```

**`@(*)` details:**
- Includes every net and variable that is READ in the block
- Excludes variables that are only WRITTEN (LHS of assignments)
- Excludes signals inside function calls that are not visible to the block
- Is the required style for all combinational blocks in modern Verilog

---

### Q7. What is a procedural always block and why must sequential blocks use nonblocking assignments?

**Answer:**

```verilog
module sequential_nba;
    reg [7:0] a, b, c;

    // WRONG: blocking assignments in sequential block
    // This creates a race condition and does not model flip-flops correctly
    always @(posedge clk) begin
        a = in;      // blocking: a updates immediately
        b = a;       // sees NEW value of a — all three update in one clock cycle
        c = b;       // this is a combinational chain, not a shift register!
    end

    // CORRECT: nonblocking assignments in sequential block
    // Models three flip-flops correctly — a pipeline/shift register
    always @(posedge clk) begin
        a <= in;     // all RHS evaluated using OLD values first
        b <= a;      // sees OLD value of a — proper 1-cycle delay
        c <= b;      // sees OLD value of b — proper 1-cycle delay
    end
    // After the clock edge:
    // new_a = old_in, new_b = old_a, new_c = old_b
    // This is a 3-stage shift register

endmodule
```

**The Cummings rule (from Clifford Cummings' seminal papers):**
- Sequential always blocks (`@(posedge clk)`): use **nonblocking** (`<=`)
- Combinational always blocks (`@(*)`): use **blocking** (`=`)
- Never mix blocking and nonblocking in the same always block

---

### Q8. What is a multi-always-block design style and what are its rules?

**Answer:**

The recommended style separates sequential and combinational logic into distinct always blocks:

```verilog
// TWO-BLOCK sequential design style (recommended)
module two_block_style (
    input  wire       clk, rst_n,
    input  wire [7:0] d,
    output reg  [7:0] q
);
    // Block 1: Sequential — only FF, no logic, all nonblocking
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            q <= 8'h00;
        else
            q <= d;      // next state comes from combinational block
    end

    // For pure combinational output: use assign or separate always @(*)

endmodule

// THREE-BLOCK FSM style (for state machines):
module three_block_fsm (
    input  wire clk, rst_n, in,
    output reg  out
);
    // State encoding
    localparam S_IDLE = 2'd0;
    localparam S_RUN  = 2'd1;
    localparam S_DONE = 2'd2;

    reg [1:0] state, next_state;

    // Block 1: State register — sequential, nonblocking
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= S_IDLE;
        else
            state <= next_state;
    end

    // Block 2: Next-state logic — combinational, blocking
    always @(*) begin
        next_state = state;    // default: hold state
        case (state)
            S_IDLE: if (in) next_state = S_RUN;
            S_RUN:  if (!in) next_state = S_DONE;
            S_DONE: next_state = S_IDLE;
        endcase
    end

    // Block 3: Output logic — combinational, blocking
    always @(*) begin
        out = (state == S_RUN);
    end

endmodule
```

---

### Q9. What is the behavior of an `always` block with no sensitivity list (`always begin ... end`)?

**Answer:**

An `always` block with no sensitivity list and no delay runs forever in an infinite loop at time zero:

```verilog
module infinite_loop_demo;
    reg a;

    // DANGEROUS: zero-delay infinite loop
    // This hangs the simulator at time 0 — simulation never advances
    always begin
        a = ~a;  // flips immediately, loops forever, time never advances
    end

    // CORRECT: needs a timing control to allow simulation to advance
    always begin
        a = 0;
        #5;     // delay allows simulation to advance to time 5
        a = 1;
        #5;
    end

    // Alternative: always @(*) or always @(sensitivity)
    // These block until a triggering event occurs
endmodule
```

**In synthesis:** `always begin` without any sensitivity or delay is not meaningful for synthesis. Synthesis tools require either an edge-sensitive or level-sensitive (combinational) always block to produce meaningful hardware.

**Legitimate uses of `always begin`:**
- Clock generators in testbenches: `always #5 clk = ~clk;`
- Continuous waveform generation in simulation models
- Infinite state machine loops in behavioral models

---

### Q10. What is procedural continuous assignment (`assign`/`deassign` inside `always`)?

**Answer:**

Procedural continuous assignment is a special construct that allows `assign` to be used inside `always` or `initial` blocks. It overrides procedural assignments:

```verilog
module proc_assign_demo;
    reg [7:0] out;
    reg [7:0] force_val = 8'hFF;

    initial begin
        out = 8'h00;        // normal procedural assignment

        // Procedural assign: makes 'out' continuously track force_val
        assign out = force_val;  // out is now "locked" to force_val

        force_val = 8'hAA;
        #5;                  // out follows force_val: now 8'hAA

        // Deassign: releases 'out' from the continuous assignment
        deassign out;        // out retains last value (8'hAA)

        out = 8'h00;         // now normal procedural assignment works again
    end

endmodule
```

**Important:** Procedural `assign`/`deassign` is used primarily in simulation models (e.g., modeling a set/reset flip-flop at the behavioral level). It is NOT synthesizable and should not appear in RTL.

**Force/release:** A related simulation-only construct that can override even driven nets:

```verilog
initial begin
    force tb.dut.internal_wire = 1'b1;  // overrides driven value
    #100;
    release tb.dut.internal_wire;       // returns to driven value
end
```

---

## Intermediate

### Q11. How does Verilog model a latch behaviorally? What causes unintentional latch inference?

**Answer:**

A latch is level-sensitive storage. It is inferred when a combinational always block has an incomplete assignment — when some code path does not assign the output:

```verilog
module latch_inference;
    reg [7:0] out_latch, out_reg;
    reg [7:0] d;
    reg       enable, sel;

    // LATCH INFERRED: when enable=0, out_latch holds its previous value
    // This is because the else branch is missing
    always @(*) begin
        if (enable)
            out_latch = d;
        // MISSING: else out_latch = something;
        // Synthesis must preserve old value -> LATCH
    end

    // NO LATCH: default assignment covers all paths
    always @(*) begin
        out_reg = 8'h00;       // default assignment at top of block
        if (enable)
            out_reg = d;       // overrides default when enable=1
        // else: out_reg stays 8'h00 from default — no state needed
    end

    // LATCH from case:
    reg [7:0] case_out;
    always @(*) begin
        case (sel)
            1'b1: case_out = d;
            // 1'b0 case missing -> latch on sel=0
        endcase
    end

    // NO LATCH: default case covers missing paths
    always @(*) begin
        case (sel)
            1'b1:    case_out = d;
            default: case_out = 8'h00;  // explicit default
        endcase
    end

endmodule
```

**When intentional latches are used:**
- Gated clock equivalents (rare in modern design)
- Enable-based pipelines (historically)
- Most modern teams avoid latches entirely — synthesis and timing analysis are more complex for level-sensitive elements

---

### Q12. What is the difference between `if`/`else` and `case` for modeling priority vs parallel logic?

**Answer:**

```verilog
module priority_vs_parallel;
    reg [3:0] in;
    reg [1:0] out_priority, out_parallel;

    // IF/ELSE: creates PRIORITY logic — conditions checked in order
    // Synthesis: mux chain (each condition gates the previous)
    // Use when conditions can overlap and priority must be enforced
    always @(*) begin
        if      (in[3]) out_priority = 2'd3;  // highest priority
        else if (in[2]) out_priority = 2'd2;
        else if (in[1]) out_priority = 2'd1;
        else            out_priority = 2'd0;  // lowest priority
    end

    // CASE: creates PARALLEL logic — all branches checked simultaneously
    // Synthesis: one-hot decode or binary decode mux (no priority)
    // Use when conditions are mutually exclusive (one-hot, binary encoded)
    always @(*) begin
        case (in)
            4'b0001: out_parallel = 2'd0;
            4'b0010: out_parallel = 2'd1;
            4'b0100: out_parallel = 2'd2;
            4'b1000: out_parallel = 2'd3;
            default: out_parallel = 2'd0;
        endcase
    end

    // CASEZ: treats z (and ?) as don't-care in pattern matching
    always @(*) begin
        casez (in)
            4'b1???: out_priority = 2'd3;  // in[3]=1, any others
            4'b01??: out_priority = 2'd2;
            4'b001?: out_priority = 2'd1;
            4'b0001: out_priority = 2'd0;
            default: out_priority = 2'd0;
        endcase
    end

    // CASEX: treats x AND z as don't-care (use casez instead — casex is dangerous)
    // casex can mask real x values in simulation

endmodule
```

**Interview tip:** "`if/else` for priority, `case` for parallel" is the standard interviewer phrasing. The synthesis result matters: `if/else` chains produce deeper logic (slower, more area in some cases) while `case` can produce flat parallel decode structures.

---

### Q13. How do you model a clock divider using `always` blocks?

**Answer:**

```verilog
module clock_divider (
    input  wire clk,
    input  wire rst_n,
    output wire clk_div2,   // divide by 2
    output reg  clk_div4    // divide by 4
);
    reg toggle;

    // Divide by 2: toggle flip-flop
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            toggle <= 1'b0;
        else
            toggle <= ~toggle;
    end
    assign clk_div2 = toggle;

    // Divide by 4 using counter
    reg [1:0] count;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count   <= 2'd0;
            clk_div4 <= 1'b0;
        end else begin
            count <= count + 1;
            if (count == 2'd1)     // toggle every 2 cycles -> period of 4
                clk_div4 <= ~clk_div4;
        end
    end

    // CAUTION: Generated clocks (clk_div2, clk_div4) must be defined
    // in synthesis constraints (SDC) as generated clocks derived from clk.
    // Gated or divided clocks require careful clock domain management.

endmodule
```

**Interview caution:** Driving logic from a divided clock (as a gate-level signal, not a clock) is a common RTL mistake. Always route clock signals through clock routing networks (dedicated clock buffers/spines), not through regular logic. In FPGA, use MMCM/PLL primitives for clock division.

---

### Q14. What is an event control (`@`) vs a delay control (`#`) in Verilog?

**Answer:**

```verilog
module timing_controls;
    reg clk = 0;
    reg data;

    // DELAY CONTROL: wait a fixed simulation time
    initial begin
        #10 data = 1;        // data becomes 1 at time 10
        #20 data = 0;        // data becomes 0 at time 30
    end

    // EVENT CONTROL: wait for a specific signal event
    initial begin
        @(posedge clk);      // wait for rising edge of clk
        data = 1;

        @(negedge clk);      // wait for falling edge
        data = 0;

        @(data);             // wait for any change on data
        $display("data changed at %0t", $time);
    end

    // EVENT CONTROL with edge: used in sensitivity list
    always @(posedge clk)
        $display("rising edge at %0t", $time);

    // COMBINING: delay then event
    initial begin
        #100;                // wait 100 time units
        @(posedge clk);      // then wait for next rising edge
        data = 1;            // now assign
    end

    // Clock generation using delay
    always #5 clk = ~clk;   // 10-time-unit period

endmodule
```

**Key differences:**

| Control | Type | Use in synthesis |
|---|---|---|
| `#delay` | Time-based delay | Not synthesizable (except for assign delays) |
| `@(event)` | Edge/level trigger | Synthesizable in always sensitivity lists |
| `@(*)` | Any RHS change | Synthesizable — combinational always |
| `@(posedge/negedge)` | Clock edge | Synthesizable — sequential always |

---

### Q15. How do you write a testbench `always` block for clock generation and what are the common patterns?

**Answer:**

```verilog
`timescale 1ns/1ps   // time unit / precision

module tb_clock_gen;
    reg clk_100mhz;   // 100 MHz = 10ns period
    reg clk_50mhz;    // 50 MHz = 20ns period
    reg clk_33mhz;    // ~33 MHz = 30ns period

    // Pattern 1: initial + always (most common)
    initial clk_100mhz = 1'b0;
    always #5 clk_100mhz = ~clk_100mhz;   // 5ns half-period

    // Pattern 2: always begin (equivalent)
    always begin
        clk_50mhz = 1'b0; #10;
        clk_50mhz = 1'b1; #10;
    end

    // Pattern 3: asymmetric duty cycle (e.g., 60% high, 40% low)
    reg clk_asymmetric;
    initial clk_asymmetric = 0;
    always begin
        #6 clk_asymmetric = 1;   // high for 6ns
        #4 clk_asymmetric = 0;   // low for 4ns
    end

    // Pattern 4: phase-shifted clock
    reg clk_phase90;
    initial begin
        #2.5;                     // 90-degree phase shift from 100MHz clock
        clk_phase90 = 0;
    end
    always #5 clk_phase90 = ~clk_phase90;

    // Pattern 5: conditional stop (after N cycles)
    integer cycle_count;
    initial begin
        cycle_count = 0;
        clk_33mhz   = 0;
    end
    always begin
        #15 clk_33mhz = ~clk_33mhz;
        if (clk_33mhz == 0) begin    // count rising edges
            cycle_count = cycle_count + 1;
            if (cycle_count >= 1000) begin
                $display("1000 cycles completed");
                $finish;
            end
        end
    end

endmodule
```

---

## Advanced

### Q16. What is the simulation scheduling algorithm for `always` blocks, and how does it relate to race conditions?

**Answer:**

Verilog simulation uses a stratified event queue with multiple regions per time step:

1. **Active region:** Blocking assignments, `$display`, continuous assignment updates, nonblocking RHS evaluation
2. **Inactive region:** `#0` delays (deferred active events)
3. **NBA (NonBlocking Assignment) region:** Nonblocking assignment updates (LHS committed)
4. **Postponed region:** `$monitor`, `$strobe`

```verilog
module scheduling_demo;
    reg a, b;

    // Both blocks trigger at the same time (posedge clk)
    // Order of execution between blocks is NONDETERMINISTIC
    // This is a RACE CONDITION with blocking assignments

    always @(posedge clk) begin
        a = 0;        // blocking: immediate update
        b = a;        // sees new a (0) — depends on execution order!
    end

    always @(posedge clk) begin
        b = 1;        // another blocking assignment to b
    end
    // Result: b could be 0 or 1 depending on simulator scheduling

    // FIX: use nonblocking — NBA region serializes updates
    reg x, y;
    always @(posedge clk) begin
        x <= 0;       // RHS evaluated in active region: old x
        y <= x;       // RHS evaluated in active region: old x -> y = old x
    end
    // NBA region: x updated to 0, y updated to old_x
    // No race condition — order between blocks doesn't matter

endmodule
```

**The key insight:** Nonblocking assignments separate the RHS evaluation (active region, reads old values) from the LHS update (NBA region, writes new values). All RHS evaluations happen before any LHS updates, eliminating race conditions between concurrent always blocks.

---

### Q17. How do you model a pipeline stage using `always` blocks?

**Answer:**

```verilog
// 3-stage pipeline: A -> B -> C
// Each stage registers its output
module pipeline_3stage #(parameter WIDTH = 8) (
    input  wire             clk,
    input  wire             rst_n,
    input  wire [WIDTH-1:0] stage_a_in,
    output wire [WIDTH-1:0] stage_c_out
);
    // Pipeline registers
    reg [WIDTH-1:0] stage_a_out;   // output of stage A (input to B)
    reg [WIDTH-1:0] stage_b_out;   // output of stage B (input to C)
    reg [WIDTH-1:0] stage_c_reg;   // output of stage C

    // Stage A: multiply by 2 (shift left)
    wire [WIDTH-1:0] stage_a_result = stage_a_in << 1;

    // Stage B: add 1
    wire [WIDTH-1:0] stage_b_result = stage_a_out + 1;

    // Stage C: invert
    wire [WIDTH-1:0] stage_c_result = ~stage_b_out;

    // All registers clocked together — single always block for all pipeline FFs
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stage_a_out <= {WIDTH{1'b0}};
            stage_b_out <= {WIDTH{1'b0}};
            stage_c_reg <= {WIDTH{1'b0}};
        end else begin
            stage_a_out <= stage_a_result;   // clock A's result into A's output reg
            stage_b_out <= stage_b_result;   // clock B's result into B's output reg
            stage_c_reg <= stage_c_result;   // clock C's result into C's output reg
        end
    end

    assign stage_c_out = stage_c_reg;

    // Total latency: 3 clock cycles from input to output
    // Throughput: 1 result per clock cycle (pipelined)

endmodule
```

---

### Q18. What happens if you have multiple `always` blocks that all try to drive the same `reg`?

**Answer:**

```verilog
module multiple_drivers_reg;
    reg shared_reg;

    // ILLEGAL: multiple always blocks driving the same reg
    // This is a compile error in most simulators (Cadence, Synopsys)
    // or produces undefined behavior

    always @(posedge clk) begin
        shared_reg <= a;    // driver 1
    end

    always @(posedge clk) begin
        shared_reg <= b;    // driver 2 — ILLEGAL: reg has multiple drivers
    end

    // LEGAL: single always block with mux logic
    always @(posedge clk) begin
        if (select)
            shared_reg <= a;
        else
            shared_reg <= b;
    end

    // ALSO LEGAL: use wire for net, allow multiple drivers
    // (but wire has resolution function — x on conflict)
    wire shared_wire;
    assign shared_wire = a;    // driver 1
    assign shared_wire = b;    // driver 2 — legal for wire, may produce x

endmodule
```

**Rule:** A `reg` may only be driven by a single `always` block (or `initial` block). Multiple procedural blocks driving the same `reg` is semantically undefined and most tools treat it as an error. Use `wire` for multi-driver nets (with appropriate resolution).

---

### Q19. How does `force`/`release` differ from `assign`/`deassign`, and when do you use each?

**Answer:**

```verilog
module force_release_demo;
    reg  my_reg;
    wire my_wire;
    reg  driver;

    assign my_wire = driver;  // normal continuous driver

    initial begin
        driver  = 1'b0;      // wire is 0
        my_reg  = 1'b0;

        // ASSIGN/DEASSIGN: only for reg variables, overrides procedural
        assign my_reg = 1'b1;    // reg continuously driven to 1
        #10;
        // even if "my_reg = 0" is in another block, it is overridden
        deassign my_reg;         // releases — reg holds last value (1)

        // FORCE/RELEASE: for both reg AND wire, overrides everything
        force my_wire = 1'b1;   // overrides the assign driver (driver=0 ignored)
        force my_reg  = 1'b0;   // overrides assign or procedural
        #10;
        release my_wire;        // driver resumes: wire returns to driver=0
        release my_reg;         // procedural control resumes

        // HIERARCHY: force can target any signal via hierarchical path
        force tb.dut.internal_node = 1'bx;  // inject x for error testing
        #5;
        release tb.dut.internal_node;
    end

endmodule
```

**Summary:**

| Construct | Targets | Override | Synthesizable |
|---|---|---|---|
| `assign`/`deassign` | `reg` only | Procedural assigns | No |
| `force`/`release` | `reg` or `wire` | Everything | No |
| Both | Simulation only | — | No |

**Use case:** `force`/`release` is valuable for fault injection testing and for overriding internal signals in simulation without modifying the DUT source code.

---

### Q20. How do you write a safe `always @(*)` block that guarantees no latch inference for all cases?

**Answer:**

The two reliable techniques are: (1) assign a default to every output at the top, and (2) ensure every branch of every conditional covers every output.

```verilog
module no_latch_guaranteed (
    input  wire [1:0] sel,
    input  wire [7:0] a, b, c,
    output reg  [7:0] out1, out2
);

    // TECHNIQUE 1: Default assignment at top — safest pattern
    always @(*) begin
        // Assign defaults FIRST — these are overridden by the case below
        out1 = 8'h00;   // safe default
        out2 = 8'hFF;   // safe default

        case (sel)
            2'd0: begin
                out1 = a;
                // out2 not assigned here -> takes default 8'hFF
            end
            2'd1: begin
                out1 = b;
                out2 = a;
            end
            2'd2: begin
                out2 = c;
                // out1 not assigned here -> takes default 8'h00
            end
            // default case not required — all 4 combinations either handled
            // or fall through to the defaults above
        endcase
    end

    // TECHNIQUE 2: Explicit default case in case statement
    always @(*) begin
        case (sel)
            2'd0:    out1 = a;
            2'd1:    out1 = b;
            2'd2:    out1 = c;
            default: out1 = 8'h00;  // covers sel=3 — no latch
        endcase
        // out2 similarly needs all paths covered
    end

endmodule
```

**Lint check:** Good lint tools (SpyGlass, Questa Lint) will flag any `always @(*)` block where a `reg` is not assigned on all paths as "potential latch." This is a mandatory lint rule in production design.

---

## Quick Reference

| Construct | Type | LHS type | Synthesizable |
|---|---|---|---|
| `assign` | Continuous | `wire` | Yes |
| `always @(*)` | Combinational | `reg` | Yes |
| `always @(posedge clk)` | Sequential | `reg` | Yes |
| `initial` | One-shot | `reg`/`wire` | FPGA only |
| `always begin` | Infinite loop | `reg` | No (hangs sim) |
| `force/release` | Override | Both | No |
| `assign/deassign` | Procedural | `reg` only | No |

| Pattern | Result in synthesis |
|---|---|
| `always @(posedge clk)` + `<=` | Flip-flop |
| `always @(*)` + `=` | Combinational gate |
| `always @(*)` + incomplete assign | Latch (bug) |
| `assign` statement | Combinational gate |
| Missing `else` in `always @(*)` | Latch (bug) |
