# Verilog Clock Domain Crossing — Interview Preparation

## Topics Covered
Metastability and MTBF, 2-FF synchronizer, pulse synchronizer, gray-coded asynchronous FIFO, 4-phase handshake, multi-bit CDC techniques, CDC verification methodology, SDC constraints for CDC.

---

## Fundamentals

### Q1. What is metastability and why does it occur?

**Answer:**

Metastability is a condition where a flip-flop's output settles to an indeterminate voltage between a valid logic 0 and logic 1, and remains there for an unpredictable duration before resolving.

It occurs when the setup or hold time of a flip-flop is violated — specifically when a data signal transitions within the setup-time window before a clock edge. The flip-flop samples the data at a point where it is neither stable 0 nor stable 1.

```verilog
// Scenario: data from clock domain A sampled by FF in clock domain B.
// If data_a changes close to the posedge of clk_b, setup/hold may be violated.

// DANGEROUS — direct sampling across clock domains:
module unsafe_cdc (
    input  clk_a, clk_b,
    input  data_a,           // signal in clk_a domain
    output reg data_b        // should be in clk_b domain
);
    // Direct sampling — metastability risk!
    always @(posedge clk_b)
        data_b <= data_a;    // may capture metastable value
endmodule

// Key metastability facts:
// 1. ANY flip-flop CAN go metastable — it's a fundamental physics phenomenon.
// 2. Metastability RESOLVES on its own — it does not stay forever.
// 3. Resolution time is exponentially distributed — there is ALWAYS a small
//    probability of remaining metastable for any given duration.
// 4. The probability of metastability causing a failure can be made
//    arbitrarily small (but never zero) by adding synchronizer stages.
// 5. The correct response to metastability is to WAIT — give the FF time to resolve.
```

---

### Q2. What is MTBF and how is it calculated for a synchronizer?

**Answer:**

MTBF (Mean Time Between Failures) quantifies how often a synchronizer fails to resolve before the next clock edge.

```
MTBF = exp(T_resolve / τ) / (f_clk × f_data × C)

Where:
  T_resolve  = time available for metastability to resolve
               = T_clk_period - T_setup - T_comb_delay
  τ          = flip-flop metastability time constant (technology dependent, ~20-40 ps for modern CMOS)
  f_clk      = destination clock frequency
  f_data     = rate of data transitions (events/second)
  C          = coefficient for probability of capturing a metastable event
               (technology/FF design dependent, ~10^9 - 10^12)
```

```verilog
// Example (typical 28nm FPGA):
// T_clk = 5 ns (200 MHz), T_setup = 0.4 ns, T_comb = 0.1 ns
// T_resolve = 5 - 0.4 - 0.1 = 4.5 ns (for a single-stage synchronizer)
// τ = 30 ps, C = 10^10, f_data = 10^7 transitions/sec
//
// MTBF_1stage = exp(4.5e-9 / 30e-12) / (200e6 * 10^7 * 10^10)
//            = exp(150) / (2e25)
//            ~ 10^65 / 2e25 = 5e39 seconds — essentially infinite
//
// In practice, 2-stage synchronizers achieve MTBF >> the age of the universe.
// 3-stage synchronizers are used at very high frequencies or in safety-critical designs.

// The key insight: EACH additional synchronizer stage multiplies the MTBF
// by exp(T_clk/τ) — an exponential improvement.
```

---

### Q3. How does a 2-FF synchronizer work and how do you implement it?

**Answer:**

```verilog
// Two-stage synchronizer: two back-to-back FFs in the destination clock domain.
// FF1 may go metastable but has T_clk time to resolve before FF2 samples it.
// FF2 samples FF1's output — if FF1 resolved, FF2 sees a clean 0 or 1.
// The only failure mode is FF1 NOT resolving in T_clk time — which has
// exponentially small probability.

module ff2_synchronizer #(
    parameter STAGES = 2,  // 2 is standard; 3 for very high frequency
    parameter RESET_VAL = 0
) (
    input  clk_dst,    // destination clock
    input  rst_n_dst,  // reset synchronous to clk_dst
    input  data_in,    // asynchronous input from source domain
    output data_out    // synchronised output, safe in clk_dst domain
);
    // Shift register of STAGES flip-flops
    reg [STAGES-1:0] sync_pipe;

    // FPGA attribute to prevent the tool from merging or optimising away
    // synchroniser flip-flops (merging would eliminate the metastability benefit)
    (* ASYNC_REG = "TRUE" *) reg [STAGES-1:0] sync_ff;

    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst)
            sync_ff <= {STAGES{RESET_VAL[0]}};
        else begin
            sync_ff[0] <= data_in;                     // stage 1: may go metastable
            sync_ff[STAGES-1:1] <= sync_ff[STAGES-2:0]; // shift through remaining stages
        end
    end

    assign data_out = sync_ff[STAGES-1];

    // SYNTHESIS NOTES:
    // 1. Keep synchronizer FFs physically close (same slice/BLE) to minimise
    //    routing delay between them — maximises T_resolve.
    // 2. Xilinx: use ASYNC_REG attribute; Quartus: use synchronizer pragma.
    // 3. The two synchronizer FFs must be in the SAME clock domain — never separate.
    // 4. Do NOT add combinational logic between synchronizer FFs.
endmodule

// Parameterised synchronizer for buses — WRONG approach first:
// DO NOT synchronise individual bits of a multi-bit bus independently!
// Each bit goes through its own synchronizer and may sample at different cycles.
// This creates bit skew — the destination sees a combination of old and new bits.

// CORRECT for multi-bit: use gray code, handshake, or FIFO.
```

---

### Q4. How do you synchronise a pulse (single-cycle event) across clock domains?

**Answer:**

A single-cycle pulse in the source domain cannot be reliably caught by a 2-FF synchronizer if its width is less than one destination clock period. The pulse must be "stretched" using a toggle synchronizer.

```verilog
// Toggle synchronizer: convert a pulse to a toggle, synchronise, then detect edges.
// Guaranteed to work regardless of the frequency ratio between domains.

module pulse_synchronizer (
    // Source domain
    input  clk_src, rst_n_src,
    input  pulse_in,    // single-cycle pulse in source domain

    // Destination domain
    input  clk_dst, rst_n_dst,
    output pulse_out    // single-cycle pulse in destination domain
);
    // Stage 1: Convert pulse to toggle in source domain
    reg toggle_src;

    always @(posedge clk_src or negedge rst_n_src) begin
        if (!rst_n_src)   toggle_src <= 1'b0;
        else if (pulse_in) toggle_src <= ~toggle_src;  // flip on each pulse
    end

    // Stage 2: Synchronise toggle to destination domain
    (* ASYNC_REG = "TRUE" *) reg [2:0] sync_ff;

    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst)
            sync_ff <= 3'b0;
        else begin
            sync_ff[0] <= toggle_src;
            sync_ff[1] <= sync_ff[0];
            sync_ff[2] <= sync_ff[1];
        end
    end

    // Stage 3: Detect toggle (edge = pulse) in destination domain
    // Any change in sync_ff[2] (XOR with previous) indicates a source pulse.
    assign pulse_out = sync_ff[2] ^ sync_ff[1];

    // CONSTRAINT: source pulses must be at least 3 destination clock cycles apart.
    // Two consecutive source pulses too close together can cancel in the toggle domain.
    // If pulses are faster than this, use a FIFO instead.
endmodule
```

---

### Q5. How do you safely transfer a multi-bit signal across a clock domain?

**Answer:**

Multi-bit signals require special treatment because a 2-FF synchronizer on each bit independently leads to bit skew.

```verilog
// METHOD 1: Gray code (only works for incrementing/decrementing counters)
// Adjacent values differ by exactly 1 bit — only one bit crosses at a time.
// Even if the synchronizer samples mid-transition, it sees either old or new value.
module gray_code_counter_cdc #(
    parameter WIDTH = 4
) (
    input              clk_src, rst_n_src, en,
    input              clk_dst, rst_n_dst,
    output [WIDTH-1:0] count_dst  // synchronised counter value
);
    reg [WIDTH-1:0] count_bin;   // binary counter in source domain
    reg [WIDTH-1:0] count_gray;  // gray-coded version

    // Binary to Gray conversion: g[i] = b[i] ^ b[i+1]
    function [WIDTH-1:0] bin2gray;
        input [WIDTH-1:0] bin;
        begin bin2gray = bin ^ (bin >> 1); end
    endfunction

    // Gray to Binary conversion (for receiver, if needed)
    function [WIDTH-1:0] gray2bin;
        input [WIDTH-1:0] gray;
        integer i;
        reg [WIDTH-1:0] bin_out;
        begin
            bin_out[WIDTH-1] = gray[WIDTH-1];
            for (i = WIDTH-2; i >= 0; i = i - 1)
                bin_out[i] = bin_out[i+1] ^ gray[i];
            gray2bin = bin_out;
        end
    endfunction

    always @(posedge clk_src or negedge rst_n_src) begin
        if (!rst_n_src) begin
            count_bin  <= '0;
            count_gray <= '0;
        end else if (en) begin
            count_bin  <= count_bin + 1'b1;
            count_gray <= bin2gray(count_bin + 1'b1);
        end
    end

    // Synchronise gray-coded value (each bit can be synced independently)
    (* ASYNC_REG = "TRUE" *) reg [WIDTH-1:0] gray_sync1, gray_sync2;

    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst) begin
            gray_sync1 <= '0;
            gray_sync2 <= '0;
        end else begin
            gray_sync1 <= count_gray;
            gray_sync2 <= gray_sync1;
        end
    end

    // Convert back to binary in destination domain
    assign count_dst = gray2bin(gray_sync2);
endmodule
```

---

## Intermediate

### Q6. What is a 4-phase handshake and how does it safely transfer multi-bit data?

**Answer:**

The 4-phase handshake guarantees safe transfer of arbitrary multi-bit data without requiring a common clock or specific frequency relationship.

```verilog
// 4-phase handshake protocol:
// Phase 1: Source drives data + asserts REQ
// Phase 2: Destination samples data, asserts ACK
// Phase 3: Source deasserts REQ (data can be released)
// Phase 4: Destination deasserts ACK
// Then repeat for next transfer.

module handshake_sender #(parameter W = 32) (
    input          clk_src, rst_n_src,
    input          send,           // pulse: request new transfer
    input  [W-1:0] data_in,
    output reg     req,            // request to destination
    input          ack_raw,        // ack from destination (unsynchronised)
    output reg     busy            // sender is busy
);
    (* ASYNC_REG = "TRUE" *) reg ack_s1, ack_s2;

    // Synchronise ACK into source domain
    always @(posedge clk_src or negedge rst_n_src) begin
        if (!rst_n_src) begin ack_s1 <= 0; ack_s2 <= 0; end
        else            begin ack_s1 <= ack_raw; ack_s2 <= ack_s1; end
    end

    reg [W-1:0] data_hold;

    always @(posedge clk_src or negedge rst_n_src) begin
        if (!rst_n_src) begin
            req  <= 1'b0; busy <= 1'b0;
        end else begin
            if (!busy && send) begin
                data_hold <= data_in;
                req       <= 1'b1;   // Phase 1: assert REQ
                busy      <= 1'b1;
            end else if (req && ack_s2) begin
                req <= 1'b0;         // Phase 3: deassert REQ (ack received)
            end else if (!req && !ack_s2) begin
                busy <= 1'b0;        // Phase 4 complete: ack also deasserted
            end
        end
    end
endmodule

module handshake_receiver #(parameter W = 32) (
    input          clk_dst, rst_n_dst,
    input          req_raw,        // req from source (unsynchronised)
    output reg     ack,            // acknowledge to source
    output reg [W-1:0] data_out,
    output reg     data_valid      // pulse: new data available
);
    (* ASYNC_REG = "TRUE" *) reg req_s1, req_s2;

    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst) begin req_s1 <= 0; req_s2 <= 0; end
        else            begin req_s1 <= req_raw; req_s2 <= req_s1; end
    end

    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst) begin
            ack <= 1'b0; data_valid <= 1'b0;
        end else begin
            data_valid <= 1'b0;  // default
            if (req_s2 && !ack) begin
                ack        <= 1'b1;  // Phase 2: assert ACK
                data_valid <= 1'b1;  // data is stable — sample it
                // data_out sampled externally using req edge or data_valid
            end else if (!req_s2 && ack) begin
                ack <= 1'b0;         // Phase 4: deassert ACK
            end
        end
    end
endmodule
```

---

### Q7. How do you implement a gray-coded asynchronous FIFO?

**Answer:**

```verilog
// Asynchronous FIFO: canonical CDC design. Uses gray-coded pointers to
// safely transfer read/write address information across clock domains.
module async_fifo #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4    // depth = 2^ADDR_WIDTH = 16
) (
    // Write side
    input                    clk_w,
    input                    rst_n_w,
    input                    wr_en,
    input  [DATA_WIDTH-1:0]  din,
    output                   full,

    // Read side
    input                    clk_r,
    input                    rst_n_r,
    input                    rd_en,
    output [DATA_WIDTH-1:0]  dout,
    output                   empty
);
    localparam DEPTH = 1 << ADDR_WIDTH;

    // Shared memory
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Pointers — one extra bit for full/empty distinction
    reg [ADDR_WIDTH:0] wr_ptr_bin, rd_ptr_bin;
    wire [ADDR_WIDTH:0] wr_ptr_gray, rd_ptr_gray;

    // Gray-coded pointers synchronised to opposite domain
    (* ASYNC_REG = "TRUE" *) reg [ADDR_WIDTH:0] rd_gray_s1, rd_gray_s2;  // in write domain
    (* ASYNC_REG = "TRUE" *) reg [ADDR_WIDTH:0] wr_gray_s1, wr_gray_s2;  // in read domain

    // Binary to Gray
    assign wr_ptr_gray = wr_ptr_bin ^ (wr_ptr_bin >> 1);
    assign rd_ptr_gray = rd_ptr_bin ^ (rd_ptr_bin >> 1);

    // Write domain: update write pointer, synchronise read pointer
    always @(posedge clk_w or negedge rst_n_w) begin
        if (!rst_n_w) begin
            wr_ptr_bin <= '0;
            rd_gray_s1 <= '0;
            rd_gray_s2 <= '0;
        end else begin
            if (wr_en && !full)
                wr_ptr_bin <= wr_ptr_bin + 1'b1;
            rd_gray_s1 <= rd_ptr_gray;
            rd_gray_s2 <= rd_gray_s1;
        end
    end

    // Full flag: generated in write domain using synchronised read pointer
    // Full when write pointer (gray) == {~MSBs of synced read ptr, rest same}
    // This is the standard gray-code full detection formula.
    assign full = (wr_ptr_gray == {~rd_gray_s2[ADDR_WIDTH:ADDR_WIDTH-1],
                                    rd_gray_s2[ADDR_WIDTH-2:0]});

    // Memory write
    always @(posedge clk_w) begin
        if (wr_en && !full)
            mem[wr_ptr_bin[ADDR_WIDTH-1:0]] <= din;
    end

    // Read domain: update read pointer, synchronise write pointer
    always @(posedge clk_r or negedge rst_n_r) begin
        if (!rst_n_r) begin
            rd_ptr_bin <= '0;
            wr_gray_s1 <= '0;
            wr_gray_s2 <= '0;
        end else begin
            if (rd_en && !empty)
                rd_ptr_bin <= rd_ptr_bin + 1'b1;
            wr_gray_s1 <= wr_ptr_gray;
            wr_gray_s2 <= wr_gray_s1;
        end
    end

    // Empty flag: generated in read domain using synchronised write pointer
    // Empty when read and write gray pointers are equal
    assign empty = (rd_ptr_gray == wr_gray_s2);

    // Memory read (asynchronous read — use registered read for block RAM)
    assign dout = mem[rd_ptr_bin[ADDR_WIDTH-1:0]];

endmodule
```

---

### Q8. What CDC checks does a lint/CDC tool perform?

**Answer:**

CDC tools (e.g., Synopsys SpyGlass CDC, Cadence JasperGold CDC) perform the following checks:

**1. Unsynchronised crossing:** A signal driven in one clock domain is sampled in another without a synchronizer.

**2. Reconvergence:** Two or more signals cross a clock domain boundary and then are used together (AND, OR, mux) in the destination domain. Even with individual synchronizers, they may be sampled at different clock edges, creating a glitch window.

```verilog
// DANGEROUS reconvergence:
// en_a and data_a are in clk_a domain, each separately synchronised.
// They may not arrive at the destination in the same clk_b cycle.
// If en arrives one cycle before data, the wrong data is used.
(* ASYNC_REG = "TRUE" *) reg en_s1, en_s2;
(* ASYNC_REG = "TRUE" *) reg [7:0] data_s1, data_s2;
// ... (independent synchronisers)
always @(posedge clk_b) begin
    if (en_s2) result <= data_s2;  // reconvergence — potential mismatch!
end
// FIX: use a single synchronizer for all related signals (handshake or FIFO)
```

**3. Clock domain assertion violations:** Signals asserted in one domain not meeting minimum pulse width requirements for reliable sampling.

**4. Missing synchronizer:** A fan-out from a source domain FF reaches a destination domain FF without passing through a synchronizer.

**5. Glitch on CDC signal:** If the CDC signal is a combinational expression of source-domain signals, it may glitch on transitions, causing incorrect synchronisation.

---

### Q9. What SDC constraints should you write for a CDC interface?

**Answer:**

```tcl
# For each CDC crossing, you need one of:

# 1. set_false_path: if the path is being handled by a synchronizer (not timing-critical)
#    Use this ONLY after CDC lint has verified the synchronizer exists.
set_false_path -from [get_clocks clk_a] -to [get_clocks clk_b]
# Or for specific signals:
set_false_path -from [get_cells u_src.req_reg] -to [get_cells u_sync.req_s1]

# 2. set_max_delay -datapath_only: for synchronisers, constrain the data path
#    to arrive within one destination clock period (or less), but don't check setup.
#    This is the recommended approach for synchroniser FFs.
set_max_delay -datapath_only 4.0 -from [get_cells clk_a_domain/*] \
                                  -to [get_cells clk_b_domain/*]
# -datapath_only: ignore clock skew in the path (appropriate for CDC)

# 3. For the synchroniser itself: don't retime it
set_dont_touch [get_cells u_sync/*]

# 4. For async FIFO: false path from write domain to read domain through gray pointers
set_false_path -from [get_clocks clk_write] -to [get_cells u_fifo.rd_gray_s1]
set_false_path -from [get_clocks clk_read]  -to [get_cells u_fifo.wr_gray_s1]

# 5. Asynchronous reset: false path (reset is not a timing-critical data path)
set_false_path -from [get_ports rst_n]

# NOTE: Never use set_false_path carelessly — it tells the tool to ignore the path.
# Use it ONLY for paths where you have verified correctness by design (synchronisers,
# gray-code, handshake). Incorrectly applied false paths hide real timing violations.
```

---

## Advanced

### Q10. When is a synchronizer NOT needed for a clock domain crossing?

**Answer:**

Synchronizers are not needed in the following cases:

**1. Static signals:** Signals that are guaranteed to be stable and not changing while the destination clock is running (e.g., configuration registers that are written only during reset, then read continuously).

**2. Quasi-static signals:** Signals that change only when both clocks are halted (test modes, scan mode).

**3. Signals that originate from the same source clock:** Even if they are in different power domains, if they are synchronous to the same clock, metastability cannot occur.

**4. One-directional gating with proper timing:** If signal A can only be set/cleared by a handshake protocol that guarantees it is stable before the destination samples it.

**5. Reset signals:** Asynchronous reset assertion does not need a synchronizer (assertion is safe at any time). However, de-assertion DOES need a reset synchronizer to prevent one domain from coming out of reset while another is still in reset.

```verilog
// Reset synchronizer: synchronise the de-assertion of reset
module reset_synchronizer (
    input  clk,
    input  async_rst_n,   // asynchronous active-low reset input
    output reg sync_rst_n  // synchronous de-assertion
);
    reg rst_meta;
    // Asynchronous assertion, synchronous de-assertion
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

### Q11. What is a clock gating synchroniser and how do you safely gate a clock?

**Answer:**

Gating a clock with combinational logic can produce glitches on the gated clock — a fatal problem. The safe pattern uses an enable FF that updates only when the ungated clock is low.

```verilog
// UNSAFE: combinational clock gate
assign gated_clk = clk & enable;  // enable may change while clk=1 -> glitch!

// SAFE: integrated clock gate (ICG) — standard in ASIC design
// The latch (level-sensitive) updates only when clk=0 (latch is transparent).
// This ensures the enable is stable before clk rises.
module clock_gate (
    input  clk,
    input  enable,       // enable is in the same clock domain as clk
    input  test_enable,  // for DFT — bypasses gate during test
    output gated_clk
);
    reg enable_latched;

    // Negative-level latch: transparent when clk=0
    // enable must be stable before clk rises (standard setup time)
    always @(clk or enable or test_enable) begin
        if (!clk)  // latch is transparent when clock is low
            enable_latched = enable | test_enable;
    end

    assign gated_clk = clk & enable_latched;

    // NOTE: In RTL synthesis, do NOT model clock gates this way.
    // Use standard cell ICG (integrated clock gating) primitives:
    // CGCEN or similar — the synthesis tool should infer them from:
    // always @(posedge clk) if (en) reg_data <= data;
    // Vivado/Quartus automatically insert ICG cells for clock enable patterns.
endmodule
```

---

### Q12. How do you handle CDC for a bus with an associated valid signal?

**Answer:**

A valid + bus pattern requires that the bus is stable before the valid is asserted, and the receiver must latch the bus data using the synchronised valid.

```verilog
// WRONG: synchronise valid and bus independently
// Bus bits may lag or lead the valid across different synchronisers.
// en may arrive in a different clk_b cycle than the bus bits.

// CORRECT: Two-phase approach
// Phase 1: Data is driven and held stable in source domain.
// Phase 2: Valid (toggle) is sent via pulse synchroniser.
// Destination: when valid_dst pulses, the bus is stable and can be sampled.

module bus_with_valid_cdc #(parameter W = 32) (
    input              clk_src, rst_n_src,
    input  [W-1:0]     data_src,
    input              valid_src,   // source valid (stays high for multiple cycles)

    input              clk_dst, rst_n_dst,
    output reg [W-1:0] data_dst,
    output reg         valid_dst
);
    // Register and hold data in source domain until acknowledged
    reg [W-1:0] data_hold;
    reg         req_toggle;
    reg         busy;

    always @(posedge clk_src or negedge rst_n_src) begin
        if (!rst_n_src) begin
            data_hold  <= '0;
            req_toggle <= 1'b0;
            busy       <= 1'b0;
        end else begin
            if (valid_src && !busy) begin
                data_hold  <= data_src;  // capture data
                req_toggle <= ~req_toggle;  // toggle to signal new data
                busy       <= 1'b1;
            end
            // busy cleared when ack received (not shown for brevity)
        end
    end

    // Synchronise toggle to destination domain (3-FF for edge detection)
    (* ASYNC_REG = "TRUE" *) reg req_s1, req_s2, req_s3;

    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst) begin
            req_s1 <= 0; req_s2 <= 0; req_s3 <= 0;
        end else begin
            req_s1 <= req_toggle;
            req_s2 <= req_s1;
            req_s3 <= req_s2;
        end
    end

    wire req_pulse = req_s2 ^ req_s3;  // edge detect

    // In the destination domain: sample data when req_pulse fires.
    // Data has been stable since before the toggle was sent, so it is
    // guaranteed to be valid at this point.
    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst) begin
            data_dst  <= '0;
            valid_dst <= 1'b0;
        end else begin
            valid_dst <= 1'b0;
            if (req_pulse) begin
                data_dst  <= data_hold;  // data_hold is stable (CDC correct)
                valid_dst <= 1'b1;
            end
        end
    end
endmodule
```

---

### Q13. What is the reconvergence problem in CDC and how do you fix it?

**Answer:**

Reconvergence occurs when multiple signals from the same source clock domain each cross to a destination clock domain through separate synchronisers, then are combined (e.g., ANDed, compared, decoded) in the destination domain. Because each synchroniser operates independently, the signals can arrive in different destination clock cycles, creating a window where inconsistent combinations are visible.

```verilog
// EXAMPLE: 2-bit state from clk_a, synchronised and decoded in clk_b

// Two bits of state — independently synchronised:
(* ASYNC_REG = "TRUE" *) reg [1:0] state_s1, state_s2;

always @(posedge clk_b) begin
    state_s1 <= state_src;   // each bit has its own metastability window
    state_s2 <= state_s1;
end

// PROBLEM: if state transitions from 2'b01 to 2'b10:
//   Bit 0: captured as 0 in cycle N
//   Bit 1: captured as 1 in cycle N (or cycle N+1, depending on timing)
// During transition, state_s2 may momentarily be 2'b00 or 2'b11 — illegal states!
always @(*) begin
    case (state_s2)
        2'b00: /* IDLE */
        2'b01: /* A */
        2'b10: /* B */
        2'b11: /* illegal! */
    endcase
end

// SOLUTIONS:
// 1. Use a FIFO — the only universally safe solution for multi-bit data.
// 2. Use a handshake — source holds multi-bit data stable until receiver acknowledges.
// 3. Use gray code — if and only if state transitions are sequential (0->1->2->3->0).
//    Gray code guarantees single-bit transitions between adjacent states,
//    but NOT for non-adjacent jumps (e.g., state 0 -> state 3).
// 4. Qualify all multi-bit reads with a "data valid" signal from the same synchroniser.
```

---

### Q14. How do you verify CDC correctness using formal methods?

**Answer:**

Formal CDC verification tools model clock domain crossing mathematically to prove that all crossings are safe. This supplements (but does not replace) simulation.

**Formal CDC methodology:**
1. **CDC detection:** Identify all signals that cross clock domain boundaries.
2. **Synchroniser recognition:** Classify each crossing as synchronised or unsynchronised.
3. **Structural checks:** Verify synchroniser topology (correct number of stages, no combinational logic between FFs).
4. **Reconvergence analysis:** Identify all destination-domain nets that fanin from multiple CDC paths; verify they are coherent.
5. **Protocol verification:** For handshakes and FIFOs, formally prove that the protocol guarantees data integrity.

```verilog
// Formal verification assertions (SVA in SystemVerilog):

// Assert that wr_ptr_gray changes by at most 1 bit per cycle (gray code property)
// property gray_code_prop;
//   @(posedge clk_w) $onehot0(wr_ptr_gray ^ $past(wr_ptr_gray));
// endproperty
// assert property (gray_code_prop);

// Assert FIFO never overflows:
// property no_overflow;
//   @(posedge clk_w) not (wr_en && full);
// endproperty
// assert property (no_overflow);

// Assert data integrity: data written to FIFO appears unchanged at read side
// (This requires a more complex checker — typically done with a scoreboard in simulation)

// Tools: Synopsys SpyGlass CDC, Cadence JasperGold CDC Verification App,
//        Mentor Questa Formal CDC
```

---

### Q15. What is a "slow to fast" vs "fast to slow" crossing, and does the direction matter?

**Answer:**

```verilog
// SLOW TO FAST (source slower than destination — f_src < f_dst):
// Example: 10 MHz source, 100 MHz destination.
// The destination can sample the source signal many times per source clock period.
// A 2-FF synchroniser works well: the source signal is stable for 100 ns;
// the destination has 10 ns cycles — plenty of time to resolve metastability.
// KEY: No pulses narrower than 2 destination clock periods should cross directly.

// FAST TO SLOW (source faster than destination — f_src > f_dst):
// Example: 100 MHz source, 10 MHz destination.
// DANGER: A single-cycle pulse in the fast domain (10 ns wide) may be MISSED
// entirely by the slow domain's synchroniser (100 ns cycle).
// The synchroniser may sample the signal when it is 0 (before or after the pulse).

// RULE: A signal must be stable for at least (N_sync + 1) destination clock periods
// to be reliably caught by an N-stage synchroniser.
// For a 2-FF synchroniser sampling at 10 MHz: stable for at least 300 ns.
// A 10 ns pulse at 100 MHz is far too short.

// SOLUTIONS for fast-to-slow:
// 1. Toggle synchroniser (pulse -> toggle -> edge detect) — catches any pulse
// 2. FIFO — buffers fast bursts for slow consumer
// 3. Stretch the pulse in the fast domain to > 3 slow clock periods:

module pulse_stretcher #(
    parameter STRETCH = 4  // must be > 3x the slow/fast period ratio + 1
) (
    input  clk_fast, rst_n,
    input  pulse_in,
    output reg pulse_out
);
    reg [$clog2(STRETCH)-1:0] cnt;

    always @(posedge clk_fast or negedge rst_n) begin
        if (!rst_n) begin
            cnt <= '0; pulse_out <= 1'b0;
        end else begin
            if (pulse_in) begin
                cnt <= STRETCH - 1;
                pulse_out <= 1'b1;
            end else if (cnt > 0) begin
                cnt <= cnt - 1'b1;
            end else begin
                pulse_out <= 1'b0;
            end
        end
    end
endmodule
```

---

### Q16. How do you debug a CDC metastability failure in simulation?

**Answer:**

Metastability is non-deterministic — it may not reproduce consistently. Debugging requires:

```verilog
// 1. INJECT METASTABILITY IN SIMULATION using a testbench force:
//    Drive data_src to change exactly at the clk_dst rising edge.
module tb_metastability_inject;
    reg clk_a, clk_b, data_a;
    // ...

    // Inject: change data_a at the EXACT moment clk_b rises
    // This maximises the probability of causing a metastability event in simulation.
    // In 4-state simulation, the FF output becomes X if hold time is violated.
    initial begin
        @(posedge clk_b);   // wait for rising edge
        data_a = ~data_a;   // change at exact rising edge — races with clk_b
        // If the simulator processes the clk_b event and data_a change simultaneously,
        // the synchroniser FF may capture X.
    end
endmodule

// 2. CHECK FOR X PROPAGATION in simulation after synchroniser output.
//    If X appears downstream of the synchroniser, the synchroniser caught a
//    metastable event. This is expected at the first FF but should NOT propagate
//    past the second FF (under normal conditions).

// 3. VERIFY HOLD TIMES between source and synchroniser FF using static timing analysis.
//    The hold time of the synchroniser FF must be met — if the source drives the
//    synchroniser FF with less than the hold time margin, the FF will always fail.

// 4. USE SIMULATION WITH METASTABILITY MODELS:
//    Tools like Mentor ModelSim can inject metastability injection profiles.
//    VHDL: use metastability injection libraries (VITAL models).
//    Verilog: use specify blocks with timing checks.
```

---

### Q17. What is a "safe" vs "unsafe" multibit CDC approach?

**Answer:**

| Technique | Safe? | Conditions |
|---|---|---|
| Independent 2-FF sync per bit | UNSAFE | Reconvergence issue — bits arrive in different cycles |
| Gray-coded counter | SAFE | Only for sequential counters (adjacent transitions) |
| Handshake (4-phase) | SAFE | Any data, any frequency ratio, low bandwidth |
| Asynchronous FIFO | SAFE | Any data, burst transfers, higher bandwidth |
| Enable + data register | SAFE IF | Enable and data must be stable together before enable asserts |
| Mux-based crossbar | Context-dependent | Must verify all paths and timing |

```verilog
// SAFE pattern: enable qualifies data, both from same source domain,
// enable goes through synchroniser, data is held stable.
// This is only safe if the source holds data stable from BEFORE enable asserts
// until AFTER the destination has sampled it (via synchronised enable).

// UNSAFE pattern (common mistake):
// Data and enable are both from source domain, independently synchronised.
// Even with synchronisers, data and enable may arrive in different dest cycles.
```

---

### Q18. How do you handle power domain crossings that also involve clock domain crossings?

**Answer:**

When a signal crosses both a clock domain boundary AND a power domain boundary (different supply voltages), additional level-shifting is required before synchronisation.

```verilog
// RTL representation — actual level shifting is done by standard cells:
module power_domain_cdc (
    // Source domain: VDD_SRC = 1.8V, clk_src = 100 MHz
    input  clk_src, rst_n_src,
    input  data_src,            // 1.8V logic level

    // Destination domain: VDD_DST = 3.3V, clk_dst = 50 MHz
    input  clk_dst, rst_n_dst,
    output data_dst             // 3.3V logic level
);
    // Step 1: Level shift (in synthesis, this becomes a level-shift cell)
    // The RTL model uses the wire directly; the synthesis tool inserts the cell
    // based on UPF (Unified Power Format) specifications.
    wire data_shifted = data_src;  // tool inserts LS cell here based on UPF

    // Step 2: Synchronise (2-FF in destination domain)
    (* ASYNC_REG = "TRUE" *) reg s1, s2;
    always @(posedge clk_dst or negedge rst_n_dst) begin
        if (!rst_n_dst) begin s1 <= 0; s2 <= 0; end
        else            begin s1 <= data_shifted; s2 <= s1; end
    end

    assign data_dst = s2;

    // NOTE: The level shifter must be inserted BEFORE the synchroniser,
    // not after. The synchroniser FFs must be powered by VDD_DST.
    // UPF constraints specify: create_power_domain, set_level_shifter, etc.
endmodule
```
