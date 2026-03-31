# Verilog FSM Design — Interview Preparation

## Topics Covered
Moore vs Mealy machines, one-block/two-block/three-block coding styles, state encoding (binary, one-hot, gray code), `full_case`/`parallel_case` synthesis directives and their dangers, default state handling, registered outputs, safe FSM practices.

---

## Fundamentals

### Q1. What is the difference between a Moore FSM and a Mealy FSM?

**Answer:**

The distinction is in where the output logic depends.

| Property | Moore | Mealy |
|---|---|---|
| Output depends on | State only | State AND current inputs |
| Output changes on | Next clock edge (registered state) | Immediately with inputs (combinational) |
| States needed | Typically more | Typically fewer |
| Glitch risk on outputs | Low (output registered with state) | Higher (output is combinational) |

```verilog
// Moore FSM example: sequence detector for "101"
// Output "detected" is driven only from state.
module moore_101_detector (
    input  clk,
    input  rst_n,
    input  in,
    output detected        // Moore: depends only on state
);
    // State encoding
    localparam S_IDLE = 2'd0,
               S_1    = 2'd1,
               S_10   = 2'd2,
               S_101  = 2'd3;

    reg [1:0] state, next_state;

    // State register
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_IDLE;
        else        state <= next_state;
    end

    // Next-state logic (combinational)
    always @(*) begin
        case (state)
            S_IDLE: next_state = in ? S_1    : S_IDLE;
            S_1:    next_state = in ? S_1    : S_10;
            S_10:   next_state = in ? S_101  : S_IDLE;
            S_101:  next_state = in ? S_1    : S_10;   // overlap: reset to S_10 on 0
            default: next_state = S_IDLE;
        endcase
    end

    // Output logic: Moore — state only
    assign detected = (state == S_101);
endmodule

// -------------------------------------------------------
// Mealy FSM equivalent — one fewer state needed
// Output is combinational — asserted in the same cycle as the triggering input
module mealy_101_detector (
    input  clk,
    input  rst_n,
    input  in,
    output detected        // Mealy: depends on state AND in
);
    localparam S_IDLE = 2'd0,
               S_1    = 2'd1,
               S_10   = 2'd2;

    reg [1:0] state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        case (state)
            S_IDLE: next_state = in ? S_1    : S_IDLE;
            S_1:    next_state = in ? S_1    : S_10;
            S_10:   next_state = in ? S_IDLE : S_IDLE; // detected fires via output
            default: next_state = S_IDLE;
        endcase
    end

    // Mealy output: function of state AND in
    assign detected = (state == S_10) && in;
endmodule
```

**When to choose each:**
- Moore: preferred for synthesis because outputs are registered (glitch-free). Use when output timing can tolerate one extra clock cycle of latency.
- Mealy: use when you need the output in the same cycle as the triggering condition, or when reducing state count matters. Always register Mealy outputs at the boundary if driving other synchronous logic.

---

### Q2. What are the three FSM coding styles (one-block, two-block, three-block)?

**Answer:**

These refer to how you partition the state register, next-state logic, and output logic across `always` blocks.

```verilog
// ==========================================================
// Style 1: ONE-BLOCK (state + next-state + output in one always)
// Pros: Compact. Cons: Hard to read, outputs registered (may be unwanted).
// ==========================================================
module fsm_one_block (
    input  clk, rst_n, in,
    output reg out
);
    localparam A = 1'b0, B = 1'b1;
    reg state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= A;
            out   <= 1'b0;
        end else begin
            case (state)
                A: begin
                    out   <= 1'b0;
                    state <= in ? B : A;
                end
                B: begin
                    out   <= 1'b1;   // registered output — one cycle latency
                    state <= in ? B : A;
                end
                default: begin
                    state <= A;
                    out   <= 1'b0;
                end
            endcase
        end
    end
endmodule

// ==========================================================
// Style 2: TWO-BLOCK (state register + combined next-state/output)
// Pros: Fewer blocks. Cons: Outputs are combinational — risk of glitches.
// ==========================================================
module fsm_two_block (
    input  clk, rst_n, in,
    output reg out
);
    localparam A = 1'b0, B = 1'b1;
    reg state, next_state;

    // Block 1: state register (sequential)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= A;
        else        state <= next_state;
    end

    // Block 2: next-state and output (combinational)
    always @(*) begin
        // Default assignments prevent latches
        next_state = state;
        out        = 1'b0;
        case (state)
            A: begin
                out        = 1'b0;
                next_state = in ? B : A;
            end
            B: begin
                out        = 1'b1;   // combinational output
                next_state = in ? B : A;
            end
            default: next_state = A;
        endcase
    end
endmodule

// ==========================================================
// Style 3: THREE-BLOCK (recommended by Clifford Cummings)
// Block 1: state register (sequential)
// Block 2: next-state logic (combinational)
// Block 3: output logic (combinational OR separate registered block)
// Pros: Cleanest separation of concerns; easiest to read, review, modify.
// ==========================================================
module fsm_three_block (
    input  clk, rst_n, in,
    output out
);
    localparam A = 1'b0, B = 1'b1;
    reg state, next_state;

    // Block 1: State register
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= A;
        else        state <= next_state;
    end

    // Block 2: Next-state logic
    always @(*) begin
        case (state)
            A:       next_state = in ? B : A;
            B:       next_state = in ? B : A;
            default: next_state = A;
        endcase
    end

    // Block 3: Output logic (Moore — combinational from state)
    assign out = (state == B);
endmodule
```

**Industry recommendation:** Use the three-block style. It is the most widely used style in production RTL because each concern is isolated. Next-state logic and output logic can be reviewed independently. Synthesis tools also handle this style most predictably.

---

### Q3. What are the common state encoding schemes and when do you use each?

**Answer:**

```verilog
// BINARY ENCODING — minimal flip-flops, more decode logic
// Good for ASIC where flip-flops are expensive relative to LUTs
// log2(N) flip-flops for N states
localparam [1:0]
    S_IDLE = 2'b00,
    S_A    = 2'b01,
    S_B    = 2'b10,
    S_C    = 2'b11;

// ONE-HOT ENCODING — one flip-flop per state, minimal decode
// Good for FPGA (many flip-flops, LUT-based decode is fast)
// N flip-flops for N states, but next-state logic is simpler
localparam [3:0]
    S_IDLE = 4'b0001,
    S_A    = 4'b0010,
    S_B    = 4'b0100,
    S_C    = 4'b1000;

// GRAY CODE ENCODING — adjacent states differ by only one bit
// Useful for power reduction (fewer simultaneous transitions)
// Also used where state is sampled asynchronously (though FSMs rarely need this)
localparam [1:0]
    S_IDLE = 2'b00,
    S_A    = 2'b01,
    S_B    = 2'b11,  // gray: 00->01->11->10
    S_C    = 2'b10;
```

| Encoding | Flip-flops | Decode logic | Best for |
|---|---|---|---|
| Binary | log2(N) | More LUTs | ASIC, power constrained |
| One-hot | N | Minimal | FPGA |
| Gray code | log2(N) | Moderate | Low power, specific CDC uses |

**FPGA synthesis tools** often override your encoding and apply one-hot automatically via synthesis attributes. You can force a specific encoding:
```verilog
// Synopsys / Design Compiler:
// synthesis translate_off ... translate_on
// (* fsm_encoding = "one_hot" *) reg [3:0] state;

// Xilinx Vivado attribute:
(* fsm_encoding = "sequential" *) reg [1:0] state;
```

---

### Q4. What is the danger of `full_case` and `parallel_case` synthesis directives?

**Answer:**

These are Synopsys synthesis pragmas that can cause **simulation vs. synthesis mismatches** — one of the most dangerous bugs in RTL design.

```verilog
// full_case: tells synthesis that all possible input combinations are covered,
//            even if the Verilog code does not enumerate all cases.
//            Synthesis removes the "catch-all" latch/mux.
//            Risk: if an uncovered state occurs in simulation, the simulator
//            models undefined behavior, but synthesis produced different logic.

// parallel_case: tells synthesis all case items are mutually exclusive,
//                allowing a priority-encoding mux to become a balanced mux tree.
//                Risk: if items ARE NOT mutually exclusive, simulation shows
//                one branch winning (first match), synthesis shows different logic.

// BAD PRACTICE: using pragmas to paper over incomplete case statements
module bad_full_case (
    input      [1:0] sel,
    input      [3:0] a, b, c,
    output reg [3:0] out
);
    // synthesis full_case parallel_case
    always @(*) begin
        case (sel)
            2'b00: out = a;
            2'b01: out = b;
            2'b10: out = c;
            // 2'b11 NOT HANDLED. Simulation: out holds old value (latch).
            // With full_case pragma: synthesis treats 2'b11 as don't care — no latch.
            // Simulation and synthesis disagree! If sel==2'b11 occurs, chaos.
        endcase
    end
endmodule

// GOOD PRACTICE: always include a default case
module good_default_case (
    input      [1:0] sel,
    input      [3:0] a, b, c,
    output reg [3:0] out
);
    always @(*) begin
        case (sel)
            2'b00:   out = a;
            2'b01:   out = b;
            2'b10:   out = c;
            default: out = 4'b0;  // explicit — simulation and synthesis agree
        endcase
    end
endmodule
```

**Rule:** Never use `full_case`/`parallel_case` to compensate for incomplete case statements. Instead, write complete case statements with explicit defaults. These pragmas are occasionally valid for performance optimization of truly complete, truly non-overlapping cases — but require careful review.

---

### Q5. How do you write a safe FSM that cannot get stuck in an undefined state?

**Answer:**

```verilog
// A "stuck state" occurs when glitches, power-up conditions, or
// simulation initialization leave the FSM in a state not in your
// state table. The machine then hangs forever.

module safe_fsm (
    input  clk,
    input  rst_n,
    input  go,
    output reg done
);
    localparam [2:0]
        IDLE  = 3'd0,
        FETCH = 3'd1,
        EXEC  = 3'd2,
        WRITE = 3'd3,
        DONE  = 3'd4;

    reg [2:0] state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = IDLE;  // Safe default — always assigns next_state.
        done       = 1'b0;  // Default output.

        case (state)
            IDLE:  next_state = go ? FETCH : IDLE;
            FETCH: next_state = EXEC;
            EXEC:  next_state = WRITE;
            WRITE: next_state = DONE;
            DONE: begin
                done       = 1'b1;
                next_state = IDLE;
            end
            // All other states (3'd5, 3'd6, 3'd7) fall through to the
            // default next_state = IDLE assigned above — safe recovery.
            default: next_state = IDLE;
        endcase
    end
endmodule

// Key principles for a stuck-state-safe FSM:
// 1. Assign next_state a safe default BEFORE the case statement.
// 2. Include an explicit default branch in every case statement.
// 3. Use synchronous or asynchronous reset to force a known initial state.
// 4. For one-hot encoding, add a check/recovery mechanism if all bits are 0.
```

---

## Intermediate

### Q6. Show a complete three-block Moore FSM for a traffic light controller (NSEW axes, two-phase).

**Answer:**

```verilog
// Two-phase traffic light: NS green, then EW green.
// Timer-based: external timer_done input signals phase end.
module traffic_light (
    input  clk,
    input  rst_n,
    input  timer_done,       // high for one cycle when current phase timer expires
    output reg ns_green,     // North-South green
    output reg ew_green,     // East-West green
    output reg ns_yellow,
    output reg ew_yellow
);
    localparam [1:0]
        NS_GREEN  = 2'd0,
        NS_YELLOW = 2'd1,
        EW_GREEN  = 2'd2,
        EW_YELLOW = 2'd3;

    reg [1:0] state, next_state;

    // Block 1: State register
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= NS_GREEN;
        else        state <= next_state;
    end

    // Block 2: Next-state logic
    always @(*) begin
        case (state)
            NS_GREEN:  next_state = timer_done ? NS_YELLOW : NS_GREEN;
            NS_YELLOW: next_state = timer_done ? EW_GREEN  : NS_YELLOW;
            EW_GREEN:  next_state = timer_done ? EW_YELLOW : EW_GREEN;
            EW_YELLOW: next_state = timer_done ? NS_GREEN  : EW_YELLOW;
            default:   next_state = NS_GREEN;
        endcase
    end

    // Block 3: Output logic (Moore — depends only on state)
    always @(*) begin
        // Default all off — prevents latch inference
        ns_green  = 1'b0;
        ns_yellow = 1'b0;
        ew_green  = 1'b0;
        ew_yellow = 1'b0;
        case (state)
            NS_GREEN:  ns_green  = 1'b1;
            NS_YELLOW: ns_yellow = 1'b1;
            EW_GREEN:  ew_green  = 1'b1;
            EW_YELLOW: ew_yellow = 1'b1;
            default:   ns_green  = 1'b1; // safe recovery
        endcase
    end
endmodule
```

---

### Q7. How do you register the outputs of an FSM and why is that often desirable?

**Answer:**

Registered outputs eliminate glitches on FSM output signals. Combinational outputs pass through immediately when state changes, and any glitch in next-state logic propagates to the output. Registered outputs are one clock cycle behind the state transition.

```verilog
module fsm_registered_output (
    input  clk,
    input  rst_n,
    input  start,
    output reg busy   // registered output
);
    localparam IDLE = 1'b0, RUN = 1'b1;
    reg state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        case (state)
            IDLE:    next_state = start ? RUN  : IDLE;
            RUN:     next_state = start ? RUN  : IDLE;
            default: next_state = IDLE;
        endcase
    end

    // Registered output: use sequential block, not combinational
    // busy reflects CURRENT state (registered one cycle later than raw state change)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) busy <= 1'b0;
        else        busy <= (next_state == RUN);  // preview next_state for zero latency
        // Alternatively: busy <= (state == RUN); — one cycle later
    end
endmodule
```

**Tradeoff:** Registered outputs add exactly one cycle of latency between the state transition and the output changing. This is acceptable — and preferred — when the FSM output feeds other synchronous logic.

---

### Q8. What is a Mealy output and how do you prevent glitches on it?

**Answer:**

```verilog
// Mealy outputs depend on the current state AND current inputs.
// If either changes mid-cycle (e.g., asynchronous input), the output glitches.

module mealy_glitch_demo (
    input  clk, rst_n, a, b,
    output mealy_out   // glitch risk
);
    localparam S0 = 1'b0, S1 = 1'b1;
    reg state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S0;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            S0: if (a) next_state = S1;
            S1: if (!a) next_state = S0;
        endcase
    end

    // Mealy output — combinational, glitch-prone
    assign mealy_out = (state == S1) && b;
endmodule

// SOLUTION: Register the Mealy output
module mealy_registered (
    input  clk, rst_n, a, b,
    output reg mealy_out
);
    localparam S0 = 1'b0, S1 = 1'b1;
    reg state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S0;
        else        state <= next_state;
    end

    always @(*) begin
        next_state = state;
        case (state)
            S0: if (a) next_state = S1;
            S1: if (!a) next_state = S0;
        endcase
    end

    // Register the Mealy output to remove glitches
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) mealy_out <= 1'b0;
        else        mealy_out <= (state == S1) && b;
    end
endmodule
```

---

### Q9. What is one-hot encoding and how does it simplify FSM next-state logic?

**Answer:**

In one-hot encoding, exactly one bit is set at any time. N states require N flip-flops.

```verilog
module one_hot_fsm (
    input  clk, rst_n, go, done_signal,
    output active
);
    // One-hot: bit position = state number
    localparam [2:0]
        S_IDLE  = 3'b001,
        S_RUN   = 3'b010,
        S_DONE  = 3'b100;

    reg [2:0] state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
        end else begin
            // Next-state: each bit computed independently using the current bit
            // — no decoder needed, just simple AND/OR of current state bits
            state[0] <= (state[0] & ~go) | state[2];           // IDLE
            state[1] <= (state[0] &  go) | (state[1] & ~done_signal); // RUN
            state[2] <= state[1] & done_signal;                  // DONE
        end
    end

    // One-hot output: single bit check — no decoder
    assign active = state[1];  // equivalent to (state == S_RUN)
endmodule
```

**Why FPGA prefers one-hot:**
- Each state bit drives its own flip-flop directly.
- The decode logic for each bit is a single AND of adjacent bits — maps to one LUT.
- Binary encoding on FPGA still needs the same number of LUTs for decode, but adds a binary decoder.

---

### Q10. How do you implement a Moore FSM for UART receive start-bit detection?

**Answer:**

```verilog
// UART: idle line = 1. Start bit = falling edge (1->0).
// FSM samples the line to confirm the start bit is not a glitch.
module uart_start_detect (
    input  clk,
    input  rst_n,
    input  rx,           // serial input, idle high
    output reg start_detected
);
    localparam [1:0]
        IDLE    = 2'd0,  // line is high (idle)
        SAMPLE1 = 2'd1,  // detected low, wait half bit period (not shown here)
        CONFIRM = 2'd2,  // confirm still low
        STARTED = 2'd3;  // start bit confirmed

    reg [1:0] state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        case (state)
            IDLE:    next_state = (~rx) ? SAMPLE1  : IDLE;
            SAMPLE1: next_state = (~rx) ? CONFIRM  : IDLE;
            CONFIRM: next_state = (~rx) ? STARTED  : IDLE;
            STARTED: next_state = IDLE;  // pulse for one cycle then back to idle
            default: next_state = IDLE;
        endcase
    end

    // Moore output
    always @(*) begin
        start_detected = (state == STARTED);
    end
endmodule
```

---

## Advanced

### Q11. Describe how to implement an FSM with timeout recovery.

**Answer:**

```verilog
// Many real protocols require a timeout: if the slave does not respond
// within N clock cycles, the master FSM must abort and recover.
module fsm_with_timeout #(
    parameter TIMEOUT_CYCLES = 16
) (
    input  clk,
    input  rst_n,
    input  start,
    input  ack,          // acknowledgement from downstream
    output reg req,      // request to downstream
    output reg error     // timeout error
);
    localparam [1:0]
        IDLE    = 2'd0,
        WAIT    = 2'd1,
        DONE    = 2'd2,
        TIMEOUT = 2'd3;

    reg [1:0] state, next_state;
    reg [$clog2(TIMEOUT_CYCLES):0] timer;

    // State register
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    // Timeout counter — runs in WAIT state
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)              timer <= '0;
        else if (state == IDLE)  timer <= '0;
        else                     timer <= timer + 1'b1;
    end

    // Next-state logic
    always @(*) begin
        case (state)
            IDLE:    next_state = start ? WAIT : IDLE;
            WAIT: begin
                if (ack)                          next_state = DONE;
                else if (timer >= TIMEOUT_CYCLES) next_state = TIMEOUT;
                else                              next_state = WAIT;
            end
            DONE:    next_state = IDLE;
            TIMEOUT: next_state = IDLE;
            default: next_state = IDLE;
        endcase
    end

    // Output logic
    always @(*) begin
        req   = (state == WAIT);
        error = (state == TIMEOUT);
    end
endmodule
```

---

### Q12. How does the `casez` or `casex` statement differ from `case`, and what are the pitfalls?

**Answer:**

```verilog
// casez: treats z (and ?) as don't care during comparison
// casex: treats BOTH x and z as don't care during comparison
// case:  exact four-state comparison (0, 1, x, z all distinct)

module casez_example (
    input [3:0] irq,       // interrupt request lines
    output reg [1:0] vec   // encoded interrupt vector
);
    always @(*) begin
        casez (irq)
            4'b1???:  vec = 2'd3;   // bit 3 highest priority
            4'b01??:  vec = 2'd2;
            4'b001?:  vec = 2'd1;
            4'b0001:  vec = 2'd0;
            default:  vec = 2'd0;
        endcase
    end
endmodule

// PITFALL of casex:
// casex also masks x values during simulation comparison.
// If irq contains x (uninitialized), casex will MATCH against it using
// the don't-care rule — your simulation may silently choose the wrong branch.
// casez is safer: it only masks z/?, not x.

// RULE: Prefer casez over casex. Never use casex in production RTL.
// Use '?' instead of 'z' in casez patterns for clarity:
// 4'b1??? is preferred over 4'b1zzz
```

---

### Q13. How do you encode and detect illegal states in a one-hot FSM?

**Answer:**

```verilog
module one_hot_with_recovery (
    input  clk,
    input  rst_n,
    input  go,
    output reg active,
    output reg fsm_error  // asserted if illegal state detected
);
    localparam [2:0]
        S0 = 3'b001,
        S1 = 3'b010,
        S2 = 3'b100;

    reg [2:0] state;

    // Count the number of set bits — should always be exactly 1 for one-hot
    wire [1:0] popcount = state[0] + state[1] + state[2];
    wire illegal_state  = (popcount != 2'd1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n || illegal_state) begin
            state     <= S0;  // recover to known-good state
            fsm_error <= illegal_state && !rst_n;
        end else begin
            case (1'b1)    // case on the true bit — one-hot decode
                state[0]: state <= go ? S1 : S0;
                state[1]: state <= S2;
                state[2]: state <= S0;
                default:  state <= S0;
            endcase
            fsm_error <= 1'b0;
        end
    end

    assign active = state[1];
endmodule
```

---

### Q14. What is the difference between `case (1'b1)` and a normal `case` for one-hot FSMs?

**Answer:**

`case (1'b1)` is a technique where the case expression is the constant `1`, and each case item is one bit of the one-hot state vector. Whichever state bit is currently high will match.

```verilog
reg [3:0] state;  // one-hot

// Standard approach — requires explicit decode
case (state)
    4'b0001: /* IDLE  */ ...;
    4'b0010: /* FETCH */ ...;
    4'b0100: /* EXEC  */ ...;
    4'b1000: /* DONE  */ ...;
endcase

// case(1'b1) approach — directly tests each bit
// Cleaner and naturally expresses one-hot intent
case (1'b1)
    state[0]: /* IDLE  */ ...;
    state[1]: /* FETCH */ ...;
    state[2]: /* EXEC  */ ...;
    state[3]: /* DONE  */ ...;
    default:  /* recovery */ ...;
endcase
```

**Note:** The `case(1'b1)` style is implicitly parallel (priority encoded by the simulator if multiple bits are set). Adding `parallel_case` pragma here is legitimate because one-hot guarantees mutual exclusivity — but the default catch-all still handles the illegal case.

---

### Q15. How would you design an FSM for a simple AXI handshake (valid/ready)?

**Answer:**

```verilog
// AXI-Stream handshake: transfer occurs when valid AND ready are both high.
// A source holds valid until the transfer completes.
// A sink asserts ready when it can accept data.
module axi_stream_master (
    input  clk,
    input  rst_n,
    input  start,          // trigger new transfer
    input  m_ready,        // downstream ready
    output reg m_valid,    // data valid
    output reg [7:0] m_data,
    output reg done
);
    localparam [1:0]
        IDLE     = 2'd0,
        SENDING  = 2'd1,
        COMPLETE = 2'd2;

    reg [1:0] state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        case (state)
            IDLE:     next_state = start    ? SENDING  : IDLE;
            SENDING:  next_state = m_ready  ? COMPLETE : SENDING; // wait for ready
            COMPLETE: next_state = IDLE;
            default:  next_state = IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            m_valid <= 1'b0;
            m_data  <= 8'h00;
            done    <= 1'b0;
        end else begin
            done    <= (next_state == COMPLETE);
            m_valid <= (next_state == SENDING);
            if (state == IDLE && start)
                m_data <= 8'hAB; // load data when starting
        end
    end
endmodule
```

---

### Q16. What is the recommended approach for FSM reset — synchronous or asynchronous?

**Answer:**

Both are used in industry. The choice affects synthesis and timing analysis:

```verilog
// ASYNCHRONOUS RESET (most common for FPGA, some ASIC flows)
// Pros: immediate reset regardless of clock. Safe for power-on.
// Cons: must use set_false_path or dedicated reset constraints in SDC.
//       Reset removal (de-assertion) must be synchronous to avoid metastability.
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) state <= IDLE;
    else        state <= next_state;
end

// SYNCHRONOUS RESET
// Pros: clean timing analysis — reset path is just another data path.
//       No special SDC constraints needed.
// Cons: reset only takes effect on the next clock edge.
//       Requires clock to be running for reset to work.
always @(posedge clk) begin
    if (!rst_n) state <= IDLE;
    else        state <= next_state;
end

// BEST PRACTICE for asynchronous reset: use a reset synchronizer
// at the chip boundary to ensure synchronous de-assertion.
module reset_synchronizer (
    input  clk,
    input  async_rst_n,   // external asynchronous reset
    output reg sync_rst_n // synchronized reset for internal use
);
    reg rst_meta;
    always @(posedge clk or negedge async_rst_n) begin
        if (!async_rst_n) begin
            rst_meta   <= 1'b0;
            sync_rst_n <= 1'b0;
        end else begin
            rst_meta   <= 1'b1;
            sync_rst_n <= rst_meta;
        end
    end
endmodule
```

---

### Q17. How do you handle the case where multiple inputs can cause a simultaneous state transition (priority handling)?

**Answer:**

```verilog
// When multiple inputs could simultaneously cause transitions,
// you must define explicit priority.
module priority_fsm (
    input  clk, rst_n,
    input  err,     // highest priority
    input  abort,   // second priority
    input  done,    // lowest priority
    output reg [1:0] status
);
    localparam [1:0]
        RUNNING = 2'd0,
        ABORTED = 2'd1,
        ERROR   = 2'd2,
        DONE    = 2'd3;

    reg [1:0] state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= RUNNING;
        else        state <= next_state;
    end

    always @(*) begin
        // Explicit priority: err > abort > done
        // An if-else chain encodes priority; a case with overlapping items does not.
        if (err)         next_state = ERROR;
        else if (abort)  next_state = ABORTED;
        else if (done)   next_state = DONE;
        else             next_state = state;  // hold
    end

    always @(*) begin
        status = state;  // Moore output
    end
endmodule
```

---

### Q18. What is a "Hamming distance" consideration in FSM encoding and why does it matter for reliability?

**Answer:**

Hamming distance is the number of bit positions that differ between two state codes. In binary-encoded FSMs, transitioning between states with Hamming distance > 1 means multiple flip-flops change simultaneously. If one flip-flop updates slightly later than another (due to routing delay differences), there is a window where the FSM is in neither the source nor the destination state — which can cause glitches on combinational outputs.

Gray code encoding guarantees Hamming distance of 1 between all sequential state transitions, eliminating this window. One-hot encoding has very high Hamming distance (two bits change per transition — one goes low, one goes high) but the output decode is a single-bit check so glitches on the decoded output are limited.

For most synchronous FSMs this is not a concern because outputs are sampled only on clock edges. It becomes relevant when FSM outputs drive asynchronous logic or are sampled from a different clock domain — at which point you should register the outputs or use a synchronizer.

---

### Q19. Write a testbench that verifies the Moore 101-sequence detector from Q1.

**Answer:**

```verilog
`timescale 1ns/1ps
module tb_moore_101;
    reg  clk, rst_n, in;
    wire detected;

    moore_101_detector dut (
        .clk(clk), .rst_n(rst_n), .in(in), .detected(detected)
    );

    // Clock: 10 ns period
    initial clk = 0;
    always #5 clk = ~clk;

    // Task: drive one bit and check
    task drive_bit;
        input bit_val;
        input expect_detected;
        begin
            @(negedge clk);       // drive inputs after falling edge
            in = bit_val;
            @(posedge clk);       // wait for rising edge (FSM clocks)
            #1;                   // small settle time
            if (detected !== expect_detected)
                $display("FAIL t=%0t in=%b detected=%b (expected %b)",
                         $time, bit_val, detected, expect_detected);
            else
                $display("PASS t=%0t in=%b detected=%b", $time, bit_val, detected);
        end
    endtask

    initial begin
        $dumpfile("tb_moore_101.vcd");
        $dumpvars(0, tb_moore_101);

        // Reset
        rst_n = 0; in = 0;
        @(posedge clk); @(posedge clk);
        rst_n = 1;

        // Sequence: 1 0 1 — should detect
        drive_bit(1, 0);   // after '1':  S_1,  not yet detected
        drive_bit(0, 0);   // after '10': S_10, not yet detected
        drive_bit(1, 1);   // after '101': S_101, detected!

        // Continue: 0 after detection — overlap
        drive_bit(0, 0);   // back to S_10

        // Overlapping sequence: 1 0 1 again
        drive_bit(1, 1);   // 101 detected again

        // Noise: 1 1 0 1 — no detection until last 1 follows 0
        drive_bit(1, 0);
        drive_bit(1, 0);
        drive_bit(0, 0);
        drive_bit(1, 1);   // detected: 101

        // Reset mid-sequence
        drive_bit(1, 0);
        drive_bit(0, 0);
        @(negedge clk); rst_n = 0;
        @(posedge clk); #1;
        rst_n = 1;
        drive_bit(1, 0);   // should not detect — reset flushed the state

        $display("Simulation complete");
        $finish;
    end
endmodule
```

---

### Q20. What is the "output registered ahead of state" technique and when is it used?

**Answer:**

Instead of registering the state and then computing output combinationally from state, you compute what the output should be for the NEXT state and register that. This gives zero-latency registered outputs — the output changes exactly when the state changes.

```verilog
module zero_latency_registered_output (
    input  clk, rst_n, go,
    output reg active  // registered, zero-latency (no cycle offset)
);
    localparam IDLE = 1'b0, RUN = 1'b1;
    reg state, next_state;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always @(*) begin
        case (state)
            IDLE:    next_state = go ? RUN : IDLE;
            RUN:     next_state = go ? RUN : IDLE;
            default: next_state = IDLE;
        endcase
    end

    // Register the output computed from NEXT STATE (not current state).
    // active transitions glitch-free, same cycle as state transition.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) active <= 1'b0;
        else        active <= (next_state == RUN);  // preview next state
    end
endmodule
```

This pattern is particularly useful for chip-enable or write-enable signals where you need the output stable and glitch-free at exactly the moment the FSM state changes.
