# Verilog Gate-Level Simulation — Interview Preparation

## Topics Covered
Gate-level simulation (GLS) purpose and flow, SDF annotation, timing checks (`$setup`/`$hold`), `specify` blocks, notifier registers, X-propagation, pre-layout vs post-layout simulation, formal equivalence checking, and debugging timing violations.

---

## Fundamentals

### Q1. What is gate-level simulation and why is it performed?

**Answer:**

Gate-level simulation (GLS) is simulation of the synthesised netlist rather than RTL source. The netlist contains actual primitive gates (AND, OR, FF, MUX) from the target technology library.

**Why GLS is performed:**

| Reason | Explanation |
|---|---|
| Verify RTL-to-netlist equivalence | Synthesis may change behaviour for X-states or unhandled cases |
| Timing verification | Post-synthesis GLS with SDF catches functional failures due to timing |
| X-propagation | Identifies uninitialized state that RTL simulation masked |
| DFT/scan verification | Verify scan chain integrity and test coverage |
| Formal equivalence fallback | Where formal tools cannot prove equivalence |

```verilog
// The GLS flow:
// 1. Synthesise RTL -> netlist (Verilog gate-level netlist)
// 2. Extract timing: STA -> SDF file (Standard Delay Format)
// 3. Annotate delays: $sdf_annotate("delays.sdf", top);
// 4. Simulate with the same testbench used for RTL
// 5. Compare results

// In GLS, the testbench is usually UNCHANGED from RTL sim.
// You run the same stimulus against the gate-level netlist.

// GLS has two modes:
// a) Zero-delay GLS: netlist with no timing — verifies functional equivalence only
// b) Back-annotated GLS: with SDF timing — verifies functional AND timing behaviour
```

---

### Q2. What is an SDF file and what information does it contain?

**Answer:**

SDF (Standard Delay Format) is an IEEE standard (IEEE 1497) file that describes timing information for a gate-level netlist. It is annotated onto the simulation netlist to model realistic gate and interconnect delays.

```
// Excerpt from a typical SDF file:
(DELAYFILE
  (SDFVERSION "3.0")
  (TIMESCALE 1ps)
  (CELL
    (CELLTYPE "AND2X1")
    (INSTANCE u_and_0)
    (DELAY
      (ABSOLUTE
        (IOPATH A Z (100:120:150) (90:110:140))  // rise: min:typ:max
        (IOPATH B Z (100:120:150) (90:110:140))
      )
    )
  )
  (CELL
    (CELLTYPE "DFFX1")
    (INSTANCE u_ff_data)
    (TIMING
      (SETUP D (posedge CK) (100:120:150))     // setup time
      (HOLD  D (posedge CK) (50:60:80))        // hold time
      (RECREM SETN (posedge CK) (200:220:260) (50:60:80))
    )
    (DELAY
      (ABSOLUTE
        (IOPATH (posedge CK) Q (200:220:260) (190:210:250))  // clk->q delay
      )
    )
  )
)

// Explanation:
// (100:120:150) = min:typical:max delay in timescale units (here: picoseconds)
// IOPATH: propagation delay from an input to an output
// SETUP: minimum time data must be stable BEFORE the clock edge
// HOLD: minimum time data must remain stable AFTER the clock edge
// RECREM: recovery and removal times for asynchronous signals (like resets)
```

```verilog
// SDF annotation in Verilog testbench:
module tb_with_sdf;
    // ... DUT instantiation ...

    initial begin
        // Annotate BEFORE simulation starts (typically at time 0)
        // Scope: annotate the entire DUT hierarchy
        $sdf_annotate("my_design_post_route.sdf", u_dut);

        // Three-value simulation (min/typ/max):
        // Control with +sdf_nocheck=1 or +sdf_annotate=min etc.
        // Typically use 'max' delays for setup checks, 'min' for hold checks.
    end
endmodule
```

---

### Q3. How does timing annotation change simulation behaviour?

**Answer:**

Without SDF (zero-delay simulation), gate outputs change immediately (delta-cycle delays). With SDF, each gate's output changes after its annotated propagation delay.

```verilog
// ZERO-DELAY: output responds in one delta cycle
// assign z = a & b;  // a changes at t=10ns -> z changes at t=10ns+delta

// WITH SDF: output responds after propagation delay
// IOPATH A Z (100:120:150): a changes at t=10ns -> z changes at t=10ns+120ps

// Implications for simulation:
// 1. Setup violations: if FF's data arrives less than t_setup before clock edge,
//    the FF output goes to X (unknown) in GLS. In RTL sim, it would capture correct data.
// 2. Hold violations: if data changes less than t_hold after clock edge, X again.
// 3. Race conditions between paths: with realistic delays, different paths to the same
//    gate may arrive at different times, exposing glitches RTL sim never shows.

// EXAMPLE: a timing violation discovered only in GLS
module timing_issue (
    input  clk,
    input  data,
    output reg q1, q2
);
    // RTL simulation: both FFs capture data at posedge clk — correct.
    // GLS with SDF: path to q2 has extra gate delays (e.g., via mux) ->
    // data arrives at q2 after t_setup from clk edge -> q2 captures X.
    always @(posedge clk) q1 <= data;
    always @(posedge clk) q2 <= data & 1'b1;  // extra gate -> extra delay
endmodule
```

---

### Q4. What is a `specify` block in Verilog and how is it used?

**Answer:**

A `specify` block defines timing information directly in a Verilog module. It is the source from which SDF can be generated. Cell library models use `specify` blocks to describe cell timing.

```verilog
// Library model for a D flip-flop with specify timing:
module DFFX1 (
    input  D, CK, SETN,   // data, clock, set (active low)
    output Q, QN
);
    // Functional model
    reg Q_int;
    assign Q  = Q_int;
    assign QN = ~Q_int;

    always @(posedge CK or negedge SETN) begin
        if (!SETN)  Q_int <= 1'b1;
        else        Q_int <= D;
    end

    // Specify block: timing information
    specify
        // Setup check: D must be stable t_setup before posedge CK
        // $setup(data_event, reference_event, limit, [notifier])
        $setup(D, posedge CK, 120, NOTIFIER);

        // Hold check: D must remain stable t_hold after posedge CK
        $hold(posedge CK, D, 60, NOTIFIER);

        // Recovery: SETN must be high t_recovery before posedge CK
        $recovery(posedge SETN, posedge CK, 200);

        // Removal: SETN must remain high t_removal after posedge CK
        $removal(posedge SETN, posedge CK, 80);

        // Propagation delay: clock edge to Q output
        // (posedge CK => (Q  +: 1'b1)) represents rising transition
        specparam tCLKQ_rise = 250, tCLKQ_fall = 230;
        (posedge CK => (Q  +: Q_int)) = (tCLKQ_rise, tCLKQ_fall);
        (posedge CK => (QN -: Q_int)) = (tCLKQ_rise, tCLKQ_fall);

        // Set pin propagation
        specparam tSETN_Q = 300;
        (negedge SETN => (Q  +: 1'b1)) = tSETN_Q;
        (negedge SETN => (QN -: 1'b1)) = tSETN_Q;

    endspecify

    // Notifier register: toggled by timing system tasks when a violation occurs
    reg NOTIFIER;
    // When NOTIFIER toggles, the FF model should force Q to X
    // to model the real-silicon behaviour of a timing violation.
    always @(NOTIFIER) Q_int = 1'bx;

endmodule
```

---

### Q5. What is a notifier register and what does it do in timing models?

**Answer:**

A notifier register is a Verilog `reg` passed as the last argument to `$setup`, `$hold`, and similar system tasks in a `specify` block. When a timing violation is detected, the system task toggles the notifier. The functional model watches the notifier and forces its output to `X`.

```verilog
// Notifier pattern in a library FF model:
module DFF_with_notifier (input D, CK, output reg Q);
    reg NOTIFIER;   // notifier register

    // Timing checks in specify block reference NOTIFIER
    specify
        $setup(D, posedge CK, 100, NOTIFIER);
        $hold(posedge CK, D, 50, NOTIFIER);
    endspecify

    // Normal functional behaviour
    always @(posedge CK)
        Q <= D;

    // Violation response: when notifier toggles, Q goes to X
    // This models what REAL silicon does when setup/hold time is violated:
    // the output is unpredictable (could be 0, 1, or metastable).
    always @(NOTIFIER)
        Q <= 1'bx;

endmodule

// WHY THIS MATTERS:
// In RTL simulation, all FFs are ideal — they always capture exactly what D is.
// In GLS with a notifier-equipped library model:
// - If a setup or hold violation occurs, Q goes to X.
// - X then propagates through downstream logic.
// - If X reaches an output or causes incorrect behaviour, the test fails.
// - This accurately models what would happen in real silicon.

// WITHOUT notifiers, GLS would not flag timing violations as functional failures
// — it would just silently capture the wrong data.
```

---

## Intermediate

### Q6. What causes a gate-level simulation to produce different results from RTL simulation?

**Answer:**

```verilog
// CAUSE 1: X-propagation differences
// RTL: 'x' state may be masked by safe coding practices (default values, etc.)
// GLS: uninitialized FFs start at X; if RTL relied on FFs being 0 at power-on
//      without explicit reset, GLS may propagate X into logic.
// FIX: ensure ALL flip-flops are reset to a known value.

// CAUSE 2: Synthesis optimisation changed behaviour for X states
// Synthesis may have used 'full_case' or 'parallel_case' pragmas to
// optimise away logic that handles X conditions — valid in RTL sim, removed in GLS.

// CAUSE 3: Timing violations (only in back-annotated GLS)
// A path that was tight but passing in static timing analysis (STA) may cause
// a functional failure in simulation if the signal propagates too slowly.
// FIX: fix the timing violation in RTL or constraints.

// CAUSE 4: Synthesis changed blocking/nonblocking semantics
// Blocking assignments in sequential blocks can cause synthesis to produce
// different combinational relationships — GLS reveals this as a mismatch.

// CAUSE 5: Missing or incorrect SDF annotation
// Incorrect SDF scope reference causes delays to not be annotated correctly.
// FIX: verify with $sdf_annotate report that all cells are annotated.

// CAUSE 6: Input/output glitches
// RTL: outputs are clean (ideal gates, no propagation delay).
// GLS: output may glitch during combinational evaluation. If downstream logic
//      samples the glitch (unlikely with registered outputs, common with async logic).

// CAUSE 7: Race conditions at clock edges
// If both DUT and testbench change signals at exactly posedge clk,
// the simulator's event scheduling order determines which sees which value.
// This is a testbench problem, not a GLS-specific issue, but it manifests more
// visibly in GLS because real delays shift the timing.
```

---

### Q7. What are `$setup` and `$hold` system tasks and how do you write them?

**Answer:**

```verilog
// $setup(data_event, reference_event, limit [, notifier])
// Checks that 'data_event' occurs at least 'limit' time units BEFORE 'reference_event'.
// Violation: if data transitions within the window [ref - limit, ref].

// $hold(reference_event, data_event, limit [, notifier])
// Checks that 'data_event' does not change for at least 'limit' time units AFTER 'reference_event'.
// Violation: if data changes within [ref, ref + limit].

// Combined: $setuphold — most efficient, avoids separate setup and hold checks.
// $setuphold(reference, data, t_setup, t_hold [, notifier [, tstamp_cond [, tcheck_cond [, delayed_ref [, delayed_data]]]]])

specify
    // Simple setup check: data must be stable 150ps before posedge clk
    $setup(data, posedge clk, 150, NOTIFIER);

    // Simple hold check: data must remain stable 60ps after posedge clk
    $hold(posedge clk, data, 60, NOTIFIER);

    // Combined (preferred — avoids double-check overhead):
    $setuphold(posedge clk, data, 150, 60, NOTIFIER);

    // With conditions: only check when reset is not active
    // $setuphold(posedge clk &&& (!rst_n), data, 150, 60, NOTIFIER);
    // Note: &&& is the Verilog timing check condition operator

    // Recovery time: async signal (SETN) must be asserted t_rec before clock
    $recovery(posedge SETN, posedge clk, 200, NOTIFIER);

    // Removal time: async signal must remain asserted t_rem after clock
    $removal(posedge SETN, posedge clk, 100, NOTIFIER);

    // Width check: minimum pulse width on clock
    $width(posedge clk, 500);   // clock high time >= 500ps
    $width(negedge clk, 500);   // clock low  time >= 500ps

    // Period check: minimum clock period
    $period(posedge clk, 1000); // minimum period >= 1000ps (= 1 GHz max)
endspecify
```

---

### Q8. What is X-propagation pessimism in simulation?

**Answer:**

X-propagation in simulation is more pessimistic than what happens in real silicon. In simulation, an X represents "unknown" — the value could be 0 or 1, and operators propagate X conservatively.

```verilog
// CONSERVATIVE X PROPAGATION RULES:
// 0 & X = 0    (AND absorbs 0 — not pessimistic)
// 1 & X = X    (AND cannot resolve — propagates X)
// 0 | X = X    (OR cannot resolve)
// 1 | X = 1    (OR absorbs 1 — not pessimistic)
// X ^ X = X    (XOR is worst case — could be 0 or 1)
// ~X    = X

module x_pessimism_demo;
    reg a, b, c, d;
    wire result;

    initial begin
        a = 1'b0; b = 1'bx; c = 1'b1; d = 1'b0;

        // In simulation: result = (0 & x) | (1 & 0) = 0 | 0 = 0 — no X
        // But: (a & b) = 0 & x = 0 (AND absorbs 0 — no X here, correct)
        $display("(0 & x) = %b", a & b);   // 0

        // (1 & x) = x — pessimistic
        // In silicon, if b is actually 0: result = 0. If b is 1: result = 1.
        // Simulation cannot distinguish — shows X.
        $display("(1 & x) = %b", c & b);   // x

        // REAL CONCERN: X-pessimism causes false failures in GLS.
        // The simulation shows X on an output; the testbench fails.
        // But in real silicon, the logic would produce 0 (or 1), not X.
        // This is OVER-PESSIMISTIC simulation.
    end
endmodule

// HANDLING X-PESSIMISM:
// 1. Ensure proper reset — FFs should never be uninitialised.
// 2. Use X-propagation aware tools (Mentor Questa X-Check, Synopsys VCS X-Prop).
// 3. Add assertions to catch legitimate X propagation early.
// 4. Review X-failures: distinguish real bugs from pessimism.
//    - Real bug: logic function depends on uninitialized state.
//    - Pessimism: simulation cannot resolve X, but circuit would resolve to 0 or 1.
```

---

### Q9. What is the difference between pre-layout and post-layout (post-route) GLS?

**Answer:**

| Phase | What is Known | Delay Accuracy | Purpose |
|---|---|---|---|
| Pre-synthesis | RTL only | None | Functional verification |
| Post-synthesis GLS | Gate netlist | Cell delays only (no routing) | Verify synthesis correctness |
| Post-layout GLS | Gate netlist + placed & routed | Cell + interconnect delays | Full timing verification |

```verilog
// POST-SYNTHESIS GLS:
// - Uses estimated wire delays (tool estimates, based on design size)
// - Catches synthesis functional errors
// - Does NOT catch routing-specific timing paths
// - SDF contains cell delays only; wire delays are nominal estimates
// - Faster to run than post-layout

// POST-LAYOUT GLS (post-route):
// - Uses actual extracted parasitic RC for interconnect
// - Most accurate timing representation
// - Catches: long interconnect delays from congested routing,
//            IR drop effects (in some flows), crosstalk
// - SDF is larger and more accurate
// - Slower simulation — can be 10-100x slower than RTL sim

// IN PRACTICE:
// Most designs skip full post-layout GLS because:
// 1. Static Timing Analysis (STA) is much faster and catches timing violations
// 2. Formal equivalence checking verifies RTL-to-netlist functional equivalence
// 3. Post-layout GLS is reserved for: scan verification, power domain checks,
//    timing paths where STA is inconclusive, analog/digital interfaces.

// Flow selection:
// Low-risk digital: RTL sim + Formal LEC + STA
// High-risk: add post-synthesis zero-delay GLS for functional verification
// Safety-critical: full post-layout GLS with timing annotation
```

---

### Q10. What is formal equivalence checking (LEC) and what does it verify?

**Answer:**

Formal Equivalence Checking (LEC) is a formal verification method that proves two representations of a design are functionally identical for all possible inputs.

```
RTL (reference)  ---|         |
                    | LEC tool |--- EQUIVALENT / NOT EQUIVALENT
Netlist (impl.)  ---|         |
```

LEC works by:
1. Partitioning both designs into a set of "compare points" (output ports, flip-flop inputs).
2. Proving that for each compare point, the Boolean function computed by both designs is identical.
3. If not identical, providing a counterexample (input vector that produces different outputs).

```verilog
// LEC is performed after:
// a) Synthesis (RTL vs synthesised netlist)
// b) Scan insertion (pre-scan vs post-scan netlist)
// c) Clock-tree synthesis (pre-CTS vs post-CTS)
// d) ECO (engineering change order) — verify ECO was applied correctly

// What LEC DOES verify:
// - Every combinational function in RTL matches the netlist
// - Every FF's data input and enable in RTL matches the netlist
// - No logic was accidentally added, removed, or changed

// What LEC does NOT verify:
// - Timing (only logical equivalence)
// - Reset initialisation (FFs must be constrained)
// - Clock domain crossing correctness
// - Sequential properties (FSM deadlock, etc.)

// Common LEC tools:
// - Cadence Conformal LEC
// - Synopsys Formality
// - Mentor 0-In Equivalence Checker

// Running Conformal LEC (conceptual command sequence):
// read_library -verilog std_cells.v
// read_design -verilog rtl.v         // reference
// read_design -verilog netlist.v     // implementation
// set_root_module top
// map_key_points
// verify
// report_unverified_points
```

---

## Advanced

### Q11. How do you debug a timing violation found in GLS?

**Answer:**

```verilog
// Debugging methodology:

// STEP 1: Identify the failing path from simulation waveforms.
// In the VCD/waveform, find where X first appears on a flip-flop output.
// Note the signal name, time, and the clock that clocked it.

// STEP 2: Examine the SDF-annotated delays for that path.
// Find the SDF entry for the notifier FF and check setup/hold values.
// Identify which cells are in the failing path.

// STEP 3: Correlate with the STA report.
// Did STA flag this path? If yes: existing violation being exposed in simulation.
// If no: possible SDF annotation mismatch, or STA had an incorrect false path constraint.

// STEP 4: Determine if it's a real violation or SDF/modelling error.
// Check that the SDF was generated for the correct corner (WC for setup, BC for hold).
// Verify the SDF annotation scope matches the DUT hierarchy.

// STEP 5 (if real violation): Fix the RTL or constraints.
// Option A: Pipeline the failing path (add a register to break it).
// Option B: Change the algorithm (reduce logic depth).
// Option C: Apply a justified multicycle path constraint (if path is truly non-critical).

// DIAGNOSTIC: isolating X sources in simulation
module tb_gls_debug;
    // Use $display to trace X sources:
    always @(*) begin
        if (^dut.q_out === 1'bx)  // XOR reduction: X if ANY bit is X
            $display("[%0t] X detected on dut.q_out", $time);
    end

    // Force the notifier to disable timing checks for specific cells during debug:
    // (Simulation only — not for sign-off)
    initial begin
        $sdf_annotate("design.sdf", dut, , , "MAXIMUM", "1:1:1");
        // Using "1:1:1" scales all delays to min:typ:max ratio of 1
        // Effectively disables check by making setup/hold zero
        // Use for localization only.
    end
endmodule
```

---

### Q12. What is SDF back-annotation and what command performs it?

**Answer:**

```verilog
// $sdf_annotate: Verilog system task that reads an SDF file and annotates
// delays and timing checks onto a module hierarchy at simulation time.

module tb_sdf;
    top_module dut (/*...*/);

    initial begin
        // Basic annotation:
        $sdf_annotate("top.sdf", dut);

        // With all options:
        // $sdf_annotate(
        //     "filename",      // SDF file path
        //     module_instance, // scope to annotate (omit for top-level)
        //     "config_file",   // optional: SDF config file
        //     "log_file",      // log file for annotation messages
        //     "mtm_spec",      // min:typ:max selection: "MINIMUM","TYPICAL","MAXIMUM"
        //     "scale_factors", // delay scaling: "1.0:1.0:1.0"
        //     "scale_type"     // scaling type: "FROM_MTM"
        // );

        $sdf_annotate("post_route.sdf", dut, , "sdf_log.txt", "MAXIMUM", "1.0:1.0:1.0");
        // "MAXIMUM" uses the maximum (worst-case) values — for setup timing
    end

    // VCS command line:
    // vcs -v2k design.v tb.v sdf_lib.v +sdf+post_route.sdf +sdf+max ...

    // ModelSim command line:
    // vsim top -sdfmax /top/dut=post_route.sdf

    // COMMON PITFALLS:
    // 1. Wrong scope: annotating to top when SDF paths use instance names under dut.
    //    FIX: annotate to dut, not to tb.
    // 2. Timescale mismatch: SDF in ps, simulation in ns without conversion.
    //    FIX: ensure TIMESCALE in SDF matches simulation `timescale.
    // 3. Cell type mismatch: SDF CELLTYPE doesn't match library cell names.
    //    FIX: ensure netlist and SDF were generated from the same library.
endmodule
```

---

### Q13. What is the purpose of `$sdf_annotate` vs specify blocks for timing?

**Answer:**

```verilog
// SPECIFY BLOCKS: timing information embedded IN the module.
// - Used in standard cell library models (provided by the foundry/vendor).
// - Contains min:typ:max delays for the cell in its standard operating corner.
// - Tool reads these during elaboration — always applied.
// - Cannot be changed at simulation runtime.

// $SDF_ANNOTATE: timing information APPLIED to an instance at runtime.
// - Uses externally generated SDF file (from STA tool after P&R).
// - Overrides specify block delays for the annotated instances.
// - Corner-specific: you choose which SDF to load (min, typ, max corner).
// - Can annotate a subset of the design — useful for debugging.

// PRIORITY: $sdf_annotate overrides specify block delays for annotated cells.
// If a cell is NOT annotated by SDF, its specify delays are used.
// If no specify and no SDF: zero-delay simulation.

// TYPICAL USAGE:
// Library models have specify delays for functional simulation (typical corner).
// For sign-off simulation, load SDF from the STA tool for worst-case corner.

// ZERO-DELAY vs SPECIFY vs SDF ANNOTATED:
// Zero-delay:  fast, functional only, unit-delay model
// Specify only: cell delays (no routing), good for post-synthesis verification
// SDF annotated: full delay model (cell + routing), slowest, most accurate
```

---

### Q14. What are the typical failure modes discovered in post-route GLS that are NOT found in RTL or post-synthesis GLS?

**Answer:**

Post-route GLS adds accurate interconnect (routing) delays on top of cell delays. This reveals:

**1. Long interconnect delay paths:** A path that was timing-clean post-synthesis becomes timing-critical after routing because a wire had to be routed across a long distance (e.g., across the chip). The interconnect delay is larger than the tool estimated.

**2. Crosstalk-induced delay violations:** When two wires run in parallel for a long distance, switching on one wire induces a voltage change on the adjacent wire (crosstalk). This can either speed up or slow down signal transitions (delta-I coupling). Post-route GLS with SPEF-derived SDF can model this.

**3. Clock skew violations:** The clock tree synthesis (CTS) introduces different delays to different FFs. A FF that appeared timing-clean in post-synthesis GLS (ideal clock) may violate setup/hold when realistic clock skew is added.

**4. Power grid effects (IR drop):** In advanced nodes, IR drop on the power grid reduces VDD locally, slowing down transistors. This increases gate delays in affected areas. Some SDF flows model this with reduced VDD corners.

**5. Hold violations introduced by buffer insertion:** CTS inserts buffers to balance the clock tree. Short paths that were balanced before CTS may now have hold violations because the destination clock arrived earlier (more buffering) than the source clock.

```
// Summary of what each GLS phase catches:
// RTL simulation:        functional behaviour, initialization, coverage
// Post-synthesis GLS:    synthesis functional errors, X sources from reset
// Post-route GLS:        routing delay violations, crosstalk, hold from CTS,
//                        clock skew effects, scan chain timing
```

---

### Q15. How do you handle X-propagation in GLS without too many false failures?

**Answer:**

```verilog
// X-PROPAGATION MANAGEMENT STRATEGY:

// STEP 1: Distinguish legitimate X from pessimistic X.
// Legitimate X: a signal that is genuinely unknown (uninitialised FF).
//   -> This is a design bug. Fix it.
// Pessimistic X: X that simulation propagates because it cannot resolve
//   the function, but silicon would always produce 0 or 1.
//   -> This is simulation artefact. Manage it.

// STEP 2: Ensure reset covers all state-holding elements.
// Every FF in the design must be reset to a known value.
// Run the following checks before GLS:
// a) Lint: "unresolved FF" or "reset not covering FF"
// b) Simulation: no X on any output after reset de-assertion

// STEP 3: Use X-aware simulation (available in advanced simulators).
// Tools like Synopsys VCS (with -xprop or +vcs+xprop+enable) use
// Extended Smartbit Technology to avoid some forms of X-pessimism.
// Example: if (x_signal) q <= 1'b0; else q <= 1'b0;
// Normal sim: q = X (because mux select is X).
// X-aware sim: q = 1'b0 (both branches agree — no X needed).

// STEP 4: Use conditional waivers for known-false X sources.
// Document each X source: "X on output Z during first 3 clock cycles
// because counter is uninitialised. Fixed by asserting reset."

// STEP 5: For scan/DFT insertion-related X:
// Scan chains have FFs that are explicitly set to X during functional mode
// (scan mode only). Use set_false_path or constraint to suppress during
// functional simulation. DFT simulation is separate.

// SIMULATION PRAGMA: force out of X for investigation
// (SIMULATION ONLY — never in production):
// initial force dut.u_block.q = 1'b0;  // force initialise
// initial release dut.u_block.q;
```

---

### Q16. What is the "min-delay" / "max-delay" concept in SDF and when does each apply?

**Answer:**

```tcl
# Min delay: best-case (fastest) conditions.
# Max delay: worst-case (slowest) conditions.
# They correspond to process corners: fast/slow (FF/SS) and temperature/voltage extremes.

# SETUP check uses MAX delays:
# Worst case for setup: slow cell + worst routing (signal arrives as late as possible)
# If it still meets setup, faster corners will also meet setup.
# Use: +sdf_annotate=MAXIMUM or $sdf_annotate("...", inst, ,,,"MAXIMUM")

# HOLD check uses MIN delays:
# Worst case for hold: fast cell + best routing (signal arrives as early as possible)
# A fast signal that arrives too early after the clock can cause a hold violation.
# Use: +sdf_annotate=MINIMUM or $sdf_annotate("...", inst, ,,,"MINIMUM")

# STA performs both simultaneously (which is why it's preferred over GLS for timing).
# GLS requires separate runs for setup (max) and hold (min).

# THREE-VALUE ANNOTATION (min:typ:max):
# Some simulators allow annotating all three values at once.
# The simulator then randomly selects which to use per cell per event.
# This provides a stochastic timing simulation — rarely used in practice.
# Standard practice: two separate GLS runs (max for setup, min for hold).
```

---

### Q17. How does GLS verify scan chain integrity?

**Answer:**

```verilog
// Scan is a DFT (Design for Testability) technique that links all FFs into
// a chain, allowing test patterns to be shifted in/out.
// Post-scan insertion GLS verifies:
// a) All FFs are correctly connected in the scan chain
// b) Shift operation works (data shifts from scan_in to scan_out)
// c) Capture operation works (circuit captures functional data)
// d) Scan chain timing is met

// Simplified scan FF model:
module SDFFX1 (
    input  CK,        // clock
    input  SE,        // scan enable (1=scan mode, 0=functional)
    input  SI,        // scan in
    input  D,         // functional data in
    output Q
);
    // Scan mux: select between scan-in and functional input
    wire mux_out = SE ? SI : D;

    reg Q_int;
    always @(posedge CK) Q_int <= mux_out;
    assign Q = Q_int;

    // Specify block adds timing checks for both functional and scan modes
    specify
        $setup(D,  posedge CK, 120, NOTIFIER);  // functional setup
        $setup(SI, posedge CK, 100, NOTIFIER);  // scan setup (typically shorter)
        $hold(posedge CK, D,   60, NOTIFIER);
        $hold(posedge CK, SI,  50, NOTIFIER);
    endspecify
    reg NOTIFIER;
    always @(NOTIFIER) Q_int <= 1'bx;
endmodule

// GLS SCAN TEST PROCEDURE:
// 1. Apply scan test pattern: assert SE=1, shift pattern via scan_in for N clocks.
//    Each clock shifts all FFs one position.
// 2. Capture: assert SE=0 for ONE functional clock cycle. FFs capture functional data.
// 3. Shift out: assert SE=1 again. Shift chain contents out through scan_out.
// 4. Compare shift-out data against expected response from ATPG tool.
// If any FF was not connected correctly, the shifted-out data will not match expected.
```

---

### Q18. What simulation options are typically used for GLS runs in practice?

**Answer:**

```bash
# SYNOPSYS VCS:
vcs -v2k -full64 \
    -timescale=1ns/1ps \
    +neg_tchk \                    # allow negative SDF delays (from hold pessimism)
    +sdfverbose \                  # verbose SDF annotation messages
    +warn=noTFMPC \                # suppress false "timing port mismatch" warnings
    +delay_mode_path \             # use path delays from SDF (not unit delay)
    -sdf max:path/to/design.sdf \  # annotate max-corner SDF
    tb_top.v netlist.v stdcells.v \
    -o simv_gls

./simv_gls +vcs+initreg+0          # initialise all FFs to 0 (avoids X issues)
           +vcs+initreg+random      # alternatively: random init to stress test

# MENTOR MODELSIM/QUESTA:
vlog +acc -sv tb.v netlist.v stdcells.v
vsim -L stdcell_lib \
     -sdfmax /tb/dut=post_route.sdf \
     -t 1ps \
     -do "run -all; quit" \
     tb_top

# KEY OPTIONS:
# +neg_tchk: allow negative setup/hold values in SDF (common in advanced nodes)
# +delay_mode_path: use SDF path delays vs distributed pin delays
# +vcs+initreg+0: initialise regs to 0 (removes X-pessimism from uninitialised state)
# -sdfmax: use maximum delay values from SDF
# -sdfmin: use minimum delay values (for hold checks)
# +sdf_no_warnings: suppress annotation mismatch warnings (use carefully)
```

---

### Q19. When would you choose formal equivalence checking over GLS?

**Answer:**

**Use Formal LEC when:**
- Verifying RTL-to-netlist functional equivalence (this is LEC's primary purpose and strength).
- Design has too many states for simulation to cover exhaustively.
- Time is limited — formal takes hours, GLS takes days for large designs.
- Need a "proof" of equivalence, not just "no failure found in simulation."

**Use GLS when:**
- Verifying scan chain connectivity and shift/capture operation.
- Verifying behaviour in the presence of real timing (back-annotated delays).
- Formal cannot handle the design (e.g., analog blocks, complex memories).
- Verifying power domain behaviour.
- LEC found equivalence but you still want functional regression in the gate model.

**In modern ASIC flows, the typical approach is:**

1. Run Formal LEC to prove RTL == Netlist (fast, exhaustive, no simulation needed).
2. Run post-synthesis zero-delay GLS for functional regression (scan, reset verification).
3. Run STA for all timing sign-off (faster than GLS, more complete).
4. Run post-route GLS ONLY for specific high-risk interfaces or safety-critical designs.

LEC has effectively replaced most functional GLS in modern flows — it proves more, faster, without needing a testbench.

---

### Q20. How do you verify that power-on reset (POR) behaviour is correct in GLS?

**Answer:**

```verilog
// Power-on reset verification is critical in GLS because:
// 1. In RTL simulation, FFs often initialise to 0 (or their initial block value).
// 2. In real silicon, FFs power up to an unknown state (could be 0 or 1).
// 3. GLS with +initreg+x models the real power-up condition.

// TESTBENCH PATTERN for POR verification in GLS:

module tb_por_verification;
    reg clk, rst_n;

    top_module dut (.clk(clk), .rst_n(rst_n) /*...*/);

    // During GLS: all FFs start at X (use +vcs+initreg+x simulation option)
    // This matches real silicon power-up.

    initial begin
        $sdf_annotate("post_route.sdf", dut);

        clk   = 1'b0;
        rst_n = 1'b0;  // hold in reset at power-on

        // Check: no X should escape the design during reset assertion.
        // (Outputs may be X during reset — this is acceptable if they are
        //  marked as don't-care during reset in the specification.)

        // Apply reset for required number of cycles
        repeat(10) @(posedge clk);

        // Release reset
        @(negedge clk); rst_n = 1'b1;

        // After reset release: NO X should appear on any registered output.
        // Any X after reset = uninitialised FF = design bug.
        @(posedge clk); #1;
        if (^dut.data_out === 1'bx)
            $display("FAIL: X on data_out after reset release — uninitialised state");
        else
            $display("PASS: no X on data_out after reset");

        // Continue normal stimulus...
        $finish;
    end

    always #5 clk = ~clk;
endmodule

// COMMON POR FAILURES:
// 1. FF in reset state for one clock cycle only — some tools require multiple cycles.
// 2. Reset domain is not synchronised — metastability during reset de-assertion.
// 3. FF not connected to reset — starts at X after POR.
// 4. Initialisation through serial shift (e.g., CSR default values) — takes cycles.
```
