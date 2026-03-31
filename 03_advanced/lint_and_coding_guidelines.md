# Verilog Lint and Coding Guidelines — Interview Preparation

## Topics Covered
Common lint rules and their rationale, naming conventions (Cummings/industry style), avoiding latches, sensitivity list best practices, signed arithmetic pitfalls, module portability guidelines, CDC lint rules, and design review checklists.

---

## Fundamentals

### Q1. What is a lint tool and what class of bugs does it catch?

**Answer:**

A lint tool performs static analysis on HDL source code without simulating it. It catches coding style violations, structural issues, and patterns known to cause synthesis-simulation mismatches, functional bugs, or poor synthesis results.

**Categories of lint checks:**

| Category | Example Violations |
|---|---|
| Synthesis-simulation mismatch | Incomplete sensitivity lists, blocking in sequential blocks |
| Latch inference | Missing else/default in combinational always blocks |
| CDC violations | Unsynchronised crossings, reconvergence, missing ASYNC_REG |
| Width mismatches | 8-bit assigned to 4-bit without truncation marker |
| Unconnected ports | Module port left unconnected in instantiation |
| Multiple drivers | Same net driven from two places |
| Constant outputs | Port driven by a constant — likely a bug |
| Unintentional blocking | `=` in `@(posedge clk)` blocks |
| `X` sources | Signals that are never assigned (undriven reg) |

```verilog
// Example of multiple lint violations in one block:
module lint_violations (
    input  a, b, c, sel,
    output reg q
);
    // VIOLATION 1: missing 'else' — latch inferred
    // VIOLATION 2: incomplete sensitivity list (if @(a) only, b missing)
    always @(a) begin       // should be @(*)
        if (sel) q = a & b; // q not assigned when sel=0
    end
endmodule

// Clean version:
module lint_clean (
    input  a, b, sel,
    output reg q
);
    always @(*) begin
        q = 1'b0;           // default covers all paths
        if (sel) q = a & b;
    end
endmodule
```

Common lint tools: Synopsys SpyGlass, Mentor HDL Designer/QUESTA Lint, Cadence HAL, Aldec ALINT, Verilator (open source).

---

### Q2. What are industry-standard naming conventions for Verilog signals?

**Answer:**

There is no universal standard, but the following conventions are widely used and align with Cummings' style guides:

```verilog
// ==========================================================
// SIGNAL NAMING CONVENTIONS
// ==========================================================

module naming_demo (
    // Ports: lowercase with underscores (snake_case)
    input              clk,          // clock: always 'clk' or 'clk_name'
    input              rst_n,        // active-low reset: suffix '_n'
    input              data_valid,   // descriptive, active-high (no suffix)
    input              fifo_empty_n, // active-low: suffix '_n'
    output             tx_ready,
    output reg [7:0]   data_out
);
    // Internal signals
    wire        data_int;       // internal wire: descriptive
    reg  [15:0] count;          // register: descriptive noun

    // Constants/parameters: UPPER_CASE
    parameter  DATA_WIDTH = 8;
    localparam MAX_COUNT  = 255;
    localparam STATE_IDLE = 2'd0;

    // Generate loop variables: genvar with short name
    genvar i;

    // Temporary/intermediate: prefix 'tmp_' or 'int_'
    wire tmp_carry;
    reg  int_state;

    // Module instances: prefix 'u_' (unit) + descriptive name
    // u_fifo, u_alu, u_top_ctrl

    // Always block descriptions: named with the register they drive
    // (no standard for this, but common practice)

    // State machine states: ALL_CAPS or S_NAME prefix
    localparam [1:0]
        S_IDLE  = 2'd0,
        S_RUN   = 2'd1,
        S_DONE  = 2'd2;

endmodule

// SIGNAL SUFFIXES:
// _n : active-low signal (rst_n, cs_n, wr_en_n)
// _r : registered version of a signal (data_r is data registered one cycle)
// _q : flip-flop output (standard in text books)
// _d : flip-flop input (combinational — next value)
// _p : positive edge triggered
// _z : tri-state / high-impedance capable signal

// FILE NAMING:
// One module per file (with rare exceptions for very small helper modules)
// File name matches top-level module name: alu.v contains module alu
// Testbench: tb_alu.v or alu_tb.v
```

---

### Q3. What are Cummings' key rules for FSM coding in Verilog?

**Answer:**

Clifford Cummings (Sunburst Design) is the authority on Verilog FSM best practices. His key rules:

```verilog
// RULE 1: Use three always blocks — state register, next-state, output.
// (Covered in FSM section — not repeated here in full.)

// RULE 2: Assign default values before case in combinational blocks.
// This prevents latch inference for all outputs.
always @(*) begin
    next_state = IDLE;     // default
    output_a   = 1'b0;    // default
    output_b   = 1'b0;    // default
    case (state)
        IDLE:  if (go) next_state = RUN;
        RUN: begin
            output_a   = 1'b1;
            next_state = DONE;
        end
        DONE: begin
            output_b   = 1'b1;
            next_state = IDLE;
        end
        // No latch — all outputs have defaults above
    endcase
end

// RULE 3: Always include a default case item.
// The default catches illegal states and enables safe recovery.
case (state)
    S0: ...;
    S1: ...;
    default: next_state = S0;  // safe recovery
endcase

// RULE 4: Use symbolic state names, never numeric literals.
// Good:  state <= S_IDLE;
// Bad:   state <= 2'd0;

// RULE 5: Use nonblocking assignments (<=) in sequential always blocks.
// Never mix blocking and nonblocking in the same always block.

// RULE 6: For Moore FSMs, the output block should be combinational and
// derived only from state (not inputs). If inputs are involved, it's Mealy.

// RULE 7: Registered outputs are preferred for clean, glitch-free FSM outputs.
// Compute next-state output and register it.
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) busy <= 1'b0;
    else        busy <= (next_state == S_RUN);  // registered, zero latency trick
end
```

---

### Q4. What are the most dangerous sensitivity list errors?

**Answer:**

```verilog
// ERROR 1: Missing signal in sensitivity list (synthesis-sim mismatch)
module missing_signal (
    input a, b, c,
    output reg z
);
    always @(a or b) begin  // c is missing!
        z = a & b & c;      // z won't update when only c changes in simulation
        // Synthesis: z = a & b & c (correct — sensitivity list ignored)
        // Simulation: z stale when only c changes
        // MISMATCH!
    end
endmodule

// ERROR 2: Extra signal in combinational block
// Not dangerous in itself, but causes unnecessary re-evaluation in simulation.
// Lint tools flag it.
always @(a or b or c or d) begin  // d not used — extra
    z = a & b & c;
end

// ERROR 3: Signal in sensitivity list for sequential block
// If you put a data signal in the sensitivity list of a sequential block,
// it may behave like a latch or cause unexpected simulation behaviour.
always @(posedge clk or en) begin  // 'en' should NOT be here for sequential logic
    if (en) q <= d;
end
// This creates an asynchronous load when en changes — probably not intended.

// ERROR 4: Correct for sequential (event driven) but wrong style:
always @(posedge clk or negedge rst_n) begin  // CORRECT for async reset
    if (!rst_n) q <= 1'b0;
    else        q <= d;
end

// SOLUTION: Use @(*) for all combinational always blocks, period.
always @(*) begin
    z = a & b & c;  // correct: re-evaluates on any input change
end
```

---

### Q5. What are the rules for avoiding latches in combinational logic?

**Answer:**

```verilog
// A latch is inferred when a reg in a combinational always block
// is not assigned in all possible execution paths.

// RULE 1: Default assignment before any conditional logic
module no_latch_rule1 (
    input [1:0] sel,
    input [7:0] a, b, c,
    output reg [7:0] z
);
    always @(*) begin
        z = 8'b0;           // RULE 1: default at top of block
        case (sel)
            2'b00: z = a;
            2'b01: z = b;
            2'b10: z = c;
            // 2'b11: z stays 8'b0 from default — no latch
        endcase
    end
endmodule

// RULE 2: Every if must have an else (or default assignment before the if)
module no_latch_rule2 (
    input en, a,
    output reg z
);
    always @(*) begin
        if (en) z = a;
        else    z = 1'b0;  // RULE 2: explicit else
    end
endmodule

// RULE 3: Assign ALL outputs declared in the block in ALL paths
module no_latch_rule3 (
    input en, a, b,
    output reg z1, z2   // both outputs must be assigned everywhere
);
    always @(*) begin
        z1 = 1'b0;  // default for z1
        z2 = 1'b0;  // default for z2
        if (en) begin
            z1 = a;  // z1 overridden
            z2 = b;  // z2 overridden
        end
    end
endmodule

// DELIBERATE LATCH (rare but legitimate):
// Sometimes a latch IS the desired behaviour (e.g., sample-and-hold in analog systems).
// Document explicitly with a comment and lint waiver.
// (* synthesis_off *) — or use lint waiver directives
module intentional_latch (
    input clk, d,
    output reg q
);
    // lint_off LATCH: Intentional transparent latch for address decoding
    always @(clk or d) begin
        if (clk) q = d;  // transparent when clk=1, latches when clk=0
    end
endmodule
```

---

## Intermediate

### Q6. What are the most common signed arithmetic pitfalls in Verilog?

**Answer:**

```verilog
module signed_pitfalls;
    reg signed   [7:0] a, b;
    reg unsigned [7:0] c;
    reg signed   [8:0] result;

    initial begin
        a = -8'sd10;  // -10 in two's complement: 8'b1111_0110
        b =  8'sd5;   //  +5

        // PITFALL 1: Mixing signed and unsigned in an expression
        // If ANY operand is unsigned, ALL operands are treated as unsigned.
        c = 8'd10;
        result = a + c;  // c is unsigned — Verilog treats this as UNSIGNED addition!
        // a is treated as unsigned: 246 + 10 = 256 = 9'b1_0000_0000
        // WRONG if you expected -10 + 10 = 0
        $display("Mixed: %0d (expected 0, got %0d)", result, result);

        // FIX: cast unsigned to signed explicitly
        result = a + $signed(c);  // now both operands are signed
        $display("Fixed: %0d (should be 0)", result);

        // PITFALL 2: Right shift of signed vs unsigned
        a = -8'sd8;  // 8'b1111_1000
        // Arithmetic right shift: MSB is sign-extended
        // In Verilog, >>> on a SIGNED variable does arithmetic shift
        result = a >>> 2;   // -8 / 4 = -2: 9'b1111_1110 -> sign extended
        $display("Arithmetic shift: %0d (expected -2)", result);

        // Logical right shift: zero-filled
        result = ({1'b0, a[7:0]}) >> 2;  // treat as unsigned: 248 >> 2 = 62
        $display("Logical shift: %0d (expected 62)", result);

        // PITFALL 3: Comparison involving negative numbers
        a = -8'sd1;  // 8'b1111_1111 = 255 unsigned
        if (a > 8'sd0)  // BOTH sides are signed — works correctly: -1 > 0 is FALSE
            $display("a > 0: TRUE (wrong!)");
        else
            $display("a > 0: FALSE (correct)");

        if (a > 8'b0)  // right side is UNSIZED, defaults to 32-bit signed
            $display("a > 8'b0: TRUE (wrong! 255 > 0 unsigned comparison)");

        // PITFALL 4: Width extension of signed operands
        // Verilog sign-extends signed values when widening, zero-extends unsigned.
        reg signed [3:0] small = -4'sd1;  // 4'b1111
        reg signed [7:0] wide;
        wide = small;  // sign-extended: 8'b1111_1111 = -1 (correct)
        $display("Sign extended: %0d (expected -1)", $signed(wide));

        reg [3:0] small_u = 4'b1111;  // 15
        wide = small_u;  // zero-extended: 8'b0000_1111 = 15 (correct for unsigned)
        $display("Zero extended: %0d (expected 15)", $signed(wide));
    end
endmodule
```

---

### Q7. What is the danger of using `casex` vs `casez`?

**Answer:**

```verilog
// casex: treats both X and Z as don't-care in BOTH the case expression AND case items.
// casez: treats only Z (and '?') as don't-care.

// THE DANGER OF casex:
// During simulation, if the case expression contains X bits (uninitialized signals,
// unknown bus values), casex will MATCH those X bits against any case item using
// don't-care rules. This masks the X and allows simulation to proceed without error.
// You lose the ability to detect uninitialized signals via X propagation.

module casex_danger (
    input [3:0] state,  // if state is x during power-on...
    output reg  out
);
    // synthesis full_case
    always @(*) begin
        casex (state)
            4'b0???:  out = 1'b0;  // matches state=4'bx??? silently!
            4'b1???:  out = 1'b1;
            default:  out = 1'b0;
        endcase
    end
    // If state is uninitialized (x), casex silently picks 4'b0??? match.
    // You won't know your signal is uninitialised — a bug is hidden.
endmodule

// casez is safer: X bits do NOT count as don't-care.
// An X in state will NOT match a '?' — you see X propagate.
module casez_safe (
    input [3:0] state,
    output reg  out
);
    always @(*) begin
        casez (state)
            4'b0???: out = 1'b0;  // only matches Z (don't-care), not X
            4'b1???: out = 1'b1;
            default: out = 1'b0;
        endcase
    end
    // If state contains X bits, the casez won't silently ignore them.
endmodule

// RULE: Never use casex in production RTL. Use casez with '?' for don't-cares.
// Prefer explicit case where possible (no wildcards) with a default branch.
```

---

### Q8. What width mismatch issues does lint detect and why do they matter?

**Answer:**

```verilog
module width_mismatch_examples;
    reg [7:0]  a;
    reg [3:0]  b;
    reg [8:0]  result;

    always @(*) begin
        // ISSUE 1: Implicit truncation
        b = a;  // Lint warning: a[7:4] silently discarded
        // This may be intentional (take lower nibble), but lint flags it.
        // FIX: b = a[3:0];  -- explicit, self-documenting

        // ISSUE 2: Implicit zero-extension
        result = b + 1'b1;  // b is 4-bit, 1'b1 is 1-bit, result is 9-bit
        // Verilog extends to the widest operand WITHIN the expression,
        // then assigns to result. Here: max(4,1) = 4-bit addition, then extended to 9.
        // Can overflow! 4'b1111 + 1 = 4'b0000 (overflows) -> 9'b0 (not 9'd16!)
        // FIX: result = {1'b0, b} + 9'd1;  // explicit width management

        // ISSUE 3: Carry loss in addition
        a = 8'hFF;
        b = 4'hF;
        // This loses the carry:
        result[7:0] = a + {4'b0, b};  // 255 + 15 = 270 -- overflows 8 bits to 14!
        // FIX: result = {1'b0, a} + {5'b0, b};  // 9-bit addition

        // ISSUE 4: Comparison width
        if (a == b) ;  // Different widths: b is zero-extended to 8 bits for comparison
        // Lint flags this: intent unclear. Is b being zero-extended intentionally?
        // FIX: if (a == {4'b0, b}) ;  // explicit

        // ISSUE 5: Concatenation width must match exactly
        result = {a, b};  // 8+4 = 12 bits assigned to 9-bit result — truncated!
        // Lint flags: LHS width != RHS width
    end
endmodule
```

---

### Q9. What are the key lint rules for clock and reset signals?

**Answer:**

```verilog
// RULE 1: Clock signals must not be used as data signals.
// A clock that fans out to both FF clock pins AND data/control logic is a red flag.
// It may indicate gated clocks implemented with AND gates (glitch risk).
// Lint tools check the clock fanout and flag non-clock uses.

// BAD: clock used as data
module clock_as_data (input clk, d, output reg q);
    always @(posedge clk) begin
        q <= d & clk;  // clk used as data — lint violation
    end
endmodule

// RULE 2: Reset signals should be synchronised.
// An asynchronous reset that de-asserts during the clock's setup window
// can cause metastability. A reset synchroniser is required.

// RULE 3: Do not gate the clock in RTL.
// always @(posedge (clk & en))  — NEVER!
// Use clock enable instead:
always @(posedge clk) if (en) q <= d;

// RULE 4: One active-edge per clock.
// Do not use both posedge and negedge of the same clock in one design.
// always @(posedge clk) q1 <= d;  // OK
// always @(negedge clk) q2 <= d;  // ALSO OK only if separate, well-defined domain
// Mixing posedge and negedge creates a double-data-rate domain — treat like CDC.

// RULE 5: Reset should be the ONLY asynchronous input in an always block.
// BAD:
always @(posedge clk or negedge rst_n or posedge async_load) begin
    if (!rst_n)       q <= 0;
    else if (async_load) q <= d;  // async load — creates additional async path
    else              q <= q;
end
// GOOD: only reset is asynchronous; everything else is synchronous.
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) q <= 0;
    else        q <= d;   // synchronous load
end
```

---

### Q10. What is an "undriven net" lint violation and what causes it?

**Answer:**

```verilog
// An undriven net is a wire that is declared but never driven by any source.
// In simulation it remains X (unknown). In synthesis the tool optimises it away,
// potentially causing mismatch if the net feeds important logic.

module undriven_examples;
    wire a, b, c;
    reg  d;
    wire result;

    // VIOLATION: b is declared but never assigned
    assign a = 1'b1;
    // b never assigned — b is always X in simulation
    assign result = a & b;  // result is always X (because b is X)

    // VIOLATION: d is declared but never written in an always block
    // (d is never the LHS of any assignment)
    assign c = d;  // d remains X from power-on (unless it has an initial value)

    // DETECTION: lint tools report "undriven reg 'd'" and "undriven wire 'b'"
    // Simulator warning: "value of 'b' is 'x' — no driver"
endmodule

// COMMON SOURCES:
// 1. Port left unconnected in module instantiation (.port()) — connects to X
// 2. Unused intermediate signals that were meant to have a driver
// 3. Partial implementations — placeholder ports

// FIXES:
// 1. Connect all ports in instantiation (use .port(1'b0) for unused inputs)
// 2. Remove unused signals
// 3. Add the missing driver

// Verilog-2001: `default_nettype none prevents implicit wire creation
// and forces explicit declaration — any typo in signal names becomes a compile error.
`default_nettype none  // put at top of file; remove at end
```

---

## Advanced

### Q11. What are the key rules around `$signed` and signed ports in synthesis?

**Answer:**

```verilog
// Verilog performs signed arithmetic ONLY when BOTH operands are declared signed.
// A single unsigned operand forces the entire expression to unsigned.

module signed_synthesis;
    // Module with signed ports
    // In Verilog-2001, ports can be declared signed
    module signed_adder (
        input  signed [7:0] a, b,
        output signed [8:0] sum
    );
        assign sum = a + b;  // signed addition — overflow to bit 8 (sign extension)
    endmodule

    // PITFALL: signed port doesn't automatically make internal wires signed
    module signed_pitfall (
        input signed [7:0] data_in,
        output [8:0] out
    );
        wire [8:0] extended;
        // data_in is signed, but extended is NOT declared signed
        assign extended = data_in;     // sign-extends correctly (Verilog rule:
        // assigning signed to wider — sign extends)
        assign out = extended >>> 1;   // unsigned shift — doesn't arithmetic shift!
        // FIX: declare extended as signed
    endmodule

    // Using $signed() for one-off casts:
    reg [7:0] unsigned_val;
    reg [8:0] result;

    always @(*) begin
        // $signed() treats the operand as signed for this expression only
        result = $signed(unsigned_val) + $signed(8'sd1);  // signed add
        // Without $signed: treated as unsigned — different result for negative values
    end
endmodule
```

---

### Q12. What does "multiple always blocks driving the same signal" lint rule detect?

**Answer:**

```verilog
// A signal driven by more than one always block is a multiple-driver violation.
// In simulation: non-deterministic — whichever block executes last wins.
// In synthesis: tools flag this as an error (or silently AND/OR the drivers).

// VIOLATION:
module multi_driver (
    input clk, a, b, sel,
    output reg q
);
    // Two always blocks driving q
    always @(posedge clk) begin
        if (sel) q <= a;    // driver 1
    end
    always @(posedge clk) begin
        if (!sel) q <= b;   // driver 2 — MULTIPLE DRIVER VIOLATION
    end
endmodule

// FIX: combine into one always block
module single_driver (
    input clk, a, b, sel,
    output reg q
);
    always @(posedge clk) begin
        if (sel) q <= a;
        else     q <= b;
    end
endmodule

// LEGITIMATE multiple drivers: tristate busses
// Multiple drivers on a wire with tristate control IS valid (for IO pads).
// But for internal signals, multiple drivers are always a bug.
wire [7:0] bus;
assign bus = oe_a ? data_a : 8'hzz;  // driver A
assign bus = oe_b ? data_b : 8'hzz;  // driver B — valid tristate (IO only!)
// Lint tools may flag this and ask for explicit wand/wor/tri declaration.
```

---

### Q13. What lint rules apply specifically to parameterised modules?

**Answer:**

```verilog
// RULE 1: Parameter bounds checking — lint tools verify parameter usage
// doesn't create zero-width or negative-width signals.
module param_lint_check #(
    parameter WIDTH = 8,
    parameter DEPTH = 16
) (
    input [WIDTH-1:0] data  // if WIDTH=0, this creates data[-1:0] — illegal!
);
    // Lint rule: verify WIDTH >= 1 before using WIDTH-1 in a range
    // Good practice: add $fatal assertion
    initial begin
        if (WIDTH < 1) $fatal(1, "WIDTH must be >= 1");
        if (DEPTH < 2 || DEPTH & (DEPTH-1)) $fatal(1, "DEPTH must be power of 2 >= 2");
    end
    // ...
endmodule

// RULE 2: Unconnected parameterised ports
// If a parameterised port has width determined by a parameter,
// and the instantiation doesn't provide the parameter, the default is used.
// Lint checks that defaults are sensible.

// RULE 3: Parameter dependency ordering
// parameters can reference earlier parameters, not later ones.
module param_order #(
    parameter A = 8,
    parameter B = A * 2,  // OK: A defined before B
    parameter C = B + 1   // OK: B defined before C
    // parameter D = E + 1,  // ERROR: E not yet defined
    // parameter E = 4
) ();
endmodule
```

---

### Q14. What are the most important lint rules for simulation performance?

**Answer:**

```verilog
// Lint rules that indicate simulation inefficiency (not bugs, but performance issues):

// RULE 1: Avoid $display in tight loops
// $display has significant simulation overhead. Thousands of $display calls per ns
// will slow simulation dramatically.
// BAD:
always @(posedge clk) begin
    $display("[%0t] data = %h", $time, data);  // called every cycle = very slow
end
// BETTER: use $strobe or conditional display

// RULE 2: Avoid @(*) (wildcard sensitivity) when it includes large arrays.
// Lint tools flag: "always block sensitivity may be very large" if mem[] is in @(*).
// Large memories in combinational always blocks cause re-evaluation on every change.
always @(*) begin
    out = mem[addr];  // if mem is 64K entries, every write triggers re-evaluation
end
// BETTER: use continuous assignment or registered read.

// RULE 3: Avoid integer loops with large bounds in simulation-time constructs.
// for (i = 0; i < 65536; i = i + 1) — iterates 64K times per evaluation.
// This is fine for synthesis (unrolled once), but slows simulation.

// RULE 4: Avoid multiple event sensitivity controls within a fork-join.
// fork-join with many parallel branches each waiting on events can cause
// simulator to track many simultaneous threads — performance impact.

// RULE 5: $monitor is limited to ONE active at a time.
// Using multiple $monitor calls replaces earlier ones — lint may warn.
```

---

### Q15. What is the "glitch" lint rule and how does it relate to combinational output ordering?

**Answer:**

```verilog
// A glitch is a spurious, unintended transition on an output signal.
// Glitches occur in combinational logic when different logic paths to the same
// output have different propagation delays.

// Classic glitch scenario: a demultiplexer with unequal path lengths
module glitch_demo (
    input  sel, a, b,
    output c
);
    // Path 1: sel -> AND1 -> OR -> c  (2 gates)
    // Path 2: ~sel -> AND2 -> OR -> c  (3 gates: inverter + AND + OR)
    // When sel transitions, the paths settle at different times -> glitch!
    assign c = (sel & a) | (~sel & b);
    // During the transition of sel:
    // Old: sel=0: c = b. New: sel=1: c = a.
    // Briefly: both AND gates may be low -> c glitches to 0 then settles.
endmodule

// LINT RULE: "Combinational glitch on path X" — detected by timing-aware lint tools.
// These tools model gate delays and identify paths where intermediate glitches
// can propagate to outputs.

// MITIGATION:
// 1. Register the output — glitches cannot cross a register.
// 2. Use synchronous design: all signals are registered; combinational glitches
//    exist but are absorbed before the next clock edge.
// 3. Balanced mux trees: equal delay paths from input to output.

// SPECIAL RISK: when a glitching signal drives:
//   - A clock enable of another FF (wrong data captured)
//   - A write enable to a RAM (wrong address written)
//   - An interrupt controller (spurious interrupt)
// These are the cases where glitches must be eliminated.
```

---

### Q16. What are common false positive lint warnings and how do you manage them?

**Answer:**

```verilog
// False positives are lint warnings about code that is actually correct.
// All lint tools have a waiver mechanism — document each waiver.

// EXAMPLE 1: Intentional truncation
// Lint: "Width mismatch: 32-bit assigned to 8-bit"
// The code is correct — we only want the lower 8 bits.
reg [7:0] byte_data;
reg [31:0] word_data;

// lint_off WIDTH: Intentional truncation — only lower byte needed
byte_data = word_data;
// lint_on WIDTH

// Better alternative: make intent explicit to avoid the waiver:
byte_data = word_data[7:0];  // no lint warning — explicit part select

// EXAMPLE 2: Unconnected port (output)
// Lint: "Port 'overflow' unconnected in instantiation"
// The overflow output is not needed in this instance — intentional.
adder u_add (
    .a      (a_in),
    .b      (b_in),
    .sum    (result),
    .overflow()       // intentionally unconnected — overflow not needed here
    // lint_off UNCONNECTED: overflow unused in this context
);

// EXAMPLE 3: Multiple fan-out of a synchroniser output
// Lint: "Synchroniser output fans out to more than one destination"
// If both destinations are in the same clock domain, this is fine.
// Waiver: document that both destinations are in clk_b domain.

// WAIVER FILE FORMAT (SpyGlass style):
// waive -rule W_FFPE -tag "Intentional reset-less FF" -module "clk_counter"
// waive -rule W_COMB_FEED -tag "CDC reconvergence handled by handshake" -signal "data_out"

// GOLDEN RULE: Every waiver must have a comment explaining WHY it is safe.
// Unexplained waivers are treated as potential bugs during code review.
```

---

### Q17. What are the most important coding guidelines for design reuse and portability?

**Answer:**

```verilog
// GUIDELINE 1: No hardcoded magic numbers — use parameters or localparams.
// BAD:  if (count == 255)
// GOOD: if (count == MAX_COUNT)  where localparam MAX_COUNT = 8'hFF;

// GUIDELINE 2: No use of macros (`define) for module parameters.
// `define is global scope — pollutes all files. Use parameters instead.
// BAD:  `define DATA_WIDTH 8
// GOOD: parameter DATA_WIDTH = 8

// GUIDELINE 3: One module per file. File name = module name.
// This is required by many project setups and avoids include order dependencies.

// GUIDELINE 4: No `include for RTL (only for testbench utilities or headers).
// `include creates brittle dependencies. Use module instantiation instead.

// GUIDELINE 5: Avoid `timescale in synthesisable RTL.
// `timescale affects simulation but not synthesis. Different tools may handle it
// differently. Put `timescale only in testbenches or a dedicated file.

// GUIDELINE 6: Use `default_nettype none at the top of every RTL file.
`default_nettype none
// This prevents implicit wire declarations. Typos in signal names become
// compile errors rather than silently creating new undriven wires.
// Remember to restore at end:
`default_nettype wire

// GUIDELINE 7: Parameterise all widths — never rely on implicit bit widths.
// BAD:  wire result = a + b;  // width of result is tool-dependent
// GOOD: wire [8:0] result = {1'b0,a} + {1'b0,b};

// GUIDELINE 8: Avoid vendor-specific system tasks in RTL.
// $dumpfile, $vcdpluson etc. belong in testbenches, not in RTL.

// GUIDELINE 9: FPGA vs ASIC portability:
// - Avoid FPGA-specific primitives (BUFG, DCM, BRAM) in synthesisable RTL
// - Use inferred primitives (let the tool map to primitives)
// - If primitives are needed, wrap them in a technology-specific file
//   that can be swapped for a different technology target.

// GUIDELINE 10: Avoid feedback from outputs to inputs in the same module.
// Self-referencing combinational logic is hard to review and often causes loops.
// Route feedback through a parent module or make it explicit with a register.
```

---

### Q18. How do you write a design review checklist for an RTL module?

**Answer:**

A design review checklist for a Verilog module should cover:

**Functional Correctness**
- [ ] All state machine states handled, including reset and error states
- [ ] All output signals assigned in every path (no latches)
- [ ] Default case present in every `case` statement
- [ ] Reset value of all registers matches specification
- [ ] Overflow/underflow conditions handled explicitly
- [ ] All parameters have bounds checking (`$fatal` assertions)

**Coding Style**
- [ ] `always @(*)` used for all combinational blocks (no incomplete sensitivity lists)
- [ ] Nonblocking assignments (`<=`) used exclusively in sequential blocks
- [ ] Blocking assignments (`=`) used exclusively in combinational blocks (or testbench)
- [ ] No mixing of `=` and `<=` in the same `always` block
- [ ] No `defparam` usage
- [ ] No `casex` (use `casez` or explicit `case`)
- [ ] `full_case`/`parallel_case` pragmas documented and reviewed

**Clock and Reset**
- [ ] All `posedge clk` blocks use the same clock net
- [ ] Reset synchroniser used at the chip boundary for async resets
- [ ] No gated clocks implemented with combinational AND gates
- [ ] No clock used as a data signal

**CDC (if applicable)**
- [ ] All clock domain crossings identified and documented
- [ ] Each crossing uses 2-FF sync, handshake, or async FIFO as appropriate
- [ ] `ASYNC_REG` attributes applied to synchroniser FFs
- [ ] CDC paths covered by `set_false_path` in SDC
- [ ] No multi-bit signals synchronised bit-by-bit

**Synthesis Quality**
- [ ] No non-synthesisable constructs (`$display`, `force`, `wait`, absolute delays)
- [ ] `$readmemh` used only in `initial` blocks targeting ROM/RAM (not general registers)
- [ ] `initial` blocks used only for simulation or ROM initialisation

**Portability**
- [ ] No vendor-specific primitives in generic RTL
- [ ] `default_nettype none` at top of file
- [ ] All port widths explicitly declared
- [ ] Magic numbers replaced by `parameter`/`localparam`

**Verification**
- [ ] Lint run clean (zero errors, all warnings reviewed and waived with explanation)
- [ ] Testbench covers reset, normal operation, boundary conditions, back-pressure
- [ ] Simulation matches expected specification waveforms
- [ ] Code coverage > 90% (line, branch, toggle)
