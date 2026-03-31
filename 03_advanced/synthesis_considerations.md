# Verilog Synthesis Considerations — Interview Preparation

## Topics Covered
Synthesisable vs non-synthesisable constructs, latch inference, `full_case`/`parallel_case` risks, resource sharing, pipelining, coding for area vs speed, combinational loops, constant propagation, and synthesis-simulation mismatch.

---

## Fundamentals

### Q1. Which Verilog constructs are non-synthesisable?

**Answer:**

Synthesis tools convert RTL to a gate-level netlist. They support a well-defined synthesisable subset of Verilog. The following constructs are simulation-only:

```verilog
// NON-SYNTHESISABLE: simulation and testbench only
module non_synth_demo;

    // 1. Initial blocks with real-world delays
    initial begin
        #100 $display("This runs at 100 ns");  // #delay in initial — not synthesisable
    end

    // 2. System tasks
    initial begin
        $display("output");     // non-synth
        $readmemh("f.hex", m);  // non-synth (except for initialising RAMs)
        $finish;                // non-synth
        $fopen("log.txt","w");  // non-synth
    end

    // 3. Real and integer data types used as signals
    real voltage;        // non-synth as a net
    integer loop_count;  // synthesisable ONLY as a loop variable in for loops

    // 4. force/release
    reg a;
    initial force a = 1'b1;   // non-synth — simulation override only
    initial release a;

    // 5. wait statements
    reg done;
    always wait (done) begin end  // non-synth — not a clocked or combinational event

    // 6. Timing controls in always blocks (other than edge events)
    always #10 clk = ~clk;    // non-synth — absolute delay

    // 7. forever with non-edge timing
    always begin
        #5;
        clk = ~clk;   // non-synth
    end

    // 8. $random as a signal driver (non-synth)
    reg [7:0] data;
    assign data = $random;  // non-synth

endmodule

// SYNTHESISABLE SUBSET:
// - module/endmodule, port declarations
// - wire, reg declarations
// - parameter, localparam
// - assign (continuous assignment)
// - always @(posedge/negedge clk) — sequential logic
// - always @(*) or always @(sensitivity list) — combinational logic
// - if/else, case/casez/casex
// - for loops with constant bounds
// - generate blocks
// - arithmetic (+, -, *, <<, >>)
// - Bitwise/logical operators
// - Conditional operator ?:
// - Module instantiation
// - $clog2 (elaboration-time, not simulation-time)
```

---

### Q2. Under what conditions does a latch get inferred instead of combinational logic?

**Answer:**

A latch is inferred when a combinational `always` block does not assign a value to an output in all possible conditions. The signal retains its previous value — which is exactly what a latch does.

```verilog
// LATCH INFERRED: output 'z' not assigned in all branches
module latch_example (
    input  sel, a, b,
    output reg z
);
    always @(*) begin
        if (sel)
            z = a;
        // MISSING: else branch — z not assigned when sel=0.
        // Synthesis infers a latch: z holds previous value when sel=0.
    end
endmodule

// LATCH INFERRED: case statement without default or full coverage
module latch_case (
    input  [1:0] sel,
    input  [3:0] a, b, c,
    output reg [3:0] z
);
    always @(*) begin
        case (sel)
            2'b00: z = a;
            2'b01: z = b;
            2'b10: z = c;
            // sel=2'b11 not handled — latch inferred
        endcase
    end
endmodule

// FIXES:

// Fix 1: Add else / default
always @(*) begin
    if (sel) z = a;
    else     z = b;  // explicit else
end

// Fix 2: Assign a default before the case statement
always @(*) begin
    z = 4'b0;        // default
    case (sel)
        2'b00: z = a;
        2'b01: z = b;
        2'b10: z = c;
        // sel=2'b11: z remains 4'b0 from default — no latch
    endcase
end

// Fix 3: Explicit default case item
always @(*) begin
    case (sel)
        2'b00:   z = a;
        2'b01:   z = b;
        2'b10:   z = c;
        default: z = 4'b0;
    endcase
end
```

**Rule:** Every signal assigned in a combinational `always` block must be assigned in every possible execution path through that block.

---

### Q3. What is a combinational loop and why is it dangerous?

**Answer:**

A combinational loop is a path through purely combinational logic that feeds back to its own input with no register in between.

```verilog
// DANGEROUS: combinational loop
module comb_loop (
    input  a,
    output b
);
    // b depends on a and b itself — a loop
    assign b = a & b;  // b feeds back through an AND gate

    // In simulation: this is an oscillation hazard. b will settle
    // to 0 (AND absorbs 0) or oscillate (if b=1 and a=1).
    // In synthesis: tool may solve it wrong or flag as a warning/error.
endmodule

// Another common loop (in always blocks):
module comb_loop_always (
    input  sel, a,
    output reg z
);
    always @(*) begin
        if (sel)
            z = z & a;  // z depends on itself — latch AND loop combined
    end
endmodule

// DETECTION: synthesis tools report "combinational loop" or "circular logic"
// Static timing analysis flags zero-cycle paths (infinite frequency).

// CORRECT: break the loop with a register
module loop_broken (
    input  clk, sel, a,
    output reg z
);
    always @(posedge clk) begin
        if (sel) z <= z & a;  // z is registered — loop broken
    end
endmodule
```

**Why dangerous:**
1. Simulation: non-deterministic — result depends on simulator event scheduling.
2. Synthesis: tools may fail or produce incorrect logic.
3. Timing: static timing analysis cannot constrain a zero-delay loop — timing sign-off is impossible.

---

### Q4. What is resource sharing in synthesis and when should you use it?

**Answer:**

Resource sharing is a synthesis optimisation where one hardware resource (e.g., an adder) is shared across multiple operations that cannot occur simultaneously.

```verilog
// WITHOUT resource sharing: two adders synthesised
module no_share (
    input  [7:0] a, b, c, d,
    input        sel,
    output reg [8:0] result
);
    always @(*) begin
        if (sel) result = a + b;  // adder 1
        else     result = c + d;  // adder 2 — separate hardware
    end
endmodule

// WITH resource sharing: ONE adder, mux before it
// Synthesis will typically produce this for the code above — they're equivalent.
// Explicitly coded:
module with_share (
    input  [7:0] a, b, c, d,
    input        sel,
    output [8:0] result
);
    wire [7:0] op1 = sel ? a : c;
    wire [7:0] op2 = sel ? b : d;
    assign result  = op1 + op2;  // one adder, muxed inputs
endmodule

// Manual resource sharing is important when:
// 1. Synthesis tool misses the opportunity (complex conditions)
// 2. Time-multiplexed datapaths (one adder used in multiple pipeline stages)
// 3. Area is critical

// Resource sharing COSTS:
// - Adds mux before the shared resource (extra LUTs, slightly more delay)
// - Reduces parallelism — operations must be serialised
// Generally: use sharing when area is the constraint, avoid when speed is the constraint.
```

---

### Q5. What is pipelining and how does it improve clock frequency?

**Answer:**

Pipelining inserts registers in the middle of a long combinational path, breaking it into shorter stages. Each stage has less combinational delay, allowing a higher clock frequency at the cost of increased latency.

```verilog
// UNPIPELINED: long combinational path
// Critical path = delay(mult) + delay(add) + delay(shift)
// If each is 5 ns, critical path = 15 ns -> max frequency = 67 MHz
module unpipelined #(parameter W = 16) (
    input         clk,
    input  [W-1:0] a, b, c,
    output [W-1:0] result
);
    assign result = (a * b + c) >> 2;  // one long combinational path
endmodule

// PIPELINED: 3-stage pipeline
// Critical path = max(delay(mult), delay(add), delay(shift)) = 5 ns
// Max frequency = 200 MHz — 3x improvement in throughput
// Latency = 3 clock cycles
module pipelined #(parameter W = 16) (
    input         clk, rst_n,
    input  [W-1:0] a, b, c,
    output reg [W-1:0] result
);
    reg [2*W-1:0] stage1_mult;  // after multiply
    reg [2*W-1:0] stage2_sum;   // after add
    reg [W-1:0]   stage2_c;     // carry c through pipeline

    // Stage 1: multiply
    always @(posedge clk) begin
        stage1_mult <= a * b;
        stage2_c    <= c;       // forward c alongside the multiply result
    end

    // Stage 2: add
    always @(posedge clk) begin
        stage2_sum <= stage1_mult + {16'b0, stage2_c};
    end

    // Stage 3: shift
    always @(posedge clk) begin
        result <= stage2_sum[W+1:2];  // right shift by 2 (divide by 4)
    end
endmodule
```

---

## Intermediate

### Q6. How does synthesis handle blocking vs nonblocking assignments?

**Answer:**

```verilog
// SEQUENTIAL LOGIC (posedge clk block):
// CORRECT: nonblocking assignments => each statement uses CURRENT values for RHS
// Synthesis maps each <= to a D flip-flop where D is the RHS expression
always @(posedge clk) begin
    a <= b;   // FF: a.D = b (registered transfer: a gets b's current value)
    b <= c;   // FF: b.D = c (b gets c, NOT the new a)
    // Result: a and b shift in parallel — correct shift register behaviour
end

// INCORRECT: blocking assignments in sequential block
// Synthesis tool WILL produce a warning and may produce unexpected netlist
always @(posedge clk) begin
    a = b;    // a immediately becomes b
    b = c;    // b becomes c; synthesis sees: b.D = c, a.D = old_b? Tool-specific!
    // Simulation: a=old_b, b=c (sequential update)
    // Synthesis: may produce a=c, b=c (tool collapses the intermediate)
    // MISMATCH between simulation and synthesis!
end

// COMBINATIONAL LOGIC (always @(*)):
// Blocking assignments are correct — order matters for readability but not result
// because synthesis collapses the logic into concurrent equations
always @(*) begin
    temp = a & b;    // blocking: temp computed first
    result = temp | c;  // then result uses temp — this IS synthesisable correctly
    // Both lines become: result = (a & b) | c — one combinational expression
end
```

---

### Q7. What is the synthesis implication of an incomplete sensitivity list?

**Answer:**

```verilog
// In simulation: an always block only re-evaluates when a signal
// in its sensitivity list changes.
// In synthesis: the sensitivity list is IGNORED — tools always infer
// combinational logic from all signals read in the block.
// This creates a SIMULATION vs SYNTHESIS MISMATCH.

module sensitivity_mismatch (
    input  a, b, c,
    output reg z
);
    // MISSING b in sensitivity list
    always @(a or c) begin  // WRONG: should be @(a or b or c) or @(*)
        z = a & b & c;
    end
    // Simulation: z only updates when a or c changes.
    //             If b changes alone, z is stale.
    // Synthesis:  logic = a & b & c — always correct.
    // If the pre-synthesis simulation is used to verify functionality,
    // it will give DIFFERENT results from the gate-level simulation.
endmodule

// SOLUTION: Always use @(*) (Verilog-2001) for combinational blocks.
// @(*) automatically includes all signals read by the block.
module correct_sensitivity (
    input  a, b, c,
    output reg z
);
    always @(*) begin
        z = a & b & c;  // correct: z updates whenever a, b, or c changes
    end
endmodule
```

---

### Q8. How do you code for area reduction in synthesis?

**Answer:**

```verilog
// TECHNIQUE 1: Avoid wide multipliers — split into smaller operations
// Wide: 32x32 multiplier is expensive in area (thousands of LUTs or DSPs)
// Better: if operands are small, declare them as small types
module narrow_mult (
    input  [7:0] a, b,   // 8-bit inputs — tool will use 8x8 multiplier
    output [15:0] result
);
    assign result = a * b;
endmodule

// TECHNIQUE 2: Factor logic — share subexpressions
// BAD: two separate comparisons with shared logic
module no_factor (
    input  [7:0] a, b, c,
    output reg   out1, out2
);
    always @(*) begin
        out1 = (a > b) && (b > c);
        out2 = (a > b) && (a > c);
        // (a > b) computed TWICE — wastes area
    end
endmodule

// GOOD: share the common comparison
module factored (
    input  [7:0] a, b, c,
    output reg   out1, out2
);
    wire ab_gt = (a > b);
    always @(*) begin
        out1 = ab_gt && (b > c);
        out2 = ab_gt && (a > c);
        // (a > b) computed ONCE — synthesis may do this automatically,
        // but explicit coding ensures it.
    end
endmodule

// TECHNIQUE 3: One-hot FSM encoding on FPGA (fewer decode LUTs)
// TECHNIQUE 4: Binary encoding on ASIC (fewer flip-flops)
// TECHNIQUE 5: Avoid unnecessary signal replication (every bit of a bus
//              that doesn't change should be tied off)
// TECHNIQUE 6: Use constants to enable constant propagation
//              (e.g., tie unused mux inputs to a fixed value)
```

---

### Q9. How do you code for speed (minimum critical path delay)?

**Answer:**

```verilog
// TECHNIQUE 1: Restructure logic to reduce depth
// BAD: 4-input AND as a chain — depth=3 gate delays
module chain_and (
    input  a, b, c, d,
    output z
);
    wire ab = a & b;
    wire abc = ab & c;
    assign z = abc & d;  // critical path: 3 AND gates deep
endmodule

// GOOD: balanced tree — depth=2 gate delays
module tree_and (
    input  a, b, c, d,
    output z
);
    wire ab = a & b;
    wire cd = c & d;
    assign z = ab & cd;  // critical path: 2 AND gates deep
endmodule

// TECHNIQUE 2: Retiming (manual or tool-driven)
// Move registers across combinational logic to balance stage delays
// Tools like Design Compiler and Quartus do this automatically with retiming enabled.

// TECHNIQUE 3: Pre-computation / look-ahead
// Compute results for all possible future inputs now, select later
// Example: carry look-ahead adder vs ripple carry

// TECHNIQUE 4: Avoid hold-time creating muxes on clock paths
// Do NOT gate the clock signal in RTL — use clock enables instead:
// BAD:  always @(posedge (clk & en))  // gated clock — NOT synthesisable safely
// GOOD: always @(posedge clk) if (en) ...  // clock enable

// TECHNIQUE 5: Register placement
// All paths from FF output to FF input should be <1 clock period.
// Very long combinational paths -> pipeline.

// TECHNIQUE 6: Avoid cascaded muxes
// Replace N cascaded 2:1 muxes with one N:1 priority mux (tool usually does this)
module cascaded_mux (input a, b, c, s1, s2, output reg z);
    reg temp;
    always @(*) begin
        temp = s1 ? a : b;
        z    = s2 ? temp : c;  // cascaded: 2-level mux delay
    end
endmodule
// Better: express as one-hot select
module direct_mux (input a, b, c, s1, s2, output reg z);
    always @(*) begin
        if      (s2)       z = c;       // priority: s2 first
        else if (s1)       z = a;
        else               z = b;
        // Synthesis produces a balanced 3:1 mux
    end
endmodule
```

---

### Q10. What are timing exceptions and when do you use them?

**Answer:**

Timing exceptions tell the static timing analysis (STA) tool to relax or ignore constraints for specific paths. They are specified in SDC (Synopsys Design Constraints) format.

```tcl
# set_false_path: tell STA to ignore this path entirely.
# Used for: asynchronous reset signals, test mode paths, CDC paths (after CDC analysis),
#           and paths between unrelated clock domains.
set_false_path -from [get_ports async_rst_n]
set_false_path -from [get_clocks clk_a] -to [get_clocks clk_b]

# set_multicycle_path: allow more than one clock cycle for a path.
# Used for: slow-changing control signals, paths you know will never
#           be in the critical path due to logic structure.
# Example: allow 2 clock cycles for paths between certain FFs
set_multicycle_path 2 -setup -from [get_cells u_slow_path/*] -to [get_cells u_dest/*]
set_multicycle_path 1 -hold  -from [get_cells u_slow_path/*] -to [get_cells u_dest/*]
# Note: you must also adjust the hold check when using multicycle paths.

# set_max_delay: override the period-based constraint for specific paths.
# Tighter than the clock period constraint.
set_max_delay 3.0 -from [get_cells u_ff_a] -to [get_cells u_ff_b]

# DANGER ZONES:
# 1. set_false_path on paths that ARE timing critical — masking real violations.
# 2. set_multicycle_path without the matching hold adjustment — hold violations.
# 3. Applying exceptions too broadly — may hide legitimate failures.
```

---

## Advanced

### Q11. Explain synthesis-simulation mismatch and its most common causes.

**Answer:**

A synthesis-simulation mismatch means the pre-synthesis RTL simulation gives different results from the post-synthesis gate-level simulation (or from the real hardware).

**Cause 1: Incomplete sensitivity list (covered in Q7)**

**Cause 2: Blocking assignments in sequential blocks**

```verilog
// RTL simulation: sequential; synthesis: may collapse to combinational
always @(posedge clk) begin
    a = b;  // blocking — simulation sees a=b, THEN b=c
    b = c;
end
// Simulation result: a = old_b, b = c
// Synthesis result: depends on tool — may produce a = c (wrong!)
```

**Cause 3: Initial block values not preserved in synthesis**

```verilog
module init_mismatch (output reg q);
    initial q = 1'b1;  // simulation: q starts at 1
    // Synthesis: most tools ignore initial values for flip-flops
    // (exception: FPGA with configuration initialisation)
    // In ASIC, flip-flops start at x after power-on.
endmodule
```

**Cause 4: X-optimism in simulation**

```verilog
// Synthesis: treats X as don't care — may produce 0 or 1
// Simulation: X propagates exactly according to 4-state logic
// An if (x_signal) will NOT choose a branch in simulation,
// but synthesis produces a fixed outcome.
```

**Cause 5: Use of non-synthesisable system tasks in always blocks**

```verilog
always @(*) begin
    if ($time > 100) z = 1;  // $time is non-synth — synthesis ignores it
    else             z = 0;
    // Synthesis: z = 0 (the else branch, since $time is unknown/optimised away)
    // Simulation: z = 1 after time 100
end
```

**Cause 6: generate with constant conditions that simplify differently**

---

### Q12. What is glitch power and how does RTL coding style affect it?

**Answer:**

Glitches are spurious transitions in combinational logic caused by different propagation delays through different paths to the same gate. Each transition consumes dynamic power (CV²f switching activity).

```verilog
// HIGH GLITCH RISK: ripple adder — each carry addition causes intermediate
// values to ripple through, producing N spurious transitions per addition.
// A[0] changes -> carry[0] -> carry[1] -> ... -> carry[N-1]
// All intermediate carry bits glitch before settling.

// LOW GLITCH RISK: pipeline registers stop glitch propagation
// Glitches in stage N cannot propagate to stage N+1 across a register.

// CODING TECHNIQUES TO REDUCE GLITCH POWER:
// 1. Register module outputs — prevent downstream combinational clouds from seeing glitches
// 2. Operand isolation: gate data paths when not needed
//    always @(posedge clk) if (en) result <= a * b;
//    -- when en=0, the multiplier inputs don't change => no switching activity
// 3. Gray-code counters for thermometer-decoded controls
// 4. Balanced logic trees (equal delay paths reduce simultaneous transitions)

// OPERAND ISOLATION EXAMPLE:
module operand_isolation (
    input         clk, en,
    input  [15:0] a, b,
    output reg [31:0] result
);
    // With isolation: when en=0, the multiplier sees stable zero inputs
    wire [15:0] a_gated = en ? a : 16'b0;
    wire [15:0] b_gated = en ? b : 16'b0;

    always @(posedge clk) begin
        result <= a_gated * b_gated;
    end
endmodule
```

---

### Q13. What does `full_case` do exactly, and when is it genuinely safe to use?

**Answer:**

```verilog
// full_case tells the synthesis tool that all combinations of the case
// expression are covered by the case items, even if they are not all
// enumerated. The tool can then optimise as if uncovered combinations
// are don't-care, often reducing area.

// UNSAFE use: lying about coverage
module unsafe_full_case (
    input  [1:0] sel,
    input  [3:0] a, b, c,
    output reg [3:0] z
);
    // synthesis full_case
    always @(*) begin
        case (sel)
            2'b00: z = a;
            2'b01: z = b;
            2'b10: z = c;
            // 2'b11 not covered. If sel=2'b11 occurs, simulation has
            // no assignment for z (latch behaviour), but synthesis removed the latch.
            // MISMATCH! Dangerous.
        endcase
    end
endmodule

// SAFE use: the case expression GENUINELY cannot reach uncovered values
// because of upstream logic guarantees (which the simulator may not know)
module safe_full_case (
    input  [2:0] one_hot,  // guaranteed one-hot — only 3'b001, 3'b010, 3'b100 possible
    input  [3:0] a, b, c,
    output reg [3:0] z
);
    // synthesis full_case
    always @(*) begin
        case (one_hot)
            3'b001: z = a;
            3'b010: z = b;
            3'b100: z = c;
            // Other combinations (e.g., 3'b011) can't occur by system design.
            // full_case tells synthesis this, reducing area vs adding a default.
        endcase
    end
    // Even here, the PREFERRED approach is to add:
    //   default: z = 4'bx;  // x propagation in simulation helps catch illegal states
endmodule

// BEST PRACTICE: Always prefer explicit default over full_case pragma.
// Use full_case ONLY when you understand exactly what the tool will do,
// and you have verified there is no simulation-synthesis mismatch.
```

---

### Q14. How do you estimate the critical path of a design before synthesis?

**Answer:**

Before synthesis, you can estimate critical path length by counting gate stages (logic levels) between registers.

```verilog
// Example: estimate for a 32-bit ripple carry adder
// Each full adder: 1 XOR for sum, 1 AND + 1 OR for carry
// Carry ripple: 32 stages of 2 gates each = 64 gate delays
// At 1 gate = 0.05 ns (aggressive 7nm): 64 * 0.05 = 3.2 ns -> ~312 MHz max
// At 1 gate = 0.1 ns (28nm): 64 * 0.1 = 6.4 ns -> ~156 MHz max

// Rule of thumb for FPGAs (Xilinx Ultrascale+):
// - Each 6-input LUT adds ~0.1 ns
// - Each routing hop adds ~0.05-0.2 ns
// - A path through 8 LUTs and routing: ~2-4 ns → 250-500 MHz

// ESTIMATING FROM RTL:
// 1. Identify the longest combinational chain from any FF output to any FF input.
// 2. Count the logic levels (operations) — each arithmetic op may be multiple LUT levels.
// 3. Add estimated routing delay (typically 30-50% of total in FPGAs).

// TOOLS: many synthesis tools can report estimated timing before routing:
//   Vivado: report_timing_summary (after synth)
//   Quartus: TimeQuest Timing Analyzer
//   Synopsys: report_timing

// DESIGN GUIDELINE: target 70-80% of the clock period for combinational delay,
// leaving margin for routing and process variation.
```

---

### Q15. How does synthesis handle constants and what is constant propagation?

**Answer:**

```verilog
// Constant propagation: if a signal is tied to a constant, the synthesis
// tool traces the constant through all logic that uses it and simplifies.

module const_propagation #(
    parameter MODE = 1
) (
    input  [7:0] a, b,
    output [8:0] result
);
    // When MODE=0: result = a + b (adder synthesised)
    // When MODE=1: result = a + 1 (increment — adder with constant input)
    //              synthesis uses half-adder chain (smaller than full adder)
    // When MODE=2: result = a (b dropped entirely — no hardware)
    always @(*) begin
        case (MODE)
            0: result = a + b;
            1: result = a + 8'd1;
            2: result = a;
        endcase
    end
    // Synthesis evaluates MODE at elaboration and removes dead code.
    // For MODE=1: the constant 1 propagates into the adder,
    // simplifying it to an increment circuit.
endmodule

// Tie-off constants:
// 1'b0 on an input: the gate connected to that input is simplified or removed
// 1'b1 on an AND input: that input is irrelevant — optimised out
// assign unused_output = 1'b0; — prevents optimisation from removing the port

// Synthesis also performs:
// - Dead code elimination: code never reached is removed
// - Boolean minimisation: Karnaugh map / BDD reduction
// - Technology mapping: maps gate-level primitives to target library cells
```

---

### Q16. What is retiming and when does it help?

**Answer:**

Retiming is a synthesis optimisation that moves registers (flip-flops) across combinational logic to balance stage delays without changing functionality.

```verilog
// BEFORE retiming:
//                          ___________
// FF_a --|--long_comb_A--|  FF_b  |--short_comb_B--| FF_c
//        |   (8 ns)      |________|   (2 ns)
//
// Critical path = 8 ns (stage A) -> max clock = 125 MHz
// Stage B is only 2 ns — underutilised.

// AFTER retiming (tool moves FF_b earlier):
//                    _____                  _____
// FF_a --|--4ns--|  FF_b'|--4ns+2ns--|  FF_c
//        |       |_______|           |
// Critical path = 6 ns -> max clock = 167 MHz

// Enabling retiming:
// Synopsys DC: compile -retime
// Quartus: Assignment -> Settings -> Fitter -> Physical Synthesis

// CODING FOR RETIMING:
// Retiming works best when combinational logic is expressed as one long chain
// without intermediate registers you manually placed.
// The tool then partitions it optimally.

// LIMITATIONS:
// 1. Retiming cannot move registers across module boundaries (usually)
// 2. Retiming cannot move registers that have reset values the tool cannot replicate
// 3. Retiming changes latency — simulation of the exact pipeline stage may differ
// 4. Cannot retime through RAMs or black-box macros
```

---

### Q17. How do you avoid accidental tristate (high-Z) inference in synthesis?

**Answer:**

```verilog
// Tristate buffers (output Z) are inferred when a signal is conditionally
// driven and sometimes left undriven. Most internal FPGA/ASIC signals
// do NOT support tristate — the synthesis tool will either error or
// replace with a mux (which may not be what you want).

// ACCIDENTAL TRISTATE: reg not driven in all conditions
module accidental_tristate (
    input  en,
    input  [7:0] data,
    output reg [7:0] out
);
    always @(*) begin
        if (en) out = data;
        // out not driven when en=0 — latch or tristate depending on tool
    end
endmodule

// INTENTIONAL TRISTATE (IO pads only):
// Only safe on actual bidirectional ports connected to IO pins
module io_tristate (
    input         oe,   // output enable
    input  [7:0]  dout,
    output [7:0]  dout_pad,  // to IO pin
    input  [7:0]  din_pad    // from IO pin
);
    assign dout_pad = oe ? dout : 8'hzz;  // tristate buffer — valid for IO only

    // Internal signals must NEVER be left undriven:
    // assign internal_wire = oe ? data : 8'hzz;  // BAD — not synthesisable internally
endmodule

// RULE: Only use 'z' (high impedance) on signals that connect directly
// to bi-directional IO pads. Never use 'z' on internal nets.
// For internal muxing, use conditional operators or case statements.
```

---

### Q18. What is the synthesis impact of using `always @(*)` vs explicit sensitivity lists?

**Answer:**

```verilog
// always @(*): Verilog-2001 shorthand for "all signals read by this block"
// The synthesis result is IDENTICAL to an explicit full sensitivity list.
// Always prefer @(*) to avoid incomplete sensitivity list bugs.

// These three are synthesis-equivalent:
always @(*) begin z = a & b & c; end

always @(a or b or c) begin z = a & b & c; end  // old style

always @(a, b, c) begin z = a & b & c; end  // comma syntax (Verilog-2001)

// KEY POINT for synthesis:
// The sensitivity list has ZERO effect on synthesised hardware.
// Synthesis derives combinational or sequential logic entirely from the
// BODY of the always block, not from the sensitivity list.
// Sensitivity lists only affect simulation scheduling.

// Therefore: an incomplete sensitivity list causes ONLY a simulation problem,
// not a synthesis problem. But the simulation-synthesis mismatch it creates
// is a serious bug — the pre-synthesis simulation is your primary verification vehicle.
```

---

### Q19. How do you code a one-hot FSM to be safe against the "all-zero" illegal state?

**Answer:**

```verilog
// In one-hot encoding, exactly one bit should be high. If all bits are 0
// (e.g., after power-on without reset, or due to a SEU/soft error),
// the FSM is stuck with no state active.

module safe_one_hot_fsm (
    input  clk, rst_n, go,
    output active
);
    localparam [2:0]
        S_IDLE  = 3'b001,
        S_RUN   = 3'b010,
        S_DONE  = 3'b100;

    reg [2:0] state;

    // Detect illegal state: popcount != 1
    // Use OR reduction: if no bits set, or more than one bit set, recover.
    wire no_state    = ~|state;        // all zeros
    wire multi_state = state[0] & state[1] | state[0] & state[2] | state[1] & state[2];
    wire illegal     = no_state | multi_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n || illegal) begin
            state <= S_IDLE;
        end else begin
            case (1'b1)
                state[0]: state <= go ? S_RUN  : S_IDLE;
                state[1]: state <= S_DONE;
                state[2]: state <= S_IDLE;
                default:  state <= S_IDLE;
            endcase
        end
    end

    assign active = state[1];
endmodule
```

---

### Q20. What synthesis constraints would you set for a 500 MHz design on a 7nm ASIC?

**Answer:**

```tcl
# 1. Clock definition: 500 MHz = 2 ns period
create_clock -name clk -period 2.0 [get_ports clk]

# 2. Clock uncertainty: accounts for clock jitter and skew
# At 500 MHz, target 50 ps jitter (2.5% of period)
set_clock_uncertainty 0.05 [get_clocks clk]

# 3. Clock transition time (slew): realistic rise/fall time
set_clock_transition 0.02 [get_clocks clk]  # 20 ps

# 4. Input delays: how much of the clock period is consumed by upstream FF + routing
set_input_delay -clock clk -max 0.3 [all_inputs]   # 300 ps max (leaves 1.7 ns)
set_input_delay -clock clk -min 0.0 [all_inputs]   # 0 ps min (hold check)

# 5. Output delays: how much is needed by downstream logic
set_output_delay -clock clk -max 0.3 [all_outputs]
set_output_delay -clock clk -min 0.0 [all_outputs]

# 6. Operating conditions: worst case for setup, best case for hold
set_operating_conditions worst   # for setup timing
# (Hold timing uses best-case conditions separately)

# 7. Driving cell: realistic driver strength for input ports
set_driving_cell -lib_cell BUFX4 -pin Z [all_inputs]

# 8. Load: realistic capacitive load on outputs
set_load 0.05 [all_outputs]  # 50 fF typical for 7nm

# 9. False paths: clock domain crossings, async resets
set_false_path -from [get_ports rst_n]
set_false_path -from [get_clocks clk_a] -to [get_clocks clk_b]

# 10. Area constraint (optional)
set_max_area 0  # minimize area (0 = unconstrained; positive = budget in um^2)
```
