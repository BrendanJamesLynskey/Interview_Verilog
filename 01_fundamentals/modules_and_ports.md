# Verilog Modules and Ports — Interview Preparation

## Topics Covered
Module declaration, port types (input/output/inout), port connection rules, ANSI vs non-ANSI style, hierarchical design, top-level module, instantiation (positional and named).

---

## Fundamentals

### Q1. What is a Verilog module and what are its mandatory syntactic components?

**Answer:**

A module is the fundamental building block in Verilog. Every module must have a `module` keyword with a name, an optional port list, a body, and `endmodule`. The body can be empty.

```verilog
// Minimal valid module
module empty_module;
endmodule

// Typical RTL module
module my_adder (
    input  wire [3:0] a,
    input  wire [3:0] b,
    output wire [4:0] sum
);
    assign sum = {1'b0, a} + {1'b0, b};
endmodule
```

**Why it matters:** Interviewers expect you to know that modules are the only form of design encapsulation in Verilog. Unlike VHDL, you cannot nest module definitions — a module must be defined at the top level of a file or compilation unit. Forgetting `endmodule` causes the parser to absorb subsequent file content into the unclosed module, producing confusing errors.

---

### Q2. What is the difference between ANSI and non-ANSI port declaration style?

**Answer:**

```verilog
// NON-ANSI style (Verilog-1995): port names in header, types in body
module adder_non_ansi (a, b, cin, sum, cout);
    input  [3:0] a;       // wire is implicit for inputs
    input  [3:0] b;
    input        cin;
    output [3:0] sum;     // wire by default
    output       cout;
    wire [3:0] sum;       // must redeclare as wire if you need to drive via assign
    assign {cout, sum} = a + b + cin;
endmodule

// ANSI style (Verilog-2001+): port direction, type, and width in one place
module adder_ansi (
    input  wire [3:0] a,
    input  wire [3:0] b,
    input  wire       cin,
    output wire [3:0] sum,
    output wire       cout
);
    assign {cout, sum} = a + b + cin;
endmodule
```

**ANSI is strongly preferred because:**
- Direction, type, and width are co-located — easier to read and review
- No risk of forgetting the body declaration (which defaults the type silently)
- Supported by all modern tools and required by most coding guidelines
- Non-ANSI is only relevant when reading legacy code

**Common interview follow-up:** "What type does a non-ANSI output get if you never declare it in the body?" Answer: `wire` — it is implicitly a 1-bit wire unless you re-declare it as `reg`.

---

### Q3. What are the three port directions in Verilog? What types can each use inside the module?

**Answer:**

| Direction | Inside type | Driver | Common use |
|---|---|---|---|
| `input` | Always `wire` (net) | External only | Clocks, data in, control |
| `output` | `wire` or `reg` | This module | Data out, status flags |
| `inout` | Always `wire` (net) | Either side | Bidirectional buses |

```verilog
module port_type_rules (
    input  wire       clk,           // must be wire inside — cannot assign
    input  wire [7:0] data_in,

    output wire [7:0] data_out_comb, // driven by assign
    output reg  [7:0] data_out_ff,   // driven by always block

    inout  wire       sda            // bidirectional — must be wire
);
    // Combinational output via continuous assignment
    assign data_out_comb = ~data_in;

    // Sequential output via always block (reg required)
    always @(posedge clk)
        data_out_ff <= data_in;

    // Tri-state driver for inout
    wire drive_en;
    wire [7:0] tx_byte;
    assign sda = drive_en ? tx_byte[0] : 1'bz;

endmodule
```

**Critical rule:** You can never procedurally assign to an `input` port inside the module. Attempting `data_in = 0;` inside an `always` block is a compile error. This enforces the directional contract.

---

### Q4. What is an implicit net declaration? Why is it dangerous and how do you prevent it?

**Answer:**

With the default `` `default_nettype wire `` in effect, any identifier used as a net (in a continuous assignment or port connection) that has not been explicitly declared is silently created as a 1-bit wire. This converts typos into new nets instead of compile errors.

```verilog
// With default_nettype wire (the default):
module dangerous_example;
    reg [7:0] data;
    wire [7:0] result;

    // 'resuIt' (capital I, not lowercase l) is a typo
    // Verilog creates a new 1-bit implicit wire named 'resuIt'
    // 'result' remains undriven (stuck at z/x in simulation)
    assign resuIt = data;  // compiles silently — catastrophic bug
endmodule
```

**The fix:**

```verilog
`default_nettype none   // Put at top of every file

module safe_example;
    reg [7:0] data;
    wire [7:0] result;

    assign resuIt = data;  // NOW: compile error — 'resuIt' undeclared
    assign result = data;  // correct
endmodule

`default_nettype wire   // Optionally restore at end of file
```

**Industry practice:** `` `default_nettype none `` is a mandatory rule at virtually every RTL design team. Many lint tools enforce its presence. The only exception is auto-generated netlists from synthesis tools, which often rely on implicit nets.

---

### Q5. How does named port connection differ from positional port connection? Which should you use?

**Answer:**

```verilog
module full_adder (
    input  wire a,
    input  wire b,
    input  wire cin,
    output wire sum,
    output wire cout
);
    assign sum  = a ^ b ^ cin;
    assign cout = (a & b) | (b & cin) | (a & cin);
endmodule

module top;
    wire p, q, r, s, c;

    // POSITIONAL: order must exactly match the module's port declaration
    // Fragile: if full_adder's port order ever changes, this silently breaks
    full_adder u_pos (p, q, r, s, c);

    // NAMED: each port is explicitly identified — order in instantiation is irrelevant
    // Robust: refactoring full_adder's port order does not break this
    full_adder u_named (
        .a   (p),
        .b   (q),
        .cin (r),
        .sum (s),
        .cout(c)
    );

    // Named also allows explicitly unconnected outputs
    full_adder u_tied (
        .a   (p),
        .b   (q),
        .cin (1'b0),  // input tied to constant
        .sum (s),
        .cout()       // output explicitly left open
    );
endmodule
```

**Rule:** Always use named connections in RTL. Positional connections are acceptable only in throwaway testbenches or when the module has a single port. All major coding standards (Cummings, Intel, AMD/Xilinx internal guidelines) mandate named connections.

---

### Q6. What is a top-level module? How does it differ from a testbench top?

**Answer:**

A top-level module is never instantiated by any other module in the design hierarchy. There are two types:

**Synthesis top-level:** All ports map to physical chip I/O pins.

```verilog
// Chip top — ports become physical pins
module chip_top (
    input  wire        clk_in,   // pad connects to external oscillator
    input  wire        rst_n,
    input  wire [7:0]  gpio_in,
    output wire [7:0]  gpio_out,
    inout  wire        i2c_sda,
    output wire        i2c_scl
);
    core_logic u_core (
        .clk     (clk_in),
        .rst_n   (rst_n),
        .data_in (gpio_in),
        .data_out(gpio_out)
    );
    i2c_controller u_i2c (
        .clk(clk_in), .rst_n(rst_n),
        .sda(i2c_sda), .scl(i2c_scl)
    );
endmodule
```

**Simulation top-level (testbench):** Has no ports — it drives all signals internally.

```verilog
// Testbench top — no ports
module tb_chip_top;
    reg        clk_in;
    reg        rst_n;
    reg  [7:0] gpio_in;
    wire [7:0] gpio_out;
    wire       i2c_sda, i2c_scl;

    // Clock generation
    initial clk_in = 0;
    always #5 clk_in = ~clk_in;  // 100 MHz

    // Instantiate DUT
    chip_top dut (
        .clk_in  (clk_in),
        .rst_n   (rst_n),
        .gpio_in (gpio_in),
        .gpio_out(gpio_out),
        .i2c_sda (i2c_sda),
        .i2c_scl (i2c_scl)
    );

    initial begin
        rst_n = 0;
        gpio_in = 0;
        #20 rst_n = 1;
        // ... stimulus
        $finish;
    end
endmodule
```

**Interview tip:** Be prepared to explain why a testbench has no ports — it models the environment, not a hardware block.

---

### Q7. What happens when an input port is left unconnected during instantiation?

**Answer:**

Leaving an input port unconnected is a warning-level issue. The unconnected input sees the value `z` (high-impedance).

```verilog
module dut (
    input wire clk,
    input wire enable,   // if unconnected, sees 'z'
    input wire [7:0] data
);
    // enable = z in simulation
    // Most gates propagate z as x: if (enable) -> evaluates as x -> unpredictable behavior
endmodule

module bad_top;
    wire clk, [7:0] data_bus;

    // enable is unconnected — will be z, likely propagates as x
    dut u_bad (.clk(clk), .data(data_bus));  // enable missing
endmodule

module good_top;
    wire clk;
    wire [7:0] data_bus;

    // Unused input is explicitly tied to a safe constant
    dut u_good (
        .clk   (clk),
        .enable(1'b1),      // always enabled — intentional tie
        .data  (data_bus)
    );
endmodule
```

**Rule:** Never leave an input unconnected. Tie unused inputs to the safest constant (`1'b0` for enables, `1'b0` for data buses). Document the reason with a comment. Lint tools flag unconnected inputs as errors.

---

### Q8. What is hierarchical path notation and when is it used?

**Answer:**

Hierarchical path notation uses dot-separated instance names to reference signals deep in the design hierarchy: `top.instance.sub_instance.signal`.

```verilog
module flop (input clk, input d, output reg q);
    always @(posedge clk) q <= d;
endmodule

module pipe (input clk, input [7:0] d, output [7:0] q);
    wire [7:0] mid;
    flop s0 [7:0] (.clk(clk), .d(d),   .q(mid));
    flop s1 [7:0] (.clk(clk), .d(mid), .q(q));
endmodule

module tb;
    reg clk;
    reg [7:0] d_in;
    wire [7:0] q_out;

    pipe dut (.clk(clk), .d(d_in), .q(q_out));

    initial begin
        // Force an internal signal using hierarchical path — simulation only
        force tb.dut.s0[3].q = 1'b1;   // force bit 3 of stage 0 output

        // Monitor an internal signal
        $monitor("mid=%b", tb.dut.mid);

        // Read internal signal value in an expression
        if (tb.dut.mid[0] === 1'bx) $display("WARNING: x on mid[0]");
    end
endmodule
```

**Uses of hierarchical paths:**
- Simulation: `$monitor`, `$display`, `force/release`, waveform probing
- Formal verification: accessing internal state
- NOT synthesizable — synthesis tools only see the ports

---

### Q9. How do you instantiate a module using a generate loop?

**Answer:**

`generate` blocks allow iterative or conditional instantiation at elaboration time. The `genvar` loop variable is resolved at compile time, producing a static hierarchy.

```verilog
module full_adder (
    input  wire a, b, cin,
    output wire sum, cout
);
    assign sum  = a ^ b ^ cin;
    assign cout = (a & b) | (b & cin) | (a & cin);
endmodule

module ripple_adder #(parameter N = 8) (
    input  wire [N-1:0] a, b,
    input  wire         cin,
    output wire [N-1:0] sum,
    output wire         cout
);
    wire [N:0] carry;
    assign carry[0] = cin;
    assign cout     = carry[N];

    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : fa_stage
            full_adder fa_inst (
                .a   (a[i]),
                .b   (b[i]),
                .cin (carry[i]),
                .sum (sum[i]),
                .cout(carry[i+1])
            );
        end
    endgenerate
endmodule
```

**Instance naming:** Each generated instance gets a hierarchical name incorporating the loop variable. For `N=4`:
- `fa_stage[0].fa_inst`
- `fa_stage[1].fa_inst`
- `fa_stage[2].fa_inst`
- `fa_stage[3].fa_inst`

These names can be used in hierarchical path references during simulation.

---

### Q10. What is port coercion? What are the rules for width mismatches?

**Answer:**

When the net connected to a port differs in width from the port declaration, Verilog silently coerces:

```verilog
module narrow (input wire [3:0] in_port, output wire [3:0] out_port);
    assign out_port = in_port;
endmodule

module top;
    wire [7:0] wide  = 8'hAB;   // 1010_1011
    wire [1:0] slim  = 2'b10;
    wire [7:0] wide_recv;
    wire [1:0] slim_recv;

    // 8-bit -> 4-bit input: upper nibble is SILENTLY DROPPED
    // in_port receives wide[3:0] = 4'hB only
    narrow u1 (.in_port(wide), .out_port(wide_recv));
    // wide_recv[3:0] = out_port, wide_recv[7:4] = z (undriven)

    // 2-bit -> 4-bit input: ZERO EXTENDED to 4'b0010
    narrow u2 (.in_port(slim), .out_port(slim_recv));
    // slim_recv gets only out_port[1:0]
endmodule
```

**Width mismatch rules:**
- Narrower signal to wider port: zero-padded on the MSB side
- Wider signal to narrower port: MSBs are truncated (silently!)
- Both are legal Verilog but generate lint warnings

**Best practice:** Always match widths exactly or use explicit bit-selects to document the intent: `narrow_mod(.in_port(wide[3:0]), ...)`.

---

## Intermediate

### Q11. What is the `.*` port connection shorthand? When is it appropriate?

**Answer:**

SystemVerilog's `.*` automatically connects all ports to identically-named signals in the instantiating scope:

```verilog
module adder (
    input  wire [7:0] a,
    input  wire [7:0] b,
    output wire [7:0] sum,
    input  wire       clk
);
    // ...
endmodule

module top;
    wire [7:0] a, b, sum;
    wire       clk;

    // .* connects all ports to same-named local signals
    adder u1 (.*);
    // Equivalent to: adder u1 (.a(a), .b(b), .sum(sum), .clk(clk));

    // .name shorthand: connect individual port to same-named signal
    wire [7:0] result;
    adder u2 (.a, .b, .sum(result), .clk);
    // .a is shorthand for .a(a); .sum(result) must be explicit
endmodule
```

**When to use `.*`:**
- Acceptable in testbenches where the DUT's ports are specifically named to match testbench signals
- Prohibited in RTL by most coding standards
- Risk: if a new port is added to the submodule, it is silently left unconnected (input floats to z, output ignored)

---

### Q12. How does parameter passing interact with port widths?

**Answer:**

```verilog
module shift_reg #(
    parameter WIDTH = 8,
    parameter DEPTH = 4
) (
    input  wire             clk,
    input  wire [WIDTH-1:0] d_in,
    output wire [WIDTH-1:0] d_out
);
    reg [WIDTH-1:0] pipe [0:DEPTH-1];
    integer k;

    always @(posedge clk) begin
        pipe[0] <= d_in;
        for (k = 1; k < DEPTH; k = k + 1)
            pipe[k] <= pipe[k-1];
    end
    assign d_out = pipe[DEPTH-1];
endmodule

module top;
    wire [15:0] wide_in, wide_out;
    wire [3:0]  narrow_in, narrow_out;
    wire        clk;

    // Named parameter override — both WIDTH and DEPTH specified
    shift_reg #(.WIDTH(16), .DEPTH(8)) u_wide (
        .clk  (clk),
        .d_in (wide_in),
        .d_out(wide_out)
    );

    // Partial override — DEPTH uses default (4), WIDTH overridden
    shift_reg #(.WIDTH(4)) u_narrow (
        .clk  (clk),
        .d_in (narrow_in),
        .d_out(narrow_out)
    );
endmodule
```

**Key point:** Port widths are computed from the parameter values at elaboration time. Each unique combination of parameter values produces a distinct elaborated instance with its own port widths. Connecting wrong-width signals to a parameterized module after override is the same width-mismatch risk as with fixed-width modules.

---

### Q13. What is `defparam` and why should you never use it?

**Answer:**

`defparam` overrides a module parameter by specifying a hierarchical path to the instance. It was introduced in Verilog-1995 and deprecated in Verilog-2001.

```verilog
module counter #(parameter WIDTH = 4) (
    input  wire clk,
    output reg [WIDTH-1:0] count
);
    always @(posedge clk) count <= count + 1;
endmodule

// LEGACY (NEVER DO THIS):
module top_bad;
    counter u_ctr (.clk(clk), .count(cnt));
    defparam u_ctr.WIDTH = 8;  // Overrides WIDTH after instantiation
endmodule

// CORRECT (DO THIS):
module top_good;
    counter #(.WIDTH(8)) u_ctr (.clk(clk), .count(cnt));
endmodule
```

**Why `defparam` is forbidden:**
1. Action-at-a-distance: the override can appear anywhere in the file or in a completely different file
2. Tool-dependent: elaboration order affects which override wins when multiple defparams target the same parameter
3. Synthesis tool support is incomplete — some tools silently ignore defparam
4. It was removed from the IEEE 1800 (SystemVerilog) standard

---

### Q14. What are the rules for connecting a module's output port to a reg in the parent?

**Answer:**

This is a common source of confusion. An output port cannot be directly connected to a `reg` in the parent module in the port connection list. The parent-side connection must always be a `wire`.

```verilog
module dut (output wire [7:0] result);
    assign result = 8'hAA;
endmodule

module top;
    reg  [7:0] my_reg;   // reg in parent
    wire [7:0] my_wire;  // wire in parent

    // ILLEGAL: cannot connect output to reg in port connection
    // dut u1 (.result(my_reg));  // compile error

    // CORRECT: connect output to wire
    dut u2 (.result(my_wire));

    // If you need the value in a reg, sample it in an always block
    always @(posedge clk)
        my_reg <= my_wire;
endmodule
```

**Mnemonic:** Think of nets as wires and regs as variables. Port connections describe physical wire connections — you can connect a wire to another wire, or assign the wire's value to a variable in a procedural block. But you cannot have a port connection "write into" a reg.

---

### Q15. How do you handle mixed-width buses when connecting to a module with a parameterized port?

**Answer:**

Always use explicit slices and extension macros/functions rather than relying on implicit coercion:

```verilog
module accumulator #(parameter W = 8) (
    input  wire         clk,
    input  wire [W-1:0] addend,
    output reg  [W-1:0] sum
);
    always @(posedge clk) sum <= sum + addend;
endmodule

module top;
    wire clk;
    wire [15:0] big_value;
    wire [3:0]  small_value;
    wire [7:0]  result8;

    // 16-bit signal to 8-bit port: IMPLICIT TRUNCATION — dangerous
    accumulator #(.W(8)) u_bad  (.clk(clk), .addend(big_value),        .sum(result8));

    // Explicit slice — intent is clear, no silent truncation
    accumulator #(.W(8)) u_good (.clk(clk), .addend(big_value[7:0]),   .sum(result8));

    // 4-bit signal to 8-bit port: implicit zero-extension
    // Explicit zero-extension makes intent clear
    accumulator #(.W(8)) u_ext  (.clk(clk), .addend({4'b0, small_value}), .sum(result8));
endmodule
```

---

## Advanced

### Q16. Explain how Verilog resolves multiple drivers on a wire using strength modeling.

**Answer:**

Verilog uses a 4-state, 8-strength model for net resolution. Each driver has both a logic value (0, 1, x, z) and a strength (0=highz through 7=supply).

```verilog
// Standard assign has strength 6 (strong)
wire w;
assign w = a;   // strength 6, value of a
assign w = b;   // strength 6, value of b
// If a=0 and b=1 -> both strength 6, conflict -> w = x
// If a=z and b=1 -> highz (0) vs strong (6), strong wins -> w = 1

// Supply nets override everything
supply1 vdd;     // strength 7, value 1 — cannot be overridden by assign
supply0 gnd;     // strength 7, value 0

// wand and wor resolve multiple drivers without conflict
wand bus_wand;
assign bus_wand = a;  // if a=0, b=1: result = 0 AND 1 = 0 (wired-AND)
assign bus_wand = b;

wor bus_wor;
assign bus_wor = a;   // if a=0, b=1: result = 0 OR 1 = 1 (wired-OR)
assign bus_wor = b;
```

**Resolution table for standard wire with two strength-6 drivers:**

| Driver A | Driver B | Resolved |
|---|---|---|
| 0 | 0 | 0 |
| 1 | 1 | 1 |
| 0 | 1 | x |
| z | 1 | 1 |
| z | z | z |

**When you see x on a wire:** First check if there are multiple non-z drivers. Second, check if any driver is computing x internally (uninitialized register, metastability model, etc.).

---

### Q17. What is the elaboration process in Verilog and how does it differ from compilation?

**Answer:**

**Compilation:** Syntactic and semantic analysis of each source file in isolation. Parameters are noted but not evaluated. Each module's structure is recorded.

**Elaboration:** Starting from the top-level module, the tool recursively instantiates and expands the hierarchy. At each instance:
- Parameter values are substituted
- Port widths are computed
- `generate` blocks are unrolled
- A unique "elaborated instance" is created

```verilog
module delay_line #(parameter STAGES = 4) (
    input  wire clk, data_in,
    output wire data_out
);
    reg [STAGES-1:0] sr;
    always @(posedge clk) sr <= {sr[STAGES-2:0], data_in};
    assign data_out = sr[STAGES-1];
endmodule

module top;
    // Elaboration creates TWO distinct hardware copies:
    //   delay_line__STAGES4 for u_d4
    //   delay_line__STAGES8 for u_d8
    delay_line #(.STAGES(4)) u_d4 (.clk(clk), .data_in(a), .data_out(b));
    delay_line #(.STAGES(8)) u_d8 (.clk(clk), .data_in(a), .data_out(c));
endmodule
```

**Interview point:** If the same parameter value is used multiple times, synthesis tools share the implementation. But if you instantiate with 100 different WIDTH values, you get 100 different hardware implementations. Over-parameterization increases compile time and can produce larger-than-expected designs.

---

### Q18. How does a bidirectional (inout) port work physically in FPGAs vs ASICs?

**Answer:**

**In FPGAs:** Bidirectional I/O is implemented using a dedicated IOBUF primitive that contains a tri-state output driver, an input buffer, and output-enable logic. The synthesis tool automatically infers this when it sees the tri-state pattern.

```verilog
// This RTL pattern:
module fpga_bidir (
    input  wire oe,
    input  wire [7:0] tx_data,
    output reg  [7:0] rx_data,
    inout  wire [7:0] io_pad
);
    assign io_pad = oe ? tx_data : 8'bzzzzzzzz;

    always @(posedge clk)
        rx_data <= io_pad;  // sample when not driving
endmodule

// Maps to IOBUF primitive (Xilinx):
// IOBUF u_iobuf (.IO(io_pad), .O(from_pad), .I(tx_data), .T(~oe));
// (T is output-enable, active-low in Xilinx convention)
```

**In ASICs:** Bidirectional pads are explicit library cells (e.g., `BIDIRBUF`). The RTL tri-state pattern maps to these cells during synthesis. Some ASIC flows prohibit inout inside the core logic and require all bidirectional I/O to be at the chip boundary only.

**Key constraint:** In FPGAs, tri-state buses are only supported at the I/O boundary — internal tri-state assigns are synthesized using multiplexers, not actual high-Z nodes. This means `inout` inside the core of an FPGA design is not truly bidirectional internally.

---

### Q19. What is the SystemVerilog `.name` shorthand and how does it differ from `.*`?

**Answer:**

```verilog
module dut (
    input  wire [7:0] data,
    input  wire       clk,
    input  wire       rst_n,
    output wire [7:0] result,
    output wire       valid
);
endmodule

module top;
    wire [7:0] data, result;
    wire       clk, rst_n, valid;
    wire [7:0] processed;  // different name from 'result'

    // .name shorthand: if local net has same name as port, write just .port_name
    dut u1 (
        .data,              // shorthand for .data(data)
        .clk,               // shorthand for .clk(clk)
        .rst_n,             // shorthand for .rst_n(rst_n)
        .result(processed), // must use explicit form when names differ
        .valid              // shorthand for .valid(valid)
    );

    // .* wildcard: connect ALL ports to matching local names
    // 'processed' has no matching port — result port would be UNCONNECTED
    // dut u2 (.*);  // DANGEROUS: result is unconnected, no error
endmodule
```

**Summary of differences:**

| Feature | `.name` | `.*` |
|---|---|---|
| Scope | Individual port | All ports |
| Unmatched ports | Must be explicit — compiler will error | Silently unconnected |
| New port safety | Safe — new port forces explicit connection | Unsafe — silently unconnected |
| RTL use | Cautiously acceptable | Prohibited in RTL |

---

### Q20. What are the key differences between Verilog's module instantiation and VHDL's component instantiation?

**Answer:**

This question appears in roles where you might work with mixed-language environments (e.g., a Verilog design instantiating a VHDL block via a wrapper).

| Aspect | Verilog | VHDL |
|---|---|---|
| Hierarchy unit | `module` | `entity` + `architecture` |
| Instantiation | Direct by module name | Requires `component` declaration or direct entity instantiation |
| Parameters | `#(.PARAM(val))` | `generic map (PARAM => val)` |
| Port connections | `.port_name(signal)` | `port map (port_name => signal)` |
| Type system | 4-state logic, wire/reg | Strong typed, std_logic_vector |
| Unnamed ports | Positional allowed | Positional allowed |
| Mixed language | Via PLI or tool-specific wrappers | Via tool-specific wrappers |

**Practical implication:** When wrapping a VHDL IP in Verilog for use in a Verilog design (common with third-party IPs), you create a Verilog module that has the same port names as the VHDL entity but the body is empty (a "black box"). The synthesis tool links the actual VHDL implementation.

---

## Quick Reference

| Rule | Detail |
|---|---|
| Always use ANSI style | Direction, type, width in header |
| Always use named connections | `.port(signal)` not positional |
| `default_nettype none` | Mandatory in all RTL files |
| Never leave inputs floating | Tie to safe constant |
| Never use `defparam` | Use `#(.PARAM(val))` |
| Never use `.*` in RTL | Use `.name` or explicit |
| `inout` always wire | Never reg |
| Output in parent must connect to wire | Not reg in port connection |
| Width mismatches are silent | Use explicit slices |
| `generate` uses `genvar` | Compile-time loop variable |
