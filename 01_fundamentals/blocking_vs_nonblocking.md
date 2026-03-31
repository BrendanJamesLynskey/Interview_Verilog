# Verilog Blocking vs Nonblocking Assignments — Interview Preparation

## Topics Covered
Blocking (`=`) vs nonblocking (`<=`) assignments, simulation scheduling (active, inactive, NBA, monitor events), race conditions with blocking in sequential logic, Cummings' guidelines, common mistakes and simulation mismatches.

---

## Fundamentals

### Q1. What is the fundamental difference between blocking and nonblocking assignment?

**Answer:**

```verilog
module basic_difference;
    reg a, b, c;

    initial begin
        // BLOCKING ASSIGNMENT (=):
        // Each statement completes before the next begins.
        // RHS evaluated, then LHS updated IMMEDIATELY, then execution continues.
        a = 1;     // a is now 1
        b = a;     // a is 1, so b becomes 1 — sees updated a
        c = b;     // b is 1, so c becomes 1
        // Result: a=1, b=1, c=1
        $display("Blocking: a=%b b=%b c=%b", a, b, c);

        // Reset
        a = 0; b = 0; c = 0;

        // NONBLOCKING ASSIGNMENT (<=):
        // All RHS expressions evaluated using CURRENT values.
        // ALL LHS updates deferred until the end of the time step (NBA region).
        a <= 1;    // RHS=1, scheduled to update a
        b <= a;    // RHS=a=0 (OLD value), scheduled to update b with 0
        c <= b;    // RHS=b=0 (OLD value), scheduled to update c with 0
        // After NBA region: a=1, b=0, c=0
        #1;  // advance time so NBA updates commit
        $display("Nonblocking: a=%b b=%b c=%b", a, b, c);
    end
endmodule
```

**The key mental model:**
- Blocking `=`: read-modify-write happens in-place, sequentially
- Nonblocking `<=`: all reads happen first (using current state), all writes happen after (NBA region)

---

### Q2. What is the Verilog simulation event scheduling model? List the key regions.

**Answer:**

At each simulation time step, Verilog processes events in a defined order across multiple regions:

```
Time T:
  1. ACTIVE region:
     - Evaluate and execute blocking assignments (=)
     - Evaluate RHS of nonblocking assignments (<=)
     - Execute $display tasks
     - Evaluate and update continuous assignments (assign)
     - Execute posedge/negedge detection and trigger events

  2. INACTIVE region:
     - Events scheduled with #0 delay execute here
     - Very rarely used directly

  3. NBA (NonBlocking Assignment update) region:
     - All pending nonblocking assignment LHS updates are committed
     - This may trigger new active events for the next iteration

  4. POSTPONED region:
     - $monitor and $strobe system tasks execute here
     - Values are sampled AFTER all active/NBA events at this time

  Repeat active/NBA cycle until stable, then advance to next time step
```

```verilog
module scheduling_demo;
    reg a, b;

    always @(posedge clk) begin
        a <= 1;       // Step 1 (Active): evaluate RHS=1, schedule LHS update
        b <= a;       // Step 1 (Active): evaluate RHS=a (OLD VALUE), schedule LHS
    end               // Step 3 (NBA): a=1, b=old_a

    // $display fires in Active region — sees values BEFORE NBA commits
    always @(posedge clk)
        $display("In active: a=%b b=%b", a, b);  // sees old values

    // $strobe fires in Postponed region — sees values AFTER NBA commits
    always @(posedge clk)
        $strobe("After NBA: a=%b b=%b", a, b);   // sees new values
endmodule
```

**Interview key point:** `$display` inside an always block triggered at the same time as a nonblocking update may show the OLD value (if the display fires before NBA). Use `$strobe` to see the post-NBA value.

---

### Q3. Why should sequential always blocks use nonblocking assignments? Show the race condition with blocking.

**Answer:**

```verilog
module race_condition_demo;
    reg d, q1, q2;
    reg clk;

    // WRONG: blocking assignments in sequential block
    // These two always blocks race against each other
    always @(posedge clk) begin
        q1 = d;    // blocking: q1 immediately updates
    end

    always @(posedge clk) begin
        q2 = q1;   // sees q1 — is it old or new? UNDEFINED (race)!
    end

    // If u1 fires first: q2 = new q1 (both updated in same cycle) — NOT a FF chain
    // If u2 fires first: q2 = old q1 — correct behavior
    // Verilog standard: order between concurrent always blocks is NONDETERMINISTIC

    // CORRECT: nonblocking assignments eliminate the race
    reg p1, p2;
    always @(posedge clk) begin
        p1 <= d;   // RHS=d (current), update scheduled to NBA
    end

    always @(posedge clk) begin
        p2 <= p1;  // RHS=p1 (CURRENT/OLD value), update scheduled to NBA
    end
    // NBA region: p1 = d, p2 = old_p1
    // This is always a 2-stage pipeline — no race possible

endmodule
```

**The key insight:** Nonblocking assignments guarantee that **all RHS evaluations across all concurrent always blocks** use the values that existed at the beginning of the time step (before any NBA updates). This is why nonblocking eliminates the race.

---

### Q4. State Cummings' guidelines for blocking vs nonblocking assignments.

**Answer:**

Clifford Cummings (DVCon 2000, "Nonblocking Assignments in Verilog Synthesis, Coding Styles That Kill!") established the canonical rules:

**Rule 1:** When modeling sequential logic, use **nonblocking** assignments (`<=`).

```verilog
// Sequential — nonblocking
always @(posedge clk) begin
    a <= b;     // correct
    c <= a;     // correct — always uses old a
end
```

**Rule 2:** When modeling combinational logic in an `always` block, use **blocking** assignments (`=`).

```verilog
// Combinational — blocking
always @(*) begin
    x = y & z;    // correct
    out = x | w;  // correct — sees updated x immediately within this block
end
```

**Rule 3:** When modeling both combinational and sequential logic in the same `always` block, use **nonblocking** assignments (and accept that this style is generally discouraged).

**Rule 4:** Do not mix blocking and nonblocking assignments in the same `always` block.

```verilog
// FORBIDDEN: mixing both in one block
always @(posedge clk) begin
    a = b;    // blocking
    c <= a;   // nonblocking — ILLEGAL by coding standard, unpredictable
end
```

**Rule 5:** Do not make `$strobe` statements with a variable that was assigned using a nonblocking assignment in the same `always` block.

**Rule 6:** Do not use `#0` delays in `always` blocks.

---

### Q5. What is the behavior of this code — shift register or something else?

```verilog
always @(posedge clk) begin
    a = in;
    b = a;
    c = b;
end
```

**Answer:**

This is **NOT** a shift register. With blocking assignments in a sequential block, each statement completes before the next:

```
Execution at posedge clk:
  a = in;   -> a is now in (immediately)
  b = a;    -> b is now a = in (immediately)
  c = b;    -> c is now b = in (immediately)

Result: a = b = c = in — all updated to 'in' in one clock cycle
```

This models **three wires all connected to `in`**, not three pipeline stages.

**The correct shift register:**

```verilog
// Three independent always blocks — correct shift register
always @(posedge clk) a <= in;
always @(posedge clk) b <= a;
always @(posedge clk) c <= b;

// Or equivalently in one always block with nonblocking:
always @(posedge clk) begin
    a <= in;   // RHS=in (old)
    b <= a;    // RHS=a (old)
    c <= b;    // RHS=b (old)
end
// After NBA: a=in, b=old_a, c=old_b — 3-stage pipeline
```

**Interview importance:** This question appears very frequently. Being able to trace through the execution model (blocking vs nonblocking) is a fundamental skill tested at every level.

---

### Q6. When is it acceptable to use a blocking assignment in an `always @(posedge clk)` block?

**Answer:**

There is exactly one widely-accepted exception: **temporary/intermediate variables** that are used only within the same always block and do not exist outside of it.

```verilog
always @(posedge clk) begin
    // Intermediate variable: used only within this block, not a registered output
    // Some teams use blocking for intermediate variables to clarify they are locals
    // Most teams avoid this pattern entirely
    reg [15:0] temp_product;    // declared as a local (SystemVerilog style)

    temp_product = a * b;       // blocking: temp_product is a wire-like variable
    result <= temp_product[15:8]; // nonblocking for the actual output register
end
```

**However, most coding standards prohibit even this.** The cleaner approach is to compute the intermediate result in a separate `always @(*)` or `assign` statement:

```verilog
wire [15:0] product;
assign product = a * b;

always @(posedge clk) begin
    result <= product[15:8];   // clean: only nonblocking in sequential block
end
```

**Definitive rule:** Default to "no blocking assignments ever in `always @(posedge clk)`." Any exception requires explicit justification and team review.

---

### Q7. Show a simulation-synthesis mismatch caused by using blocking assignments in sequential logic.

**Answer:**

```verilog
// Module with blocking in sequential — simulates differently than it synthesizes
module mismatch_example (
    input  wire clk,
    input  wire [7:0] d,
    output reg  [7:0] q1, q2
);
    // WRONG: blocking assignments
    always @(posedge clk) begin
        q1 = d;     // q1 immediately = d
        q2 = q1;    // q2 immediately = new q1 = d
    end

    // SIMULATION: q1 and q2 both update to d in same cycle (no pipeline)
    // SYNTHESIS: tool sees two flip-flops with q1 feeding q2 — 2-stage pipeline!
    // Synthesis IGNORES the blocking order and infers the structural intent
    // Result: simulation says q2=d after 1 cycle; silicon says q2=d after 2 cycles

endmodule

// Correct version — matches simulation AND synthesis:
module correct_example (
    input  wire clk,
    input  wire [7:0] d,
    output reg  [7:0] q1, q2
);
    always @(posedge clk) begin
        q1 <= d;    // nonblocking: q1 gets d after 1 cycle
        q2 <= q1;   // nonblocking: q2 gets old q1 after 1 cycle
    end
    // Simulation: q1=d after 1 cycle, q2=old_q1 after 1 cycle — 2-stage pipeline
    // Synthesis: same — 2 flip-flops, q1 feeds q2
endmodule
```

**This is the most important point:** Blocking assignments in sequential blocks cause simulation to show a single-cycle pass-through while synthesis produces the pipelined hardware. Your simulation passes, but your silicon is broken.

---

### Q8. What does a blocking assignment inside `always @(*)` cause, compared to sequential?

**Answer:**

In a combinational `always @(*)` block, blocking is correct and expected:

```verilog
module blocking_in_comb;
    reg [7:0] a, b, out;

    // CORRECT: blocking in combinational block
    always @(*) begin
        a   = in1 & in2;     // a updates immediately
        b   = a | in3;       // b sees new a — this is combinational chaining
        out = b ^ in4;       // out sees new b
    end
    // This models: out = (((in1 & in2) | in3) ^ in4)
    // Synthesis sees the correct combinational function
    // No flip-flops inferred — pure gates

    // CONTRAST: with nonblocking in combinational
    reg [7:0] x, y, result;
    always @(*) begin
        x      <= in1 & in2;  // WRONG for combinational: creates simulation issues
        y      <= x | in3;    // x is old value (not yet updated) — wrong logic
        result <= y ^ in4;
    end
    // DO NOT use nonblocking in always @(*)

endmodule
```

**Why blocking is correct in combinational blocks:**
- Combinational logic has no concept of "previous cycle" — it is purely function of current inputs
- Blocking sequential evaluation within the block models the correct functional dependencies
- The always block represents a set of equations, not time-sequenced operations
- Synthesis interprets blocking in `@(*)` correctly as combinational equations

---

### Q9. What is a `#0` delay and why is it considered a bad practice?

**Answer:**

A `#0` delay in a procedural block defers execution to the inactive event region, after all active events at the current time have completed.

```verilog
module zero_delay_demo;
    reg a, b;

    // #0 is sometimes used as a "hack" to break races
    always @(posedge clk) begin
        a = 1;
        #0;          // defer remaining block to inactive region
        b = a;       // now sees updated a
    end

    // WHY THIS IS BAD:
    // 1. It is a simulation hack, not a design solution
    // 2. The behavior is poorly specified — multiple #0 blocks have
    //    nondeterministic relative ordering
    // 3. It does not correspond to any synthesizable behavior
    // 4. The correct solution is to use nonblocking assignments

    // CORRECT SOLUTION: use nonblocking
    reg x, y;
    always @(posedge clk) begin
        x <= 1;
        y <= x;    // y gets OLD x — proper pipeline behavior
    end

endmodule
```

**When `#0` might appear legitimately:**
- In testbenches, very rarely, to ensure a driven signal is stable before sampling
- In legacy simulation models

**Rule:** `#0` is a code smell. If you see it in RTL, it signals that blocking assignments were used where nonblocking should have been.

---

### Q10. Trace through this code and determine the values of `x`, `y`, `z` after the posedge clock.

```verilog
reg [7:0] x = 8'd10;
reg [7:0] y = 8'd20;
reg [7:0] z = 8'd30;
reg [7:0] in = 8'd5;

always @(posedge clk) begin
    x <= in;
    y <= x;
    z <= y + x;
end
```

**Answer:**

At the posedge clock:

**Step 1 (Active region) — evaluate all RHS using CURRENT (old) values:**
- `x` RHS: `in` = 5
- `y` RHS: `x` = 10 (old value)
- `z` RHS: `y + x` = 20 + 10 = 30 (both old values)

**Step 2 (NBA region) — commit all LHS updates:**
- `x` = 5
- `y` = 10
- `z` = 30

**After the clock edge:**
- `x` = 5 (was 10)
- `y` = 10 (was 20)
- `z` = 30 (was 30, unchanged this cycle)

**Next clock edge:**
- `x` = in (whatever in is now)
- `y` = 5 (old x)
- `z` = 10 + 5 = 15 (old y + old x)

---

## Intermediate

### Q11. What is the difference between `$display` and `$strobe` in the context of nonblocking assignments?

**Answer:**

```verilog
module display_vs_strobe;
    reg a;

    always @(posedge clk) begin
        a <= ~a;    // nonblocking: a updates in NBA region

        // $display fires in Active region — BEFORE NBA commits
        // Shows OLD value of a
        $display("display: a = %b", a);

        // $strobe fires in Postponed region — AFTER NBA commits
        // Shows NEW value of a
        $strobe("strobe: a = %b", a);
    end

    // Example output (a starts at 0):
    // At posedge clk time 5:
    //   display: a = 0    <- old value (active region)
    //   strobe: a = 1     <- new value (postponed region)
endmodule
```

**System task regions summary:**

| Task | Region | Sees nonblocking updates? |
|---|---|---|
| `$display` | Active | No — sees old value |
| `$write` | Active | No |
| `$strobe` | Postponed | Yes — sees updated value |
| `$monitor` | Postponed | Yes — auto-triggered on change |

**Best practice for testbenches:** Use `$strobe` (or sample signals one `#0` after the clock edge) when you want to see the post-nonblocking-update values. Use `$display` only when you intentionally want to see values before they update.

---

### Q12. What is the "swap idiom" and how does it demonstrate nonblocking safety?

**Answer:**

Swapping two variables without a temporary is only safe with nonblocking:

```verilog
module swap_demo;
    reg [7:0] a = 8'd10;
    reg [7:0] b = 8'd20;

    // WRONG with blocking: requires a temporary variable
    always @(posedge clk) begin
        // a = b;  // a becomes 20
        // b = a;  // b becomes 20 (a is already updated!) — WRONG
    end

    // BLOCKING with temp variable: correct but verbose
    always @(posedge clk) begin
        reg [7:0] temp;
        temp = a;
        a    = b;
        b    = temp;
    end

    // CORRECT with nonblocking: no temporary needed!
    always @(posedge clk) begin
        a <= b;    // RHS = b = 20 (old)
        b <= a;    // RHS = a = 10 (old)
    end
    // After NBA: a=20, b=10 — clean swap, no temporary
endmodule
```

**This is a classic interview question.** The correct answer demonstrates understanding that nonblocking evaluates all RHS before writing any LHS.

---

### Q13. How do nonblocking assignments interact with the generation of registered outputs in an FSM?

**Answer:**

```verilog
// Moore FSM with registered outputs — uses nonblocking throughout
module moore_fsm (
    input  wire clk, rst_n, in,
    output reg  out
);
    localparam IDLE = 2'd0;
    localparam RUN  = 2'd1;
    localparam DONE = 2'd2;

    reg [1:0] state, next_state;

    // State register — nonblocking (sequential)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            state <= IDLE;
        else
            state <= next_state;
    end

    // Next state — combinational, blocking
    always @(*) begin
        next_state = state;   // default: hold
        case (state)
            IDLE: if (in)  next_state = RUN;
            RUN:  if (!in) next_state = DONE;
            DONE:          next_state = IDLE;
        endcase
    end

    // Registered output (Moore — output registered with state)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            out <= 1'b0;
        else
            out <= (next_state == RUN);  // register the NEXT state's output
            // This creates a 1-cycle latency but cleaner timing
    end

endmodule
```

**Registered vs combinational outputs:**
- Registered outputs use nonblocking and are driven by state/next_state
- Combinational outputs use blocking in `always @(*)`
- Registered outputs are preferred for synthesis timing — they remove output logic from the critical path

---

### Q14. What happens to a nonblocking assignment if the block is preempted (by another event) before it completes?

**Answer:**

In Verilog, an always block is **atomic** within a time step — it cannot be preempted mid-execution. All statements in the block run to completion before another always block gets the processor.

```verilog
module atomicity_demo;
    reg [7:0] a, b;

    always @(posedge clk) begin
        a <= 1;          // schedule a=1 for NBA
        // --- at this point, no other always block can run ---
        b <= 2;          // schedule b=2 for NBA
    end
    // Both a and b are scheduled atomically in one pass through this block

    always @(posedge clk) begin
        // This block also runs, but never "in between" the lines above
        // The order between THIS block and the FIRST block is nondeterministic
        // BUT: each block executes atomically
    end

    // After all active events settle, NBA region commits all pending updates
    // a=1 and b=2 are committed together in NBA

endmodule
```

**Key point:** There is no preemption within a single evaluation of an always block. "Preemption" between different always blocks can occur between time steps or between iterations of the active event loop, but each always block evaluation is atomic. This is why the NBA region works correctly — all RHS evaluations complete before any LHS updates.

---

### Q15. How does SystemVerilog's `always_ff`, `always_comb`, and `always_latch` improve on Verilog's `always`?

**Answer:**

SystemVerilog introduced specialized always variants that provide checker semantics:

```verilog
// VERILOG: always @(*) — no enforcement of intent
always @(*) begin
    out = a & b;    // combinational intent
    // No compile-time check — could accidentally create a latch
end

// SYSTEMVERILOG: always_comb — enforces combinational intent
always_comb begin
    out = a & b;    // tool ERRORS if a latch would be created
    // Tool also automatically infers complete sensitivity list
end

// SYSTEMVERILOG: always_ff — enforces flip-flop intent
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)
        q <= 0;
    else
        q <= d;
    // Tool ERRORS if nonblocking is not used
    // Tool ERRORS if the block would synthesize to a latch
end

// SYSTEMVERILOG: always_latch — explicit latch modeling
always_latch begin
    if (enable)
        q = d;      // intentional latch — tool acknowledges this
end
```

**Benefits of always_ff / always_comb:**
1. Tools detect misuse at compile time (latch in always_comb, blocking in always_ff)
2. Self-documenting intent
3. Automatic sensitivity list for always_comb
4. Linters can verify correctness by checking intent vs implementation

**Interview tip:** If asked "how would you improve Verilog coding practices?", mention SystemVerilog's always_ff/always_comb as a concrete answer.

---

## Advanced

### Q16. Explain the "NBA update region" in detail. Why is it required for correct simulation of flip-flops?

**Answer:**

Without the NBA region, nonblocking assignments would be indistinguishable from blocking in a concurrent simulation model:

```verilog
// Consider two always blocks both triggered at posedge clk:
always @(posedge clk) x <= a;   // Block A
always @(posedge clk) y <= x;   // Block B

// WITHOUT NBA region (hypothetical):
// If Block A fires first: x=a, then Block B fires: y=new_x — WRONG (not a pipeline)
// If Block B fires first: y=old_x, then Block A fires: x=a — correct behavior
// Order is nondeterministic — behavior is nondeterministic!

// WITH NBA region (actual Verilog):
// Active phase: Block A evaluates x RHS=a, Block B evaluates y RHS=x (old!)
// Both evaluations use OLD x because NBA hasn't committed yet
// NBA phase: x=a, y=old_x
// Order of Block A vs Block B doesn't matter — result is always the same
```

**The NBA region is the mechanism that makes Verilog's concurrent simulation match the behavior of real hardware flip-flops:**
- All flip-flop inputs are sampled at the clock edge (RHS evaluation in active region)
- All flip-flop outputs update together after the clock edge (LHS update in NBA region)
- This is exactly what real hardware does — setup time captures inputs, outputs change after propagation delay

---

### Q17. What is the interaction between nonblocking assignments and always `@(*)` blocks?

**Answer:**

NBA updates from sequential blocks can trigger re-evaluation of combinational blocks:

```verilog
module nba_comb_interaction;
    reg q;    // FF output (driven by sequential always, updated in NBA)
    reg y;    // combinational output (driven by always @(*))

    // Sequential block
    always @(posedge clk) begin
        q <= d;    // NBA region: q updates AFTER active phase
    end

    // Combinational block — re-triggers when q changes
    always @(*) begin
        y = q & enable;    // q is in sensitivity list via @(*)
    end

    // Event flow at posedge clk:
    // 1. Active: sequential block runs, schedules q<=d for NBA
    // 2. NBA: q updated to d — THIS TRIGGERS a new active event (q changed)
    // 3. Active: always @(*) re-evaluates: y = new_q & enable
    // 4. Active settles, NBA settles
    // Result: y reflects the new q value within the SAME time step

endmodule
```

**This cascaded re-evaluation is by design** — it ensures that combinational logic downstream of flip-flops sees the updated flip-flop values in the same simulation time step, maintaining the illusion of zero-delay combinational logic.

---

### Q18. What are the simulation vs synthesis semantics of `initial` combined with nonblocking assignments?

**Answer:**

```verilog
module initial_nba;
    reg a, b;

    // initial block uses the SAME NBA mechanism as always
    initial begin
        a <= 1;    // schedules a=1 in NBA at time 0
        b <= 0;    // schedules b=0 in NBA at time 0
        // Neither a nor b is updated yet in this active phase

        // If you read a or b here, you see OLD values (x initially)
        $display("Before NBA: a=%b b=%b", a, b);  // x x

        #0;  // advances to inactive region — NBA has now committed
        $display("After NBA commit: a=%b b=%b", a, b);  // 1 0
    end

    // The #0 trick to "see" nonblocking updates in initial blocks
    // is a simulation-only technique — avoid in RTL

endmodule
```

**Synthesis note:** `initial` blocks are not synthesizable in ASIC flows. For FPGA, initial values of flip-flops can be set using the initial value syntax:

```verilog
// FPGA-only: initial value of a register
// Synthesis tool maps this to FF power-up state or configuration
reg q = 1'b0;   // initial value — works in Xilinx/Intel FPGA synthesis
```

---

### Q19. What is the difference in behavior between these two always blocks with a reset?

```verilog
// Version A: nonblocking reset
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) q1 <= 8'h00;
    else        q1 <= d;
end

// Version B: blocking reset
always @(posedge clk or negedge rst_n) begin
    if (!rst_n) q2 = 8'h00;
    else        q2 = d;
end
```

**Answer:**

For simple single-register sequential blocks, both versions produce the same simulation result and synthesize to the same hardware. However:

**Version A (nonblocking — correct):**
- Follows Cummings' rule: all sequential blocks use nonblocking
- In complex blocks with multiple registers, nonblocking is unambiguous
- Mixing with other nonblocking assignments is safe

**Version B (blocking — discouraged):**
- Technically functions correctly for a single register
- Dangerous pattern: if you add another register to the block, the blocking interaction can create race conditions with other always blocks
- Violates the Cummings rule — sets a bad precedent
- Some lint tools flag this as a violation

**Concrete problem with Version B in a multi-register block:**

```verilog
// DANGEROUS: blocking in sequential block with multiple registers
always @(posedge clk) begin
    q2 = d;           // blocking: q2 immediately updated
    q3 = q2 + 1;      // sees NEW q2! Not a pipeline — combinational chain
end

// SAFE: nonblocking maintains pipeline semantics
always @(posedge clk) begin
    q2 <= d;           // scheduled for NBA
    q3 <= q2 + 1;      // RHS uses OLD q2 — proper pipeline
end
```

---

### Q20. What are the performance implications of nonblocking assignments in simulation, and how do tool optimizations interact?

**Answer:**

Nonblocking assignments introduce overhead compared to blocking:
1. **RHS evaluation** must be stored (as a pending update record) until the NBA region
2. **NBA processing** requires scanning all pending updates
3. **Event re-triggering** from NBA updates can cascade to many combinational blocks

```verilog
// High-fanout nonblocking assignment causes many combinational re-evaluations
reg [7:0] global_enable;   // drives thousands of always @(*) blocks

always @(posedge clk) begin
    global_enable <= new_value;  // NBA update triggers ALL downstream always @(*)
end
```

**Simulator optimizations:**
- Event-driven optimism: only re-evaluate blocks whose inputs actually changed
- Compile-time analysis of sensitivity lists to reduce event tracking overhead
- Some simulators use compiled-code simulation (not pure event-driven) for throughput

**Industry implications:**
- For million-gate designs, poor nonblocking usage patterns (high-fanout regs driving many combinational blocks) can slow simulation significantly
- Use `assign` for high-fanout combinational logic where possible — more efficient than `always @(*)`
- Minimize the number of registers that trigger large combinational cones

**Key takeaway:** From a correctness perspective, always follow Cummings' rules. From a performance perspective, large-scale RTL design requires awareness of event cascading from high-fanout NBA updates.

---

## Quick Reference

| Assignment | Symbol | Use in | Behavior |
|---|---|---|---|
| Blocking | `=` | `always @(*)`, `initial` | Immediate: RHS then LHS in-place |
| Nonblocking | `<=` | `always @(posedge clk)` | Deferred: RHS now, LHS in NBA region |

| Cummings Rule | Statement |
|---|---|
| Sequential logic | Always use `<=` |
| Combinational logic | Always use `=` |
| Never mix | Not both in same always block |
| No `#0` delays | Use proper assignment types instead |

| System Task | Region | Notes |
|---|---|---|
| `$display` | Active | Sees pre-NBA values |
| `$strobe` | Postponed | Sees post-NBA values |
| `$monitor` | Postponed | Auto-triggered, post-NBA |

| Common Bug | Symptom | Fix |
|---|---|---|
| Blocking in sequential | Sim/synth mismatch | Use `<=` |
| Nonblocking in combinational | Wrong logic function | Use `=` |
| `===` in RTL | Simulation-only | Use `==` |
| Incomplete sensitivity | Sim/synth mismatch | Use `@(*)` |
| Multiple drivers on reg | Compile error / undefined | Single always block per reg |
