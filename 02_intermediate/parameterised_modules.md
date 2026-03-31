# Verilog Parameterised Modules — Interview Preparation

## Topics Covered
`parameter` vs `localparam`, parameter overriding via `#()` instantiation, `defparam` (legacy and why to avoid it), `generate for`/`generate if`, conditional instantiation, parameter validation with `$fatal`, reusable module design patterns.

---

## Fundamentals

### Q1. What is the difference between `parameter` and `localparam`?

**Answer:**

```verilog
module param_vs_localparam #(
    // PARAMETER: part of the module's interface — can be overridden by the
    // instantiating parent module. Defines the module's customizable attributes.
    parameter DATA_WIDTH = 8,
    parameter DEPTH      = 256
) (
    input  clk,
    input  [DATA_WIDTH-1:0] data_in,
    output [DATA_WIDTH-1:0] data_out
);
    // LOCALPARAM: internal constant — computed from parameters or fixed.
    // Cannot be overridden from outside. Used for derived constants.
    localparam ADDR_WIDTH = $clog2(DEPTH);    // derived from DEPTH
    localparam MAX_COUNT  = (1 << DATA_WIDTH) - 1; // 2^DATA_WIDTH - 1
    localparam VERSION    = 8'hA1;            // fixed internal constant

    // Using localparams prevents instantiating modules from accidentally
    // overriding internal implementation details.
    reg [ADDR_WIDTH-1:0] addr;
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // ... implementation
    assign data_out = mem[addr];
endmodule
```

**Key rules:**
- Use `parameter` for values the user of your module should control (width, depth, mode flags).
- Use `localparam` for derived constants and internal implementation details.
- `localparam` cannot appear in a `#(...)` override list — attempting to override it is a compile error.
- Never use magic numbers in RTL: every constant should be a `parameter` or `localparam`.

---

### Q2. How do you override parameters when instantiating a module?

**Answer:**

There are two styles: named parameter override (preferred) and positional.

```verilog
module counter #(
    parameter WIDTH  = 8,
    parameter WRAP   = 0,   // 0 = saturate, 1 = wrap-around
    parameter RESET_VAL = 0
) (
    input              clk,
    input              rst_n,
    input              en,
    output reg [WIDTH-1:0] count
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            count <= RESET_VAL[WIDTH-1:0];
        else if (en) begin
            if (WRAP)
                count <= count + 1'b1;         // wraps naturally
            else
                count <= (count == {WIDTH{1'b1}}) ? count : count + 1'b1; // saturate
        end
    end
endmodule

module top;
    // Named override (PREFERRED): explicit, order-independent, self-documenting
    counter #(
        .WIDTH(16),
        .WRAP(1),
        .RESET_VAL(100)
    ) u_counter_a (
        .clk(clk), .rst_n(rst_n), .en(en_a), .count(count_a)
    );

    // Positional override (AVOID): fragile — breaks if parameter order changes
    counter #(16, 1, 100) u_counter_b (
        .clk(clk), .rst_n(rst_n), .en(en_b), .count(count_b)
    );

    // Using default parameters — no #() clause needed
    counter u_counter_c (
        .clk(clk), .rst_n(rst_n), .en(en_c), .count(count_c)
    );
    // count_c is 8 bits wide, WRAP=0, RESET_VAL=0
endmodule
```

---

### Q3. What is `defparam` and why is it deprecated?

**Answer:**

`defparam` is a hierarchical path-based parameter override that can modify a parameter anywhere in the design hierarchy from anywhere else.

```verilog
module my_module #(parameter WIDTH = 8) (input [WIDTH-1:0] in, output [WIDTH-1:0] out);
    assign out = in;
endmodule

module tb;
    my_module u_inst (.in(8'hAB), .out());

    // defparam: override a parameter using hierarchical path
    defparam tb.u_inst.WIDTH = 16;  // now u_inst has WIDTH=16
endmodule
```

**Why `defparam` is deprecated and should not be used:**
1. It allows a module to reach into any other module in the hierarchy and change its internal parameters — violates encapsulation.
2. Many modern synthesis tools no longer support it or produce unreliable results.
3. It makes the effective parameter value impossible to determine by reading the instantiation alone — requires a global search.
4. IEEE 1800-2005 (SystemVerilog) effectively deprecated it; IEEE 1800-2012 marks it as obsolescent.

**Always use `#(.PARAM(value))` at the point of instantiation.**

---

### Q4. How does `$clog2` assist parameterised design?

**Answer:**

`$clog2(N)` computes ceiling(log2(N)) — the number of bits needed to represent N unique values. It is evaluated at elaboration time and is essential for deriving address widths from depth parameters.

```verilog
module sync_fifo #(
    parameter DATA_WIDTH = 32,
    parameter DEPTH      = 64   // must be power of 2 for this design
) (
    input                    clk, rst_n,
    input                    wr_en, rd_en,
    input  [DATA_WIDTH-1:0]  din,
    output [DATA_WIDTH-1:0]  dout,
    output                   full,
    output                   empty
);
    // Derive address width from depth — no magic numbers
    localparam ADDR_WIDTH = $clog2(DEPTH);  // DEPTH=64 -> ADDR_WIDTH=6

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_WIDTH:0]   wr_ptr, rd_ptr;   // one extra bit for full/empty distinction

    assign full  = (wr_ptr[ADDR_WIDTH] != rd_ptr[ADDR_WIDTH]) &&
                   (wr_ptr[ADDR_WIDTH-1:0] == rd_ptr[ADDR_WIDTH-1:0]);
    assign empty = (wr_ptr == rd_ptr);
    assign dout  = mem[rd_ptr[ADDR_WIDTH-1:0]];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
        end else begin
            if (wr_en && !full) begin
                mem[wr_ptr[ADDR_WIDTH-1:0]] <= din;
                wr_ptr <= wr_ptr + 1'b1;
            end
            if (rd_en && !empty)
                rd_ptr <= rd_ptr + 1'b1;
        end
    end
endmodule
```

**Important:** `$clog2(0)` is 0 in Verilog. `$clog2(1)` is 0. `$clog2(2)` is 1. Always validate DEPTH >= 2 when using `$clog2(DEPTH)` as an address width.

---

### Q5. How do you use `generate for` to create parameterised structural logic?

**Answer:**

`generate for` instantiates a module or creates logic repeatedly, with the loop variable available at elaboration time.

```verilog
module ripple_carry_adder #(
    parameter WIDTH = 8
) (
    input  [WIDTH-1:0] a,
    input  [WIDTH-1:0] b,
    input              cin,
    output [WIDTH-1:0] sum,
    output             cout
);
    wire [WIDTH:0] carry;
    assign carry[0] = cin;
    assign cout     = carry[WIDTH];

    genvar i;
    generate
        for (i = 0; i < WIDTH; i = i + 1) begin : gen_fa
            // Each generate iteration creates one full_adder instance.
            // The label gen_fa[i] can be used in hierarchical references:
            // e.g., ripple_carry_adder.gen_fa[3].u_fa.sum
            full_adder u_fa (
                .a   (a[i]),
                .b   (b[i]),
                .cin (carry[i]),
                .sum (sum[i]),
                .cout(carry[i+1])
            );
        end
    endgenerate
endmodule

module full_adder (
    input  a, b, cin,
    output sum, cout
);
    assign {cout, sum} = a + b + cin;
endmodule
```

**Hierarchy note:** Each generate block creates a named scope. `gen_fa[0].u_fa`, `gen_fa[1].u_fa`, etc. You can reference these in waveform viewers and with hierarchical paths in testbenches.

---

### Q6. How do you use `generate if` for conditional instantiation?

**Answer:**

`generate if` selects which hardware to elaborate based on parameter values — enabling one module to support multiple operating modes without extra logic overhead.

```verilog
module configurable_alu #(
    parameter WIDTH       = 32,
    parameter USE_MULT    = 1,  // 1 = include multiplier, 0 = no multiplier
    parameter PIPELINE_MULT = 1 // 1 = pipelined multiplier, 0 = combinational
) (
    input              clk,
    input  [WIDTH-1:0] a, b,
    input  [2:0]       op,   // 0=add, 1=sub, 2=and, 3=or, 4=mult
    output reg [WIDTH-1:0] result
);
    // Generate conditional logic based on parameters
    generate
        if (USE_MULT) begin : gen_mult
            if (PIPELINE_MULT) begin : gen_pipe_mult
                // Pipelined multiplier
                reg [WIDTH-1:0] mult_stage1, mult_stage2;
                wire [2*WIDTH-1:0] mult_full = a * b;

                always @(posedge clk) begin
                    mult_stage1 <= mult_full[WIDTH-1:0];
                    mult_stage2 <= mult_stage1;
                end

                always @(*) begin
                    case (op)
                        3'd0: result = a + b;
                        3'd1: result = a - b;
                        3'd2: result = a & b;
                        3'd3: result = a | b;
                        3'd4: result = mult_stage2;  // 2-cycle latency
                        default: result = '0;
                    endcase
                end
            end else begin : gen_comb_mult
                // Combinational multiplier
                always @(*) begin
                    case (op)
                        3'd0: result = a + b;
                        3'd1: result = a - b;
                        3'd2: result = a & b;
                        3'd3: result = a | b;
                        3'd4: result = (a * b)[WIDTH-1:0];
                        default: result = '0;
                    endcase
                end
            end
        end else begin : gen_no_mult
            // No multiplier at all — op=4 returns 0
            always @(*) begin
                case (op)
                    3'd0: result = a + b;
                    3'd1: result = a - b;
                    3'd2: result = a & b;
                    3'd3: result = a | b;
                    default: result = '0;
                endcase
            end
        end
    endgenerate
endmodule
```

---

### Q7. How do you validate parameter values and produce a compile-time error for invalid configurations?

**Answer:**

```verilog
module validated_fifo #(
    parameter DATA_WIDTH = 32,
    parameter DEPTH      = 16
) (
    input                   clk, rst_n, wr_en, rd_en,
    input  [DATA_WIDTH-1:0] din,
    output [DATA_WIDTH-1:0] dout,
    output                  full, empty
);
    // Method 1: $fatal — produces a simulation error at time 0 (elaboration)
    // Most synthesis tools also evaluate these and error out.
    initial begin
        if (DATA_WIDTH < 1 || DATA_WIDTH > 128)
            $fatal(1, "DATA_WIDTH must be between 1 and 128, got %0d", DATA_WIDTH);
        if (DEPTH < 2 || (DEPTH & (DEPTH-1)) != 0)
            $fatal(1, "DEPTH must be a power of 2 >= 2, got %0d", DEPTH);
    end

    // Method 2: generate if with illegal state (older tools)
    generate
        if (DATA_WIDTH < 1) begin
            // Deliberate syntax error forces tool failure
            // This technique predates $fatal support
            ILLEGAL_PARAMETER_DATA_WIDTH_must_be_at_least_1 error();
        end
    endgenerate

    localparam ADDR_WIDTH = $clog2(DEPTH);
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];
    reg [ADDR_WIDTH:0]   wr_ptr, rd_ptr;

    assign full  = ({~wr_ptr[ADDR_WIDTH], wr_ptr[ADDR_WIDTH-1:0]} == rd_ptr);
    assign empty = (wr_ptr == rd_ptr);
    assign dout  = mem[rd_ptr[ADDR_WIDTH-1:0]];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= '0; rd_ptr <= '0;
        end else begin
            if (wr_en && !full)  begin mem[wr_ptr[ADDR_WIDTH-1:0]] <= din; wr_ptr <= wr_ptr + 1'b1; end
            if (rd_en && !empty) rd_ptr <= rd_ptr + 1'b1;
        end
    end
endmodule
```

---

## Intermediate

### Q8. How do you create a parameterised N-bit shift register using `generate`?

**Answer:**

```verilog
// Approach 1: Generate loop for structural pipeline
module shift_register_structural #(
    parameter WIDTH  = 8,
    parameter STAGES = 4
) (
    input              clk, rst_n,
    input  [WIDTH-1:0] d,
    output [WIDTH-1:0] q
);
    // Create STAGES intermediate registers
    reg [WIDTH-1:0] pipe [0:STAGES-1];

    genvar i;
    generate
        for (i = 0; i < STAGES; i = i + 1) begin : gen_stage
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) pipe[i] <= '0;
                else        pipe[i] <= (i == 0) ? d : pipe[i-1];
            end
        end
    endgenerate

    assign q = pipe[STAGES-1];
endmodule

// Approach 2: Behavioral (simpler, equally synthesisable)
module shift_register_behavioral #(
    parameter WIDTH  = 8,
    parameter STAGES = 4
) (
    input              clk, rst_n,
    input  [WIDTH-1:0] d,
    output [WIDTH-1:0] q
);
    reg [WIDTH-1:0] pipe [0:STAGES-1];
    integer k;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (k = 0; k < STAGES; k = k + 1)
                pipe[k] <= '0;
        end else begin
            pipe[0] <= d;
            for (k = 1; k < STAGES; k = k + 1)
                pipe[k] <= pipe[k-1];
        end
    end

    assign q = pipe[STAGES-1];
endmodule
```

---

### Q9. How do you parameterise a module to support both signed and unsigned arithmetic?

**Answer:**

```verilog
module signed_unsigned_adder #(
    parameter WIDTH  = 8,
    parameter SIGNED = 0  // 0 = unsigned, 1 = signed
) (
    input  [WIDTH-1:0]   a, b,
    output [WIDTH:0]     result  // WIDTH+1 bits to capture overflow
);
    generate
        if (SIGNED) begin : gen_signed
            // Verilog signed extension using $signed()
            assign result = $signed({a[WIDTH-1], a}) + $signed({b[WIDTH-1], b});
        end else begin : gen_unsigned
            assign result = {1'b0, a} + {1'b0, b};
        end
    endgenerate
endmodule

// Alternatively, use a type parameter trick (works in SystemVerilog):
// parameter type DATA_T = logic [7:0];
// This is a SystemVerilog feature; in plain Verilog, the generate if approach above
// is the standard solution.
```

---

### Q10. Can parameters be strings or types? What are the limitations?

**Answer:**

In Verilog-2001, parameters are limited to numeric values (integer, real) or string literals. They cannot be arbitrary types.

```verilog
module string_param #(
    parameter MODE = "fast"  // string parameter
) ();
    generate
        if (MODE == "fast") begin : gen_fast
            // fast implementation
        end else if (MODE == "slow") begin : gen_slow
            // slow implementation
        end else begin
            initial $fatal(1, "Unknown MODE: %s", MODE);
        end
    endgenerate
endmodule

// String parameters are compared character by character.
// "fast" and "Fast" are different — case-sensitive.
// Maximum string length is tool-dependent but usually 64+ bytes.

// In SystemVerilog, type parameters are fully supported:
// module typed_container #(parameter type T = logic [7:0]) (input T in, output T out);
//   assign out = in;
// endmodule
// This is NOT valid plain Verilog — requires SystemVerilog (`timescale / `default_nettype).
```

---

### Q11. How does `generate` interact with module hierarchy and waveform debugging?

**Answer:**

Every `generate` block with a label creates a named scope in the hierarchy. This affects how you reference signals in simulation, waveform viewers, and assertions.

```verilog
module top #(parameter N = 4) ();
    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : gen_lane
            // Creates hierarchy: top.gen_lane[0], top.gen_lane[1], ...
            reg [7:0] data_reg;
            always @(posedge clk) data_reg <= data_reg + 1;
        end
    endgenerate
endmodule

// In a waveform viewer, you access:
//   top.gen_lane[0].data_reg
//   top.gen_lane[1].data_reg
//   ...

// In a testbench or assertion, hierarchical references:
//   $display("%h", top.gen_lane[2].data_reg);

// Without a label on the generate block, the hierarchy is unnamed
// and tool-dependent — always label your generate blocks.
```

---

### Q12. Write a parameterised barrel shifter using `generate`.

**Answer:**

```verilog
// Logarithmic barrel shifter: N-bit input, ceil(log2(N)) shift stages
module barrel_shifter #(
    parameter WIDTH = 8   // must be power of 2
) (
    input  [WIDTH-1:0]         data_in,
    input  [$clog2(WIDTH)-1:0] shift_amt,  // shift amount
    input                      shift_left, // 1=left, 0=right
    output [WIDTH-1:0]         data_out
);
    localparam STAGES = $clog2(WIDTH);

    // Intermediate wires between stages
    wire [WIDTH-1:0] stage [0:STAGES];
    assign stage[0] = data_in;

    genvar i;
    generate
        for (i = 0; i < STAGES; i = i + 1) begin : gen_stage
            localparam SHIFT = 1 << i;  // 1, 2, 4, 8, ...

            // If shift_amt bit i is set, rotate by SHIFT positions; else pass through
            assign stage[i+1] = shift_amt[i] ?
                (shift_left ?
                    {stage[i][WIDTH-SHIFT-1:0], stage[i][WIDTH-1:WIDTH-SHIFT]} :  // left
                    {stage[i][SHIFT-1:0], stage[i][WIDTH-1:SHIFT]}                 // right
                ) : stage[i];
        end
    endgenerate

    assign data_out = stage[STAGES];
endmodule
```

---

### Q13. How do you pass parameters to deeply nested module hierarchies?

**Answer:**

Parameters must be passed explicitly at each level of instantiation. There is no "global parameter" mechanism in Verilog (unlike generics in VHDL packages).

```verilog
// Best practice: define a shared parameters package (or header file)
// and use localparam + `include or SystemVerilog packages.

// Verilog-2001 approach: pass-through parameters
module top_level #(
    parameter BUS_WIDTH = 32,
    parameter FIFO_DEPTH = 64
) (
    input clk, rst_n
    // ... ports
);
    // Pass parameters down explicitly
    mid_level #(
        .BUS_WIDTH (BUS_WIDTH),
        .FIFO_DEPTH(FIFO_DEPTH)
    ) u_mid (
        .clk(clk), .rst_n(rst_n)
    );
endmodule

module mid_level #(
    parameter BUS_WIDTH  = 32,
    parameter FIFO_DEPTH = 64
) (
    input clk, rst_n
);
    leaf_module #(
        .WIDTH(BUS_WIDTH),
        .DEPTH(FIFO_DEPTH)
    ) u_leaf (
        .clk(clk), .rst_n(rst_n)
    );
endmodule

module leaf_module #(
    parameter WIDTH = 32,
    parameter DEPTH = 64
) (
    input clk, rst_n
);
    // Actual implementation
endmodule

// SystemVerilog alternative: package with typedefs and parameters
// package bus_pkg;
//   parameter int BUS_WIDTH = 32;
//   typedef logic [BUS_WIDTH-1:0] bus_t;
// endpackage
// import bus_pkg::*;  // available in all modules that import it
```

---

## Advanced

### Q14. What happens when a generate block contains a mix of `if` conditions that are NOT mutually exclusive?

**Answer:**

In Verilog, `generate if`/`generate else` constructs ARE mutually exclusive by definition — they work like an elaboration-time `if-else` chain. Only one branch is elaborated. However, if two separate `generate if` blocks (without `else`) test the same condition, both could be active simultaneously.

```verilog
module gen_if_pitfall #(parameter MODE = 1) ();

    // CORRECT: mutually exclusive (if-else chain)
    generate
        if (MODE == 0) begin : fast_path
            // only this block exists when MODE==0
        end else if (MODE == 1) begin : slow_path
            // only this block exists when MODE==1
        end else begin : default_path
            initial $fatal(1, "Invalid MODE");
        end
    endgenerate

    // DANGEROUS: two independent generate if blocks
    // Both evaluate independently — if MODE==1, gen_a is NOT active but gen_b IS.
    // These do not conflict here, but readability suffers.
    generate
        if (MODE == 0) begin : gen_a
            reg [7:0] fast_reg;
        end
    endgenerate

    generate
        if (MODE == 1) begin : gen_b
            reg [7:0] slow_reg;
        end
    endgenerate
    // The safe rule: always chain mode selection with if-else-if-else in ONE generate block.
endmodule
```

---

### Q15. How do you write a parameterised priority encoder using `generate`?

**Answer:**

```verilog
module priority_encoder #(
    parameter WIDTH = 8  // number of inputs — should be power of 2
) (
    input  [WIDTH-1:0]         request,
    output [$clog2(WIDTH)-1:0] grant,    // binary encoded grant
    output                     valid
);
    // Combinational priority: MSB has highest priority
    reg [$clog2(WIDTH)-1:0] grant_r;
    reg valid_r;

    integer i;
    always @(*) begin
        grant_r = '0;
        valid_r = 1'b0;
        // Iterate from LSB to MSB; later iterations (higher index) overwrite
        for (i = 0; i < WIDTH; i = i + 1) begin
            if (request[i]) begin
                grant_r = i[$clog2(WIDTH)-1:0];
                valid_r = 1'b1;
            end
        end
        // Result: highest set bit wins (MSB priority)
    end

    assign grant = grant_r;
    assign valid = valid_r;
endmodule

// Testbench
module tb_priority_encoder;
    parameter W = 8;
    reg  [W-1:0]         req;
    wire [$clog2(W)-1:0] gnt;
    wire                 vld;

    priority_encoder #(.WIDTH(W)) dut (.request(req), .grant(gnt), .valid(vld));

    initial begin
        $monitor("req=%b grant=%0d valid=%b", req, gnt, vld);
        req = 8'b0000_0000; #10; // no request
        req = 8'b0000_0001; #10; // bit 0
        req = 8'b0000_1001; #10; // bits 0 and 3 — bit 3 wins
        req = 8'b1000_0001; #10; // bits 0 and 7 — bit 7 wins
        req = 8'b1111_1111; #10; // all set — bit 7 wins
        $finish;
    end
endmodule
// Expected: grant=0(no req), 0, 3, 7, 7
```

---

### Q16. What is parameter inheritance and how does it behave with module instances?

**Answer:**

Parameter inheritance does not exist in Verilog — each module instance's parameters are independently determined at elaboration. Two instances of the same module can have completely different parameter values, creating two separate hardware implementations.

```verilog
module adder #(parameter W = 8) (
    input  [W-1:0] a, b,
    output [W:0]   sum
);
    assign sum = {1'b0,a} + {1'b0,b};
endmodule

module system;
    wire [8:0]  sum8;
    wire [16:0] sum16;
    wire [31:0] sum32_a, sum32_b;

    // Three distinct hardware implementations instantiated from one source module
    adder #(.W(8))  u_add8  (.a(8'hAA),  .b(8'h55),  .sum(sum8));
    adder #(.W(16)) u_add16 (.a(16'hF0F0),.b(16'h0F0F),.sum(sum16));
    adder #(.W(32)) u_add32a(.a(32'hDEAD),.b(32'hBEEF),.sum(sum32_a));
    adder #(.W(32)) u_add32b(.a(32'hCAFE),.b(32'hBABE),.sum(sum32_b));
    // u_add32a and u_add32b have the SAME parameters — synthesis may share them
    // or may not, depending on tool and constraints.
endmodule
```

---

### Q17. How do you implement a parameterised crossbar switch using `generate`?

**Answer:**

```verilog
// N-input to N-output crossbar: each output selects from any input
module crossbar #(
    parameter N          = 4,           // number of ports
    parameter DATA_WIDTH = 8
) (
    input  [N*DATA_WIDTH-1:0] data_in,   // N inputs packed
    input  [N*$clog2(N)-1:0] sel,        // N selectors, each $clog2(N) bits
    output [N*DATA_WIDTH-1:0] data_out   // N outputs packed
);
    localparam SEL_WIDTH = $clog2(N);

    genvar out_idx;
    generate
        for (out_idx = 0; out_idx < N; out_idx = out_idx + 1) begin : gen_out
            // Extract this output's selector
            wire [SEL_WIDTH-1:0] this_sel =
                sel[out_idx*SEL_WIDTH +: SEL_WIDTH];

            // Mux: select one of the N inputs
            assign data_out[out_idx*DATA_WIDTH +: DATA_WIDTH] =
                data_in[this_sel*DATA_WIDTH +: DATA_WIDTH];
        end
    endgenerate
endmodule
```

**Note:** The `+:` (indexed part select) operator is extremely useful in parameterised code — `a[base +: width]` selects `width` bits starting at `base`. This avoids awkward `(i+1)*W-1 : i*W` expressions.

---

### Q18. What is the `localparam` scoping rule inside `generate` blocks?

**Answer:**

```verilog
module gen_scope_demo #(parameter N = 4) ();
    genvar i;
    generate
        for (i = 0; i < N; i = i + 1) begin : gen_loop
            // localparam inside a generate loop: each iteration gets its own instance.
            // The value is fixed for that iteration — can reference i.
            localparam STAGE_DELAY = i * 2 + 1;  // 1, 3, 5, 7 for i=0..3

            // This localparam is accessible as:
            // gen_loop[0].STAGE_DELAY == 1
            // gen_loop[1].STAGE_DELAY == 3
            // etc.
            reg [7:0] delay_reg;
            // In simulation you can read gen_loop[2].STAGE_DELAY using $display
        end
    endgenerate

    // localparam outside a generate is module-level scope
    localparam MODULE_CONST = N * 4;
endmodule
```

---

### Q19. How do you write a parameterised module that conditionally adds pipeline registers?

**Answer:**

```verilog
module pipelined_multiplier #(
    parameter A_WIDTH   = 16,
    parameter B_WIDTH   = 16,
    parameter PIPELINE  = 2    // number of pipeline stages (0 = combinational)
) (
    input                       clk, rst_n,
    input  [A_WIDTH-1:0]        a,
    input  [B_WIDTH-1:0]        b,
    input                       valid_in,
    output [A_WIDTH+B_WIDTH-1:0] result,
    output                      valid_out
);
    localparam RESULT_WIDTH = A_WIDTH + B_WIDTH;

    wire [RESULT_WIDTH-1:0] mult_comb = a * b;

    generate
        if (PIPELINE == 0) begin : gen_comb
            // Purely combinational — no registers
            assign result    = mult_comb;
            assign valid_out = valid_in;
        end else begin : gen_pipe
            // Create PIPELINE stages of registers
            reg [RESULT_WIDTH-1:0] pipe_data  [0:PIPELINE-1];
            reg                    pipe_valid [0:PIPELINE-1];
            integer k;

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) begin
                    for (k = 0; k < PIPELINE; k = k + 1) begin
                        pipe_data[k]  <= '0;
                        pipe_valid[k] <= 1'b0;
                    end
                end else begin
                    pipe_data[0]  <= mult_comb;
                    pipe_valid[0] <= valid_in;
                    for (k = 1; k < PIPELINE; k = k + 1) begin
                        pipe_data[k]  <= pipe_data[k-1];
                        pipe_valid[k] <= pipe_valid[k-1];
                    end
                end
            end

            assign result    = pipe_data[PIPELINE-1];
            assign valid_out = pipe_valid[PIPELINE-1];
        end
    endgenerate
endmodule
```

---

### Q20. Write a testbench that instantiates the same module with different parameters and verifies both.

**Answer:**

```verilog
`timescale 1ns/1ps
module tb_multi_param;

    // --- 8-bit instance ---
    reg  [7:0]  a8, b8;
    wire [8:0]  sum8;
    pipelined_multiplier #(.A_WIDTH(4), .B_WIDTH(4), .PIPELINE(0)) u_comb (
        .clk(1'b0), .rst_n(1'b1),
        .a(a8[3:0]), .b(b8[3:0]),
        .valid_in(1'b1), .result(sum8[7:0]), .valid_out()
    );

    // --- Pipelined 16-bit instance ---
    reg         clk, rst_n;
    reg  [15:0] a16, b16;
    wire [31:0] result16;
    wire        vld16;

    pipelined_multiplier #(.A_WIDTH(16), .B_WIDTH(16), .PIPELINE(2)) u_pipe (
        .clk(clk), .rst_n(rst_n),
        .a(a16), .b(b16),
        .valid_in(1'b1), .result(result16), .valid_out(vld16)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    task check_comb;
        input [3:0] x, y;
        input [7:0] expected;
        begin
            a8 = x; b8 = y; #1;
            if (sum8[7:0] !== expected)
                $display("FAIL: %0d*%0d = %0d (expected %0d)", x, y, sum8[7:0], expected);
            else
                $display("PASS: %0d*%0d = %0d", x, y, sum8[7:0]);
        end
    endtask

    initial begin
        // Combinational tests
        check_comb(4'd3,  4'd4,  8'd12);
        check_comb(4'd15, 4'd15, 8'd225);
        check_comb(4'd0,  4'd7,  8'd0);

        // Pipelined tests
        rst_n = 0; a16 = 0; b16 = 0;
        repeat(4) @(posedge clk);
        rst_n = 1;

        @(negedge clk); a16 = 16'd100; b16 = 16'd200;
        repeat(3) @(posedge clk);  // wait for 2-stage pipeline
        #1;
        if (result16 !== 32'd20000)
            $display("FAIL: pipeline 100*200 = %0d (expected 20000)", result16);
        else
            $display("PASS: pipeline 100*200 = 20000");

        $finish;
    end
endmodule
```
