# Verilog Data Types and Nets — Interview Preparation

## Topics Covered
Four-state logic (0, 1, x, z), wire vs reg, integer, real, parameter, localparam, net types (wire, tri, wand, wor, supply0/1), implicit nets, strength modeling basics.

---

## Fundamentals

### Q1. What are the four logic values in Verilog and what does each mean?

**Answer:**

Verilog uses a four-state logic system. Every bit of every signal has one of these values:

| Value | Name | Meaning |
|---|---|---|
| `0` | Logic zero | Driven low — false |
| `1` | Logic one | Driven high — true |
| `x` | Unknown | Value could be 0 or 1 — or a true conflict |
| `z` | High-impedance | Undriven — floating |

```verilog
module four_state_demo;
    reg a, b;
    wire w;

    initial begin
        a = 1'b0;  // logic 0
        a = 1'b1;  // logic 1
        a = 1'bx;  // unknown — used when initial state is undefined
        a = 1'bz;  // high-impedance — tri-state
    end

    // x propagation — x in, x out in most operations
    // 0 & x = 0 (special: AND absorbs 0)
    // 1 & x = x
    // 0 | x = x
    // 1 | x = 1 (special: OR absorbs 1)
    // x ^ x = x

    initial begin
        a = 1'bx;
        b = 1'b0;
        $display("a & b = %b", a & b); // 0 — AND absorbs 0
        $display("a | b = %b", a | b); // x
        b = 1'b1;
        $display("a | b = %b", a | b); // 1 — OR absorbs 1
        $display("a & b = %b", a & b); // x
    end
endmodule
```

**Why x and z matter in interviews:** x-propagation is a key simulation debug skill. Seeing x on a signal means either: (1) a register was never initialized, (2) there is a bus contention, or (3) a signal was explicitly set to x. Seeing z means a net is undriven. In synthesis, x and z are typically treated as "don't care," which can cause simulation/synthesis mismatch.

---

### Q2. What is the fundamental difference between a `wire` and a `reg` in Verilog?

**Answer:**

This is one of the most common Verilog interview questions. The naming is misleading — `reg` does not always map to a hardware register, and `wire` can represent combinational logic outputs.

```verilog
module wire_vs_reg;

    // WIRE:
    // - A net type — models a physical connection
    // - Value is continuously determined by its driver(s)
    // - Can be driven by: continuous assignment (assign), module output port
    // - CANNOT be driven by: always/initial blocks
    wire [7:0] sum;
    wire       carry_out;
    assign sum = 8'hAA;  // continuous driver

    // REG:
    // - A variable type — holds its last assigned value
    // - Driven by: always blocks, initial blocks
    // - CANNOT be directly driven by: assign statements (as the LHS)
    // - Does NOT necessarily map to a hardware flip-flop!
    reg [7:0] counter;    // may or may not be a flip-flop in synthesis
    reg [7:0] comb_out;   // inside always@(*): purely combinational logic!

    always @(*) begin
        comb_out = sum + 1;  // reg used for combinational — no flip-flop synthesized
    end

    always @(posedge clk) begin
        counter <= counter + 1;  // reg used for sequential — flip-flop synthesized
    end

endmodule
```

**The decisive rule for synthesis:**
- `reg` driven inside `always @(posedge clk)` → flip-flop
- `reg` driven inside `always @(*)` → combinational logic (mux/gate)
- The `reg` keyword is just a semantic requirement for the always-block driver

**Common interview trick:** "Does `reg` always synthesize to a register?" Answer: No. Only when driven by a clock edge. A `reg` inside `always @(*)` synthesizes to pure combinational logic.

---

### Q3. What are the Verilog net types beyond `wire`? When do you use each?

**Answer:**

```verilog
// WIRE — standard single-driver or tri-state net
wire my_wire;

// TRI — semantically identical to wire, used to document tri-state intent
tri  my_tri_bus;

// WAND — wired-AND: multiple drivers resolved by AND
wand pull_down_bus;
assign pull_down_bus = driver_a;  // if either driver = 0, bus = 0
assign pull_down_bus = driver_b;  // open-collector/open-drain equivalent

// WOR — wired-OR: multiple drivers resolved by OR
wor  pull_up_bus;
assign pull_up_bus = driver_a;    // if either driver = 1, bus = 1
assign pull_up_bus = driver_b;    // open-source/positive OR equivalent

// SUPPLY0 — permanently tied to logic 0 at maximum driver strength (7)
supply0 gnd;
// supply1 — permanently tied to logic 1 at maximum driver strength (7)
supply1 vdd;

// TRIAND — same as wand but for tri-state (z-capable)
triand  my_triand;

// TRIOR — same as wor but for tri-state (z-capable)
trior   my_trior;

// TRI0 — undriven state resolves to 0 (with weak pull-down)
tri0    my_tri0;
// TRI1 — undriven state resolves to 1 (with weak pull-up)
tri1    my_tri1;

// TRIREG — capacitive net: retains last driven value when all drivers go to z
trireg  my_cap_net;
```

**Practical usage:**

| Net type | Real-world use |
|---|---|
| `wire` | All standard internal connections |
| `tri` | Explicit documentation of tri-state buses |
| `wand` | Open-drain buses (I2C, open-collector logic) |
| `wor` | Open-source buses |
| `supply0/1` | Power/ground pins in netlists |
| `trireg` | Charge storage modeling (rarely used in RTL) |

**Interview tip:** In real RTL, you will almost exclusively see `wire`. The other types appear in technology cell models, analog/mixed-signal flows, or legacy code.

---

### Q4. What is `integer`, `real`, and `time` in Verilog? Are they synthesizable?

**Answer:**

```verilog
module non_synth_types;

    // INTEGER: 32-bit signed two's complement
    // NOT synthesizable as a hardware type — used in loops, parameters
    integer i;                     // synthesizable only as a loop variable in for loops
    integer count = 0;             // NOT synthesizable as a signal

    // REAL: 64-bit IEEE 754 double precision floating point
    // NEVER synthesizable
    real freq_mhz = 100.0;        // simulation only
    real period_ns;
    initial period_ns = 1000.0 / freq_mhz;

    // TIME: 64-bit unsigned, represents simulation time
    // NEVER synthesizable
    time start_time;
    initial begin
        start_time = $time;
        #100;
        $display("Elapsed: %0t ns", $time - start_time);
    end

    // INTEGER in synthesizable context (for loop)
    reg [7:0] memory [0:15];
    always @(posedge clk) begin
        for (i = 0; i < 16; i = i + 1)  // integer loop variable: OK
            memory[i] <= 0;              // this loop unrolls at synthesis
    end

endmodule
```

**Synthesis rules:**

| Type | Synthesizable? | Use in RTL |
|---|---|---|
| `wire` | Yes | Signal connections |
| `reg` | Yes | Registers and combinational vars |
| `integer` | Only as loop variable | Loop counters |
| `real` | No | Simulation modeling |
| `time` | No | Simulation timing |

---

### Q5. What is the difference between `parameter` and `localparam`?

**Answer:**

```verilog
module param_demo #(
    parameter  DATA_WIDTH = 8,   // CAN be overridden by instantiating parent
    parameter  DEPTH      = 16   // CAN be overridden
) (
    input  wire [DATA_WIDTH-1:0] data_in,
    output wire [DATA_WIDTH-1:0] data_out
);
    // LOCALPARAM: computed from parameters, CANNOT be overridden externally
    localparam ADDR_BITS = $clog2(DEPTH);  // automatically computed
    localparam FULL_MARK = DEPTH - 1;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_BITS-1:0]  rd_ptr;

    // ...
endmodule

module top;
    // Override DATA_WIDTH and DEPTH — this is legal for 'parameter'
    param_demo #(.DATA_WIDTH(16), .DEPTH(32)) u_wide (
        .data_in (wide_in),
        .data_out(wide_out)
    );

    // You CANNOT override localparam from outside — it is internal only
    // param_demo #(.ADDR_BITS(3)) u_bad (...);  // compile error
endmodule
```

**Key differences:**

| Aspect | `parameter` | `localparam` |
|---|---|---|
| Externally overridable | Yes | No |
| Use case | Module interface constants | Internal derived constants |
| `defparam` target | Yes (deprecated) | No |
| Typical values | WIDTH, DEPTH, frequency | Address bits, mask values |

**Best practice:** Use `parameter` only for values the instantiating parent legitimately needs to configure. Use `localparam` for all derived or internal constants to prevent accidental override.

---

### Q6. How does Verilog determine the bit width of an expression?

**Answer:**

Verilog uses "expression width rules" that are a common source of subtle bugs:

```verilog
module width_rules;
    reg [7:0] a = 8'hFF;  // 255
    reg [7:0] b = 8'h01;  // 1
    reg [8:0] result_correct;
    reg [7:0] result_wrong;

    initial begin
        // WRONG: a + b is evaluated in 8-bit context (operand width)
        // 255 + 1 = 256, but truncated to 8 bits = 0
        result_wrong = a + b;
        $display("wrong = %0d", result_wrong);  // prints: 0

        // CORRECT: widen operands to get full result
        result_correct = {1'b0, a} + {1'b0, b};  // explicit 9-bit addition
        $display("correct = %0d", result_correct); // prints: 256

        // Unsized literal pitfall
        // 8'd255 + 1 — the '1' is 32 bits, promotes expression to 32 bits: OK
        result_correct = a + 1;  // '1' is unsized 32-bit, result is 32-bit context
        // BUT if result is 8-bit reg, it gets truncated to 8 bits!
    end
endmodule
```

**Width determination rules:**
1. The width of a binary operation is the maximum of its operands' widths
2. But assignment truncates or zero-pads to the LHS width
3. Unsized integer literals are 32-bit by default
4. Sized literals use their declared width: `8'hFF` is 8 bits

**Common bug pattern:** Computing `a + b` where `a` and `b` are N bits, assigning to an N-bit result. The carry/overflow is silently lost. Always use N+1 bits for the result or explicitly widen operands.

---

### Q7. What is the difference between `===` and `==` for comparison operators?

**Answer:**

```verilog
module comparison_demo;
    reg [3:0] a, b;

    initial begin
        a = 4'b1x0z;
        b = 4'b1x0z;

        // == : 2-state comparison (0 and 1 only)
        // x or z in either operand makes the result x (unknown)
        if (a == b)       $display("== : equal");
        else if (a != b)  $display("== : not equal");
        else              $display("== : result is x!");  // THIS PRINTS

        // === : 4-state comparison (0, 1, x, z all match exactly)
        // x matches x, z matches z — result is always 0 or 1
        if (a === b) $display("=== : exactly equal");  // THIS PRINTS
        else         $display("=== : not exactly equal");

        a = 4'b1x0z;
        b = 4'b1100;
        if (a === b) $display("=== : equal");
        else         $display("=== : not equal");  // THIS PRINTS (z != 0)
    end
endmodule
```

**Usage rules:**

| Operator | Handles x/z | Result type | Synthesizable |
|---|---|---|---|
| `==` | No — x/z in operand -> x result | 0, 1, or x | Yes |
| `!=` | No — x/z in operand -> x result | 0, 1, or x | Yes |
| `===` | Yes — x matches x, z matches z | 0 or 1 only | No (simulation only) |
| `!==` | Yes | 0 or 1 only | No (simulation only) |

**Critical interview point:** `===` is NOT synthesizable. Use it only in testbenches. In RTL, use `==` and handle the x/z cases through design (e.g., reset all registers before use so x never appears in normal operation).

---

### Q8. What are vector part-selects and how do constant vs variable part-selects differ?

**Answer:**

```verilog
module part_select_demo;
    reg [15:0] bus = 16'hABCD;
    reg [1:0]  sel;
    reg [7:0]  byte_out;
    reg [3:0]  nibble_out;

    always @(*) begin
        // CONSTANT part-select — always legal
        nibble_out = bus[11:8];       // bits 11 downto 8 = 4'hB

        // VARIABLE part-select — requires +: or -: notation (Verilog-2001)
        // sel +: width  means [sel + width - 1 : sel]  (ascending)
        // sel -: width  means [sel : sel - width + 1]  (descending)
        sel = 2'd1;
        byte_out = bus[sel*8 +: 8];  // bus[(1*8+7):(1*8)] = bus[15:8] = 8'hAB
        sel = 2'd0;
        byte_out = bus[sel*8 +: 8];  // bus[7:0] = 8'hCD

        // Width must be a constant — the start can be variable
        // bus[sel +: sel] is ILLEGAL (width must be constant)
    end
endmodule
```

**Part-select syntax:**

| Syntax | Meaning | Width |
|---|---|---|
| `bus[7:0]` | Bits 7 down to 0 | 8 (constant) |
| `bus[base +: 8]` | `bus[base+7 : base]` | 8 (constant width, variable start) |
| `bus[base -: 8]` | `bus[base : base-7]` | 8 (constant width, variable start) |

**Why `+:` exists:** Before Verilog-2001, you could not use a variable as a part-select index. The `+:` and `-:` notation was added to allow variable starting points with fixed widths, which synthesis tools can handle efficiently (implemented as a mux).

---

### Q9. What is strength modeling and when does it affect simulation results?

**Answer:**

Every net value in Verilog carries both a logic value and a driver strength. Strength determines which driver wins in a multi-driver conflict.

**Strength levels (0 = weakest, 7 = strongest):**

| Level | Name | Typical source |
|---|---|---|
| 0 | highz | Undriven (z) |
| 1 | small | `trireg` small |
| 2 | medium | `trireg` medium |
| 3 | weak | `weak0`/`weak1` |
| 4 | large | `trireg` large |
| 5 | pull | `pulldown`/`pullup` |
| 6 | strong | `assign` statement, gate primitive |
| 7 | supply | `supply0`/`supply1` |

```verilog
module strength_demo;
    wire my_net;

    // Two assign statements — both strength 6 (strong)
    assign my_net = 1'b0;  // strong 0
    assign my_net = 1'b1;  // strong 1
    // Result: x (equal strength conflict)

    // Pull resistor vs assign
    wire pulled_net;
    pullup  (pulled_net);          // strength 5 (pull), drives 1
    assign  pulled_net = 1'b0;     // strength 6 (strong), drives 0
    // Result: 0 (strong beats pull)
    // When assign is z: pullup wins -> net = 1

    // Practical: pull-up on bidirectional bus
    wire i2c_sda;
    pullup (i2c_sda);              // external pull-up resistor model
    assign i2c_sda = drive_en ? 1'b0 : 1'bz;  // open-drain driver
    // When drive_en=0: z from assign, pull-up wins -> sda = 1
    // When drive_en=1: strong 0 wins over pull -> sda = 0
endmodule
```

---

### Q10. What is the `reg` vs `logic` distinction in SystemVerilog, and why does it matter for Verilog interviews?

**Answer:**

In Verilog-2001, `reg` has confusing semantics (it is a variable type, not necessarily a hardware register). SystemVerilog (IEEE 1800) introduced `logic` as a replacement:

```verilog
// Verilog-2001:
wire [7:0] data_wire;   // net — driven by assign or port
reg  [7:0] data_reg;    // variable — driven by always/initial

// SystemVerilog:
logic [7:0] data_logic; // variable — can be driven by assign OR always
// 'logic' replaces 'reg' and can also replace 'wire' in most contexts

// In SystemVerilog, this is legal:
assign data_logic = 8'hAA;   // continuous driver on a logic variable

// But multiple continuous drivers on 'logic' is still illegal
// (logic does not resolve like a net — it has single-driver semantics)
```

**Interview context:** If the role involves pure Verilog (not SystemVerilog), you must understand `wire` vs `reg`. If the role is SystemVerilog-based, you should know that `logic` largely replaces `reg` and simplifies the language. Many companies still write RTL in pure Verilog-2001, so both knowledge sets are valuable.

**Key summary:**

| Type | Verilog-2001 | SystemVerilog |
|---|---|---|
| Net (multi-driver) | `wire` | `wire` |
| Variable (single-driver) | `reg` | `logic` |
| Single-driver + assign OK | Not `reg` | `logic` |

---

## Intermediate

### Q11. What is the difference between a packed and unpacked array in Verilog?

**Answer:**

```verilog
module array_types;
    // PACKED array: all bits are contiguous in memory, can be part-selected
    // Declared with dimensions BEFORE the variable name
    reg [7:0] byte_var;          // 1D packed: single 8-bit quantity
    reg [3:0][7:0] packed_2d;    // 2D packed: 4 bytes, 32 contiguous bits (SV only)

    // UNPACKED array: elements are separate, cannot do bitwise ops across elements
    // Declared with dimensions AFTER the variable name
    reg [7:0] mem [0:15];        // 16 elements, each 8 bits — memory array
    reg [7:0] lut [0:255];       // 256-entry lookup table

    // Operations on packed vs unpacked:
    initial begin
        // Packed — can use as a single vector
        byte_var[3:0] = 4'hA;    // part-select: legal
        byte_var = 8'hFF;        // assign whole vector: legal

        // Unpacked — must access by index
        mem[0] = 8'hAA;          // access element 0: legal
        mem[0][3:0] = 4'hA;      // access sub-field: legal
        // mem = 0;              // assign whole array: ILLEGAL in Verilog-2001
    end
endmodule
```

**Key rule:** Verilog-2001 does not support whole-array assignment for unpacked arrays. SystemVerilog relaxes this. In synthesis, unpacked arrays of registers map to register files or inferred RAM; packed arrays map to wide registers or buses.

---

### Q12. How does sign extension work in Verilog, and what are the signed data types?

**Answer:**

```verilog
module signed_demo;
    reg  [7:0] unsigned_val = 8'b1111_1100;  // unsigned: 252
    reg signed [7:0] signed_val = 8'b1111_1100;  // signed: -4 (two's complement)

    reg [15:0] ext_unsigned;
    reg signed [15:0] ext_signed;

    initial begin
        // Unsigned extension: zero-fills the upper bits
        ext_unsigned = unsigned_val;    // 16'h00FC = 252

        // Signed extension: sign-fills (replicates MSB)
        ext_signed = signed_val;        // 16'hFFFC = -4

        // Arithmetic right shift: fills with sign bit
        $display("%b", signed_val >>> 2);    // 8'b1111_1111 = -1
        $display("%b", unsigned_val >> 2);   // 8'b0011_1111 = 63

        // Comparison: signed comparison uses two's complement
        if (signed_val < 0)
            $display("signed: negative");   // prints — signed comparison
        if (unsigned_val > 200)
            $display("unsigned: > 200");    // also prints — 252 > 200
    end
endmodule
```

**Operator rules:**

| Operator | Sign behavior |
|---|---|
| `>>` | Logical right shift — fills with 0 |
| `>>>` | Arithmetic right shift — fills with sign bit (only for signed reg) |
| `<<` | Logical left shift |
| `<<<` | Arithmetic left shift (same as `<<` for unsigned) |
| `+`, `-`, `*` | Treated as unsigned unless both operands are signed |

---

### Q13. What happens when you mix signed and unsigned operands in an expression?

**Answer:**

```verilog
module sign_mixing;
    reg signed [7:0] s = -4;     // 8'b1111_1100
    reg        [7:0] u = 252;    // 8'b1111_1100 (same bit pattern!)
    reg signed [8:0] result;

    initial begin
        // When mixing signed and unsigned, the expression is treated as UNSIGNED
        // This is the Verilog self-determined/context-determined sign rule
        result = s + u;
        // s is reinterpreted as unsigned: 252
        // u is unsigned: 252
        // result: 504, but 9-bit: 504 = 9'b1_1111_1000
        $display("s + u = %0d", result);  // prints 504, NOT -4 + 252 = 248!

        // To get signed arithmetic, both must be signed
        result = s + $signed(u);  // force u to be interpreted as signed: -4
        $display("signed + signed = %0d", result);  // -4 + (-4) = -8
    end
endmodule
```

**Rule:** In a mixed signed/unsigned expression, Verilog converts ALL operands to unsigned before computing. This is a major source of arithmetic bugs. Use `$signed()` and `$unsigned()` casts explicitly to control sign interpretation.

---

### Q14. What is a `genvar` and how does it differ from an `integer`?

**Answer:**

```verilog
module genvar_demo #(parameter N = 4);
    genvar  g;    // compile-time generate variable
    integer i;    // simulation-time loop variable (32-bit signed)

    wire [N-1:0] in_bus;
    wire [N-1:0] out_bus;

    // genvar: used ONLY in generate loops — value is fixed at elaboration
    generate
        for (g = 0; g < N; g = g + 1) begin : inv_stage
            // Each iteration creates a hardware instance
            not u_inv (out_bus[g], in_bus[g]);
        end
    endgenerate

    // integer: used in always/initial blocks at simulation time
    reg [N-1:0] init_reg;
    initial begin
        for (i = 0; i < N; i = i + 1)
            init_reg[i] = 1'b0;  // runtime loop — not unrolled by synthesis
    end

endmodule
```

**Key differences:**

| Aspect | `genvar` | `integer` |
|---|---|---|
| Scope | `generate` block only | `always`/`initial` block |
| Resolution time | Elaboration (compile time) | Simulation runtime |
| Creates hardware | Yes — one instance per iteration | No — sequential execution |
| Can be watched in simulation | No | Yes |

---

### Q15. What are the rules for `parameter` data types and how do they affect synthesis?

**Answer:**

```verilog
module param_types #(
    parameter integer WIDTH = 8,          // explicitly typed as integer
    parameter         DEPTH = 16,         // implicitly typed: matches assigned value
    parameter real    FREQUENCY = 100.0,  // real parameter — simulation only!
    parameter [7:0]   MASK = 8'hFF        // explicitly sized as 8-bit vector
) (
    input  wire [WIDTH-1:0] data_in,
    output wire [WIDTH-1:0] data_out
);
    localparam integer ADDR_W = $clog2(DEPTH);  // clog2: ceiling log base 2

    // Real parameters can be used in time calculations (simulation only)
    // real period_ns = 1000.0 / FREQUENCY;  // NOT synthesizable

    // Integer and vector parameters are synthesizable when used in widths/constants
    reg [WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_W-1:0] ptr;

    assign data_out = data_in & MASK;  // MASK used as constant — synthesizable
endmodule
```

**Synthesis impact:**
- Integer and vector parameters that affect widths, depths, and constants: synthesizable
- Real parameters: simulation only — cannot appear in synthesizable code
- `$clog2()` is a synthesis-supported system function for computing address widths from depths

---

## Advanced

### Q16. Explain x-pessimism and x-optimism in simulation. How do they affect verification?

**Answer:**

**X-pessimism:** A case where Verilog simulation computes x (unknown) even though the real hardware would produce a deterministic 0 or 1.

```verilog
// Classic x-pessimism example: mux with x select
module mux2 (input sel, input a, input b, output out);
    assign out = sel ? b : a;
endmodule

// When sel = x:
// Real hardware: select is probably 0 or 1, picks either a or b
// Verilog simulation: out = x (full x-propagation)
// This is x-pessimistic — hardware is deterministic, simulator says unknown

// X-optimism example: case statement
module case_mux (
    input [1:0] sel,
    input [3:0] a, b, c, d,
    output reg [3:0] out
);
    always @(*) begin
        case (sel)
            2'd0: out = a;
            2'd1: out = b;
            2'd2: out = c;
            2'd3: out = d;
        endcase
    end
    // When sel = x: Verilog evaluates no case arm (x matches nothing)
    // out retains its previous value — x-optimistic in some interpretations
endmodule
```

**Why this matters:** X-pessimism can cause valid design scenarios to appear as failures in simulation (false negatives). X-optimism can hide bugs that would appear in real hardware. Industry uses:
- **X-propagation aware simulators** (Cadence XPROP mode)
- **Formal X-checking** to distinguish pessimistic from real x
- Ensuring reset properly initializes all state to avoid startup x

---

### Q17. What is the `tri` net type and when would you specifically choose it over `wire`?

**Answer:**

`tri` and `wire` are functionally identical in simulation — they have the same resolution function and the same strength rules. The distinction is purely **documentation intent**:

```verilog
// wire: general purpose connection
wire data_bus;           // could be anything

// tri: signals to readers that this net is driven tri-state
tri  [7:0] shared_bus;  // explicitly tri-state bus

// Using tri communicates that multiple drivers may be present
// and that z (high-impedance) is an expected and intentional state
assign shared_bus = master_en  ? master_data  : 8'bzzzzzzzz;
assign shared_bus = slave_en   ? slave_data   : 8'bzzzzzzzz;

// Synthesis: tri and wire are treated identically
// The tri-state behavior comes from the conditional z assignment,
// not from the net type declaration
```

**When to use `tri`:**
- When documenting that a bus explicitly has multiple tri-state drivers
- Following a coding standard that requires `tri` for all bidirectional buses
- In port declarations for `inout` pins (some teams use `tri` to reinforce the intent)

**Bottom line:** Use `wire` for normal connections, `tri` only when you specifically want to communicate tri-state multiple-driver semantics to code reviewers.

---

### Q18. How does Verilog handle integer arithmetic overflow, and what are the rules for result widths?

**Answer:**

```verilog
module overflow_demo;
    reg [7:0] a = 8'hFF;  // 255
    reg [7:0] b = 8'h01;  // 1
    reg [8:0] sum_9bit;
    reg [7:0] sum_8bit;

    initial begin
        // Expression width rule: binary op width = max(width of operands)
        // a and b are both 8-bit -> expression is 8-bit -> overflow lost
        sum_8bit = a + b;     // 256 truncated to 8 bits = 0
        $display("8-bit sum: %0d", sum_8bit);  // 0

        // Fix 1: assign to wider variable forces expression to be wider
        sum_9bit = a + b;     // LHS is 9-bit, extends expression -> 256 fits
        $display("9-bit sum: %0d", sum_9bit);  // 256

        // Fix 2: explicit widening of operands
        sum_9bit = {1'b0, a} + {1'b0, b};  // 9-bit + 9-bit = 9-bit result
        $display("explicit 9-bit sum: %0d", sum_9bit);  // 256

        // Subtraction: underflow gives large unsigned value
        reg [7:0] c = 8'd5, d = 8'd10;
        sum_8bit = c - d;  // 5 - 10 = -5, as unsigned 8-bit: 251
        $display("unsigned 5-10 = %0d", sum_8bit);  // 251
    end
endmodule
```

**Critical rule for RTL design:**
- When adding N-bit numbers, allocate N+1 bits to capture carry
- When the result variable is wider than the expression, Verilog extends the expression — this is the "LHS context" extension
- When the result variable is narrower, the MSBs are silently truncated

---

### Q19. What is the `localparam` restriction on `$clog2` and how do you compute it in Verilog-2001?

**Answer:**

`$clog2` (ceiling log base 2) was added in Verilog-2005 and is synthesis-supported by modern tools. However, some older tools or stricter Verilog-2001 environments may not support it.

```verilog
// Modern approach (Verilog-2005, universally synthesizable today):
module modern #(parameter DEPTH = 16) ();
    localparam ADDR_W = $clog2(DEPTH);  // = 4 for DEPTH=16
endmodule

// Verilog-2001 compatible function (for legacy environments):
module legacy #(parameter DEPTH = 16) ();
    // Compute log2 using a function
    function integer clog2;
        input integer value;
        integer temp;
        begin
            temp = value - 1;
            for (clog2 = 0; temp > 0; clog2 = clog2 + 1)
                temp = temp >> 1;
        end
    endfunction

    localparam ADDR_W = clog2(DEPTH);  // = 4 for DEPTH=16
endmodule
```

**`$clog2` values:**

| DEPTH | `$clog2(DEPTH)` | Explanation |
|---|---|---|
| 1 | 0 | 2^0 = 1 |
| 2 | 1 | 2^1 = 2 |
| 4 | 2 | 2^2 = 4 |
| 8 | 3 | 2^3 = 8 |
| 16 | 4 | 2^4 = 16 |
| 15 | 4 | 2^4 = 16 >= 15 (ceiling) |

---

### Q20. What are the implications of using `real` parameters in an otherwise synthesizable module?

**Answer:**

```verilog
// DANGEROUS: mixing real parameter with synthesizable logic
module mixed_synth #(
    parameter real    CLK_FREQ_MHZ = 100.0,    // NOT synthesizable
    parameter integer COUNTER_MAX  = 1000       // synthesizable
) (
    input  wire clk,
    input  wire rst_n,
    output reg  tick
);
    // This computed localparam uses the real parameter:
    // localparam CYCLES = CLK_FREQ_MHZ * 1000; // WRONG: real arithmetic

    // Correct approach: pass the cycle count directly as an integer parameter
    // and compute it outside the module (in the testbench or top level)

    // Synthesizable counter using integer parameter
    reg [$clog2(COUNTER_MAX)-1:0] count;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 0;
            tick  <= 0;
        end else if (count == COUNTER_MAX - 1) begin
            count <= 0;
            tick  <= 1;
        end else begin
            count <= count + 1;
            tick  <= 0;
        end
    end
endmodule

// Better: no real parameters in synthesizable module
module clean_synth #(
    parameter integer COUNTER_MAX = 1000  // caller computes this
) (
    input  wire clk,
    input  wire rst_n,
    output reg  tick
);
    // ... same counter logic
endmodule
```

**Rule:** Real parameters should never appear in synthesizable modules. Their use should be confined to simulation-only modules (testbenches, timing models). If you need a frequency-derived cycle count, compute it as an integer before passing it as a parameter.

---

## Quick Reference

| Topic | Key Rule |
|---|---|
| Four states | 0, 1, x (unknown/conflict), z (floating/high-Z) |
| `wire` vs `reg` | wire: continuous driver; reg: procedural driver |
| `reg` = flip-flop? | Only when driven by clocked always block |
| `===` vs `==` | `===` is 4-state and non-synthesizable |
| `parameter` vs `localparam` | parameter: external override; localparam: internal only |
| Signed arithmetic | Both operands must be signed; use `$signed()` cast |
| Width overflow | Allocate N+1 bits for N-bit addition |
| `+:` part-select | Variable start, constant width |
| `genvar` | Elaboration-time only — in generate blocks |
| `real` type | Never synthesizable |
