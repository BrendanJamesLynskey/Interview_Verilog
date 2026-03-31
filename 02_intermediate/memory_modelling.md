# Verilog Memory Modelling — Interview Preparation

## Topics Covered
Register files, single-port and dual-port RAM, ROM, `$readmemh`/`$readmemb`, synchronous vs asynchronous read, inferring block RAM on FPGA, write-first vs read-first vs no-change modes, byte enables.

---

## Fundamentals

### Q1. How do you declare and use a 2D array (memory) in Verilog?

**Answer:**

```verilog
module memory_declaration;
    // 2D register array: [data range] name [address range]
    // Verilog-2001 syntax — both ranges must be present

    // 256 x 8-bit memory (byte-wide, 256 locations)
    reg [7:0] mem_256x8 [0:255];

    // 1024 x 32-bit memory (word-wide, 1K locations)
    reg [31:0] mem_1k [0:1023];

    // Parameterised declaration (requires parameters)
    parameter DEPTH = 512;
    parameter WIDTH = 16;
    reg [WIDTH-1:0] param_mem [0:DEPTH-1];

    // Access syntax
    reg [7:0]  byte_read;
    reg [31:0] word_read;
    integer i;

    initial begin
        // Write individual elements
        mem_256x8[0]   = 8'hAA;
        mem_256x8[255] = 8'h55;
        mem_1k[0]      = 32'hDEAD_BEEF;

        // Read elements
        byte_read = mem_256x8[0];     // 8'hAA
        word_read = mem_1k[0];        // 32'hDEAD_BEEF

        // Initialise with loop
        for (i = 0; i < 256; i = i + 1)
            mem_256x8[i] = i[7:0];

        // IMPORTANT: you cannot read/write a partial element with a range select
        // on the address dimension. This is NOT valid:
        //   mem_256x8[5][3:0]  -- reading lower nibble -- IS valid (part-select on data)
        //   mem_256x8[3:0]     -- this is a range on the address -- NOT valid
        byte_read = mem_256x8[5][3:0];  // valid: low nibble of element 5
    end
endmodule
```

**Common pitfall:** The declaration syntax puts the data width first and the address range second. Many beginners swap these, producing wrong-width memories.

---

### Q2. What is the difference between synchronous and asynchronous memory read?

**Answer:**

```verilog
// ASYNCHRONOUS READ: output changes immediately when address changes.
// Transparent — no clock needed for read.
// Models: ROM lookups, register files in simple datapaths.
// FPGA risk: asynchronous read from block RAM is often NOT supported;
//            the tool falls back to distributed LUT-based RAM (slower, larger).
module async_read_mem #(
    parameter ADDR_W = 8,
    parameter DATA_W = 32
) (
    input                  wr_clk,
    input                  wr_en,
    input  [ADDR_W-1:0]    wr_addr,
    input  [DATA_W-1:0]    wr_data,
    input  [ADDR_W-1:0]    rd_addr,      // no clock for read
    output [DATA_W-1:0]    rd_data       // changes combinationally
);
    reg [DATA_W-1:0] mem [0:(1<<ADDR_W)-1];

    // Synchronous write
    always @(posedge wr_clk) begin
        if (wr_en) mem[wr_addr] <= wr_data;
    end

    // Asynchronous read — continuous assignment
    assign rd_data = mem[rd_addr];
endmodule

// SYNCHRONOUS READ: output registers on the clock edge.
// Preferred for FPGA block RAMs (Xilinx BRAM, Intel M20K).
// Models one cycle of read latency.
module sync_read_mem #(
    parameter ADDR_W = 8,
    parameter DATA_W = 32
) (
    input                  clk,
    input                  wr_en,
    input  [ADDR_W-1:0]    wr_addr, rd_addr,
    input  [DATA_W-1:0]    wr_data,
    output reg [DATA_W-1:0] rd_data
);
    reg [DATA_W-1:0] mem [0:(1<<ADDR_W)-1];

    always @(posedge clk) begin
        if (wr_en) mem[wr_addr] <= wr_data;
        rd_data <= mem[rd_addr];  // registered read — 1 cycle latency
    end
endmodule
```

**Interview key point:** Synchronous read maps cleanly to FPGA block RAM and is the strongly preferred style. Asynchronous read may prevent block RAM inference, causing a large area penalty on FPGA.

---

### Q3. How do you initialise memory from a file using `$readmemh` and `$readmemb`?

**Answer:**

```verilog
module rom_from_file #(
    parameter ADDR_W  = 8,
    parameter DATA_W  = 32,
    parameter MEM_FILE = "program.hex"
) (
    input  [ADDR_W-1:0] addr,
    output [DATA_W-1:0] data
);
    reg [DATA_W-1:0] mem [0:(1<<ADDR_W)-1];

    // $readmemh: read hexadecimal values from file
    // $readmemb: read binary values from file
    initial begin
        $readmemh(MEM_FILE, mem);
        // With address range: only load into addresses 0..15
        // $readmemh(MEM_FILE, mem, 0, 15);
    end

    assign data = mem[addr];  // asynchronous ROM read
endmodule

// program.hex file format for $readmemh:
// - One hex value per line (no 0x prefix)
// - Spaces, newlines, underscores ignored
// - @address directives set the load address:
//   @00 DEADBEEF
//   @10 CAFEBABE
// - // and /* */ comments supported

// program.bin file format for $readmemb:
// - One binary value per line
// - Same @ directive and comment syntax

// Synthesis support:
// $readmemh in an initial block IS synthesizable for block ROM initialisation
// on most FPGA tools (Xilinx, Intel, Lattice). The synthesis tool reads the file
// and hard-codes the values into the ROM primitive.

// For simulation-only initialisation (not ROM), use in initial block without
// the need for synthesis support.
```

---

### Q4. What are the three read-during-write modes for synchronous RAMs?

**Answer:**

When a read and write happen simultaneously to the same address, the read data depends on the mode:

```verilog
// MODE 1: READ-FIRST (old data) — read sees the value BEFORE the write
// This is the default for many Xilinx block RAMs
module read_first_ram #(parameter AW = 8, parameter DW = 32) (
    input             clk, wr_en,
    input  [AW-1:0]   addr,
    input  [DW-1:0]   wr_data,
    output reg [DW-1:0] rd_data
);
    reg [DW-1:0] mem [0:(1<<AW)-1];
    always @(posedge clk) begin
        if (wr_en) mem[addr] <= wr_data;  // write
        rd_data <= mem[addr];             // read: samples BEFORE write (old data)
    end
endmodule

// MODE 2: WRITE-FIRST (new data) — read sees the value AFTER the write
// Also called "transparent" mode
module write_first_ram #(parameter AW = 8, parameter DW = 32) (
    input             clk, wr_en,
    input  [AW-1:0]   addr,
    input  [DW-1:0]   wr_data,
    output reg [DW-1:0] rd_data
);
    reg [DW-1:0] mem [0:(1<<AW)-1];
    always @(posedge clk) begin
        if (wr_en) begin
            mem[addr] <= wr_data;
            rd_data   <= wr_data;  // bypass: read sees new data
        end else begin
            rd_data <= mem[addr];
        end
    end
endmodule

// MODE 3: NO-CHANGE — read data holds its previous value when write occurs
// Most power-efficient; supported by Intel block RAMs
module no_change_ram #(parameter AW = 8, parameter DW = 32) (
    input             clk, wr_en,
    input  [AW-1:0]   addr,
    input  [DW-1:0]   wr_data,
    output reg [DW-1:0] rd_data
);
    reg [DW-1:0] mem [0:(1<<AW)-1];
    always @(posedge clk) begin
        if (wr_en) begin
            mem[addr] <= wr_data;
            // rd_data NOT updated — holds previous value
        end else begin
            rd_data <= mem[addr];
        end
    end
endmodule
```

**Interview tip:** Know which mode each target FPGA block RAM defaults to. Mismatching the RTL model to the physical primitive causes functional simulation vs post-place-and-route mismatches.

---

## Intermediate

### Q5. How do you model a synchronous single-port RAM?

**Answer:**

```verilog
module single_port_ram #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 10   // 1K locations
) (
    input                    clk,
    input                    wr_en,
    input  [ADDR_WIDTH-1:0]  addr,
    input  [DATA_WIDTH-1:0]  wr_data,
    output reg [DATA_WIDTH-1:0] rd_data
);
    localparam DEPTH = 1 << ADDR_WIDTH;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Single port: one address for both read and write
    // Read-first behaviour on simultaneous access
    always @(posedge clk) begin
        if (wr_en)
            mem[addr] <= wr_data;
        rd_data <= mem[addr];  // read-first: old value if wr_en same cycle
    end

    // Optional: initialise to zero for simulation cleanliness
    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1)
            mem[i] = {DATA_WIDTH{1'b0}};
    end
endmodule
```

---

### Q6. How do you model a true dual-port RAM with independent clocks?

**Answer:**

```verilog
// True dual-port RAM: port A and port B each have independent
// address, data, clock, and write enable.
// Both ports can read and write simultaneously to different addresses.
// Simultaneous read/write to the SAME address is undefined (tool-specific).
module true_dual_port_ram #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 10
) (
    // Port A
    input                    clk_a,
    input                    we_a,
    input  [ADDR_WIDTH-1:0]  addr_a,
    input  [DATA_WIDTH-1:0]  din_a,
    output reg [DATA_WIDTH-1:0] dout_a,

    // Port B
    input                    clk_b,
    input                    we_b,
    input  [ADDR_WIDTH-1:0]  addr_b,
    input  [DATA_WIDTH-1:0]  din_b,
    output reg [DATA_WIDTH-1:0] dout_b
);
    localparam DEPTH = 1 << ADDR_WIDTH;
    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    // Port A — independent clock
    always @(posedge clk_a) begin
        if (we_a)  mem[addr_a] <= din_a;
        dout_a <= mem[addr_a];
    end

    // Port B — independent clock
    always @(posedge clk_b) begin
        if (we_b)  mem[addr_b] <= din_b;
        dout_b <= mem[addr_b];
    end
endmodule

// Note: In a true FPGA block RAM (Xilinx BRAM, Intel M20K), the collision
// behaviour when both ports access the same address simultaneously depends
// on the primitive's documentation — typically undefined or device-specific.
// In simulation with the above model, the last `always` block to execute wins,
// which is non-deterministic for the same-address simultaneous case.
```

---

### Q7. How do you implement a simple register file (like a CPU register file)?

**Answer:**

```verilog
// 32-entry, 32-bit register file with:
// - Two read ports (combinational/asynchronous)
// - One write port (synchronous)
// - Register 0 is hardwired to zero (RISC-V convention)
module register_file #(
    parameter NUM_REGS   = 32,
    parameter DATA_WIDTH = 32
) (
    input                          clk,
    // Write port
    input                          wr_en,
    input  [$clog2(NUM_REGS)-1:0]  wr_addr,
    input  [DATA_WIDTH-1:0]        wr_data,
    // Read port A
    input  [$clog2(NUM_REGS)-1:0]  rd_addr_a,
    output [DATA_WIDTH-1:0]        rd_data_a,
    // Read port B
    input  [$clog2(NUM_REGS)-1:0]  rd_addr_b,
    output [DATA_WIDTH-1:0]        rd_data_b
);
    localparam ADDR_W = $clog2(NUM_REGS);

    reg [DATA_WIDTH-1:0] regs [0:NUM_REGS-1];

    // Initialise all registers to 0 (synthesis: tool may or may not respect this)
    integer i;
    initial for (i = 0; i < NUM_REGS; i = i + 1) regs[i] = '0;

    // Synchronous write — register 0 cannot be written (hardwired zero)
    always @(posedge clk) begin
        if (wr_en && wr_addr != '0)
            regs[wr_addr] <= wr_data;
    end

    // Asynchronous read — register 0 always returns 0
    assign rd_data_a = (rd_addr_a == '0) ? '0 : regs[rd_addr_a];
    assign rd_data_b = (rd_addr_b == '0) ? '0 : regs[rd_addr_b];

    // READ-AFTER-WRITE FORWARDING (bypass / data hazard resolution):
    // If reading and writing the same address in the same cycle, the read
    // returns the NEW value (write-first behaviour for reads). Uncomment if needed:
    // assign rd_data_a = (wr_en && rd_addr_a == wr_addr && wr_addr != '0)
    //                    ? wr_data : regs[rd_addr_a];
endmodule
```

---

### Q8. How do you model a ROM in Verilog for synthesis?

**Answer:**

```verilog
// Method 1: case statement ROM — portable, infers LUT-based or block ROM
module case_rom #(
    parameter ADDR_W = 4,
    parameter DATA_W = 8
) (
    input  [ADDR_W-1:0] addr,
    output reg [DATA_W-1:0] data
);
    always @(*) begin
        case (addr)
            4'd0:  data = 8'h3C;
            4'd1:  data = 8'h66;
            4'd2:  data = 8'h60;
            4'd3:  data = 8'h3C;
            4'd4:  data = 8'h06;
            4'd5:  data = 8'h66;
            4'd6:  data = 8'h3C;
            4'd7:  data = 8'h00;
            default: data = 8'h00;
        endcase
    end
endmodule

// Method 2: initialised array ROM — preferred for large ROMs
// Synthesis tools infer block RAM when the array is large enough
module array_rom #(
    parameter ADDR_W   = 8,
    parameter DATA_W   = 32,
    parameter MEM_FILE = "rom_data.hex"
) (
    input              clk,
    input  [ADDR_W-1:0] addr,
    output reg [DATA_W-1:0] data
);
    localparam DEPTH = 1 << ADDR_W;
    reg [DATA_W-1:0] rom [0:DEPTH-1];

    initial $readmemh(MEM_FILE, rom);

    // Synchronous read — maps to block ROM on FPGA
    always @(posedge clk)
        data <= rom[addr];
endmodule

// Method 3: Xilinx ROM inference with attribute
(* rom_style = "block" *)
reg [31:0] block_rom [0:255];
// (*rom_style="distributed"*) for LUT-based ROM
```

---

### Q9. How do you add byte-enable support to a RAM?

**Answer:**

```verilog
// Byte-enable RAM: allows partial word writes (individual byte lanes)
// Common in processor memory interfaces
module byte_enable_ram #(
    parameter DATA_WIDTH = 32,    // must be multiple of 8
    parameter ADDR_WIDTH = 10
) (
    input                        clk,
    input  [DATA_WIDTH/8-1:0]   be,       // byte enable, 1 bit per byte
    input                        wr_en,
    input  [ADDR_WIDTH-1:0]      addr,
    input  [DATA_WIDTH-1:0]      wr_data,
    output reg [DATA_WIDTH-1:0]  rd_data
);
    localparam DEPTH    = 1 << ADDR_WIDTH;
    localparam NUM_BYTES = DATA_WIDTH / 8;

    reg [DATA_WIDTH-1:0] mem [0:DEPTH-1];

    integer b;
    always @(posedge clk) begin
        if (wr_en) begin
            for (b = 0; b < NUM_BYTES; b = b + 1) begin
                if (be[b])
                    mem[addr][b*8 +: 8] <= wr_data[b*8 +: 8];
            end
        end
        rd_data <= mem[addr];
    end
endmodule

// Example: 32-bit word, be=4'b0011 writes only bytes 0 and 1
// be=4'b1111 writes all four bytes
// be=4'b0000 is a no-write (read-only cycle)
```

---

### Q10. What is block RAM inference and what coding patterns trigger or prevent it?

**Answer:**

FPGA block RAMs (Xilinx BRAM, Intel M20K/MLAB) are large, power-efficient memory primitives. The synthesiser will infer them automatically when the RTL matches certain patterns.

```verilog
// PATTERNS THAT INFER BLOCK RAM:
// 1. Synchronous write + synchronous read (most reliable)
// 2. Array large enough (tool-dependent threshold, typically > 512 bits)
// 3. No combinational feedback loops through the memory

// INFERS block RAM on most tools:
module bram_inferred (
    input         clk,
    input         wr_en,
    input  [9:0]  addr_w, addr_r,
    input  [31:0] din,
    output reg [31:0] dout
);
    reg [31:0] mem [0:1023];  // 32Kbit — above threshold
    always @(posedge clk) begin
        if (wr_en) mem[addr_w] <= din;
        dout <= mem[addr_r];
    end
endmodule

// PREVENTS block RAM inference (forces distributed RAM or registers):
// 1. Asynchronous read: assign dout = mem[addr];
// 2. Reset on every element: initial for (...) mem[i]=0;
//    (Some tools don't support block RAM initialisation via reset)
// 3. Reading data before write completes (write-first mode not supported on target)
// 4. Conditional read (if rd_en) — some tools cannot infer block RAM
// 5. Array is too small (tool maps to registers instead)

// EXPLICIT PRIMITIVE INSTANTIATION (avoids inference ambiguity):
// Xilinx: BRAM_SDP_MACRO, RAMB18E2, RAMB36E2
// Intel:  altsyncram, altera_syncram

// Tool attributes to force inference mode:
(* ram_style = "block" *)       reg [31:0] mem_block [0:1023];  // Xilinx
(* ramstyle = "M20K" *)         reg [31:0] mem_m20k  [0:1023];  // Intel
```

---

## Advanced

### Q11. How do you implement a FIFO using a dual-port RAM?

**Answer:**

```verilog
// Synchronous FIFO built on a dual-port RAM
// Separate read and write pointers, same clock domain
module sync_fifo_with_ram #(
    parameter DATA_WIDTH = 32,
    parameter DEPTH      = 16   // must be power of 2
) (
    input                    clk, rst_n,
    input                    wr_en, rd_en,
    input  [DATA_WIDTH-1:0]  din,
    output [DATA_WIDTH-1:0]  dout,
    output                   full,
    output                   empty,
    output [$clog2(DEPTH):0] count    // number of entries
);
    localparam ADDR_W = $clog2(DEPTH);

    reg [ADDR_W:0] wr_ptr, rd_ptr;  // one extra bit for full/empty

    assign full  = (wr_ptr[ADDR_W] != rd_ptr[ADDR_W]) &&
                   (wr_ptr[ADDR_W-1:0] == rd_ptr[ADDR_W-1:0]);
    assign empty = (wr_ptr == rd_ptr);
    assign count = wr_ptr - rd_ptr;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_ptr <= '0;
            rd_ptr <= '0;
        end else begin
            if (wr_en && !full)  wr_ptr <= wr_ptr + 1'b1;
            if (rd_en && !empty) rd_ptr <= rd_ptr + 1'b1;
        end
    end

    // Dual-port RAM: write on wr_ptr, read on rd_ptr
    simple_dp_ram #(.DATA_WIDTH(DATA_WIDTH), .ADDR_WIDTH(ADDR_W)) u_ram (
        .clk     (clk),
        .wr_en   (wr_en && !full),
        .wr_addr (wr_ptr[ADDR_W-1:0]),
        .wr_data (din),
        .rd_addr (rd_ptr[ADDR_W-1:0]),
        .rd_data (dout)
    );
endmodule

module simple_dp_ram #(
    parameter DATA_WIDTH = 32,
    parameter ADDR_WIDTH = 4
) (
    input                    clk, wr_en,
    input  [ADDR_WIDTH-1:0]  wr_addr, rd_addr,
    input  [DATA_WIDTH-1:0]  wr_data,
    output reg [DATA_WIDTH-1:0] rd_data
);
    reg [DATA_WIDTH-1:0] mem [0:(1<<ADDR_WIDTH)-1];
    always @(posedge clk) begin
        if (wr_en) mem[wr_addr] <= wr_data;
        rd_data <= mem[rd_addr];
    end
endmodule
```

---

### Q12. How do you handle read-after-write hazards in a pipelined memory interface?

**Answer:**

When a write and a subsequent read to the same address are in-flight simultaneously, the read may return stale data. This is solved with forwarding (bypassing).

```verilog
module memory_with_forwarding #(
    parameter ADDR_W = 8,
    parameter DATA_W = 32
) (
    input               clk, rst_n,
    input               wr_en,
    input  [ADDR_W-1:0] wr_addr, rd_addr,
    input  [DATA_W-1:0] wr_data,
    output [DATA_W-1:0] rd_data
);
    reg [DATA_W-1:0] mem [0:(1<<ADDR_W)-1];
    reg [DATA_W-1:0] rd_data_raw;

    // Register write address and data for forwarding check (1-cycle delayed)
    reg             wr_en_d;
    reg [ADDR_W-1:0] wr_addr_d;
    reg [DATA_W-1:0] wr_data_d;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wr_en_d   <= 1'b0;
            wr_addr_d <= '0;
            wr_data_d <= '0;
        end else begin
            if (wr_en) mem[wr_addr] <= wr_data;
            rd_data_raw <= mem[rd_addr];
            wr_en_d   <= wr_en;
            wr_addr_d <= wr_addr;
            wr_data_d <= wr_data;
        end
    end

    // Forward if the read address matches a pending write
    assign rd_data = (wr_en_d && (wr_addr_d == rd_addr)) ? wr_data_d : rd_data_raw;
endmodule
```

---

### Q13. How do you use `$readmemh` with address offsets to load a sparse ROM?

**Answer:**

```verilog
module sparse_rom #(
    parameter ADDR_W = 16,
    parameter DATA_W = 32
) ();
    reg [DATA_W-1:0] rom [0:(1<<ADDR_W)-1];

    initial begin
        // Initialise entire ROM to 0 first
        integer i;
        for (i = 0; i < (1 << ADDR_W); i = i + 1)
            rom[i] = 32'h0000_0000;  // NOP

        // Load code section at offset 0x0000
        $readmemh("bootloader.hex", rom, 16'h0000, 16'h00FF);

        // Load data section at offset 0x1000
        $readmemh("constants.hex", rom, 16'h1000, 16'h10FF);
    end

    // bootloader.hex can also use @ directives:
    // @0000 DEADBEEF CAFEBABE ...
    // @0010 12345678 ...
    // The @ address is relative to the array base address
endmodule
```

---

### Q14. What is a content-addressable memory (CAM) and how do you model one?

**Answer:**

A CAM searches the entire memory in parallel for a given data value and returns the matching address(es). Used in TLBs, routing tables, and caches.

```verilog
module cam #(
    parameter DEPTH      = 16,
    parameter DATA_WIDTH = 32
) (
    input                       clk, rst_n,
    // Write port
    input                       wr_en,
    input  [$clog2(DEPTH)-1:0]  wr_addr,
    input  [DATA_WIDTH-1:0]     wr_data,
    // Search port
    input  [DATA_WIDTH-1:0]     search_data,
    output [DEPTH-1:0]          match_flags,  // one bit per entry
    output                      hit,
    output [$clog2(DEPTH)-1:0]  match_addr    // first matching address (priority encoded)
);
    reg [DATA_WIDTH-1:0] cam_mem [0:DEPTH-1];
    reg                  valid   [0:DEPTH-1]; // valid bit per entry

    integer i;
    initial begin
        for (i = 0; i < DEPTH; i = i + 1) begin
            cam_mem[i] = '0;
            valid[i]   = 1'b0;
        end
    end

    // Synchronous write
    always @(posedge clk) begin
        if (wr_en) begin
            cam_mem[wr_addr] <= wr_data;
            valid[wr_addr]   <= 1'b1;
        end
    end

    // Combinational parallel search — all entries compared simultaneously
    genvar g;
    generate
        for (g = 0; g < DEPTH; g = g + 1) begin : gen_compare
            assign match_flags[g] = valid[g] && (cam_mem[g] == search_data);
        end
    endgenerate

    assign hit = |match_flags;  // any bit set = hit

    // Priority encoder for first match (lowest index wins)
    integer j;
    reg [$clog2(DEPTH)-1:0] match_addr_r;
    always @(*) begin
        match_addr_r = '0;
        for (j = DEPTH-1; j >= 0; j = j - 1) begin
            if (match_flags[j]) match_addr_r = j[$clog2(DEPTH)-1:0];
        end
    end
    assign match_addr = match_addr_r;
endmodule
```

---

### Q15. How do you write a testbench for a synchronous dual-port RAM?

**Answer:**

```verilog
`timescale 1ns/1ps
module tb_dual_port_ram;
    parameter AW = 4;  // 16 locations
    parameter DW = 8;

    reg         clk;
    reg         we_a;
    reg  [AW-1:0] addr_a, addr_b;
    reg  [DW-1:0] din_a;
    wire [DW-1:0] dout_a, dout_b;

    // Instantiate DUT (using simple_dp_ram from Q11 as example)
    simple_dp_ram #(.DATA_WIDTH(DW), .ADDR_WIDTH(AW)) dut (
        .clk    (clk),
        .wr_en  (we_a),
        .wr_addr(addr_a),
        .wr_data(din_a),
        .rd_addr(addr_b),
        .rd_data(dout_b)
    );

    initial clk = 0;
    always #5 clk = ~clk;

    // Write and read back via separate ports
    task write_loc;
        input [AW-1:0] addr;
        input [DW-1:0] data;
        begin
            @(negedge clk);
            addr_a = addr; din_a = data; we_a = 1'b1;
            @(posedge clk);
            #1;
            we_a = 1'b0;
        end
    endtask

    task read_loc;
        input [AW-1:0] addr;
        input [DW-1:0] expected;
        begin
            @(negedge clk);
            addr_b = addr;
            @(posedge clk);
            #1;
            if (dout_b !== expected)
                $display("FAIL: addr[%0d] = %0h (expected %0h)", addr, dout_b, expected);
            else
                $display("PASS: addr[%0d] = %0h", addr, dout_b);
        end
    endtask

    integer i;
    initial begin
        $dumpfile("tb_dp_ram.vcd");
        $dumpvars(0, tb_dual_port_ram);

        we_a = 0; addr_a = 0; addr_b = 0; din_a = 0;
        repeat(2) @(posedge clk);

        // Write all locations
        for (i = 0; i < (1<<AW); i = i + 1)
            write_loc(i[AW-1:0], i[DW-1:0] ^ 8'hA5);

        // Wait one cycle for writes to settle, then read back
        @(posedge clk);
        for (i = 0; i < (1<<AW); i = i + 1)
            read_loc(i[AW-1:0], i[DW-1:0] ^ 8'hA5);

        // Test simultaneous read/write (write port A, read port B, different addresses)
        @(negedge clk);
        addr_a = 4'd0; din_a = 8'hFF; we_a = 1'b1;
        addr_b = 4'd1;
        @(posedge clk); #1;
        we_a = 1'b0;
        @(posedge clk); #1;
        // Next cycle: read address 0 to verify write
        read_loc(4'd0, 8'hFF);

        $display("Test complete");
        $finish;
    end
endmodule
```

---

### Q16. How does memory banking improve memory bandwidth?

**Answer:**

Memory banking partitions a large memory into multiple independent banks that can be accessed simultaneously, increasing effective bandwidth.

```verilog
// 4-bank memory: round-robin banking by address[1:0]
// Consecutive addresses go to different banks — burst accesses hit all banks
module banked_memory #(
    parameter NUM_BANKS  = 4,
    parameter BANK_DEPTH = 256,
    parameter DATA_WIDTH = 32
) (
    input                                 clk,
    input  [NUM_BANKS-1:0]                wr_en,     // per-bank write enables
    input  [$clog2(BANK_DEPTH)-1:0]       addr,      // row address (same for all banks)
    input  [NUM_BANKS*DATA_WIDTH-1:0]     wr_data,   // packed write data
    output reg [NUM_BANKS*DATA_WIDTH-1:0] rd_data    // packed read data
);
    // Each bank is a separate memory array
    genvar b;
    generate
        for (b = 0; b < NUM_BANKS; b = b + 1) begin : gen_bank
            reg [DATA_WIDTH-1:0] mem [0:BANK_DEPTH-1];
            always @(posedge clk) begin
                if (wr_en[b])
                    mem[addr] <= wr_data[b*DATA_WIDTH +: DATA_WIDTH];
                rd_data[b*DATA_WIDTH +: DATA_WIDTH] <= mem[addr];
            end
        end
    endgenerate
endmodule
```

---

### Q17. What is the difference between `initial` block memory initialisation and attribute-based block RAM initialisation?

**Answer:**

```verilog
// METHOD 1: initial block with $readmemh
// - Supported in simulation always
// - Supported in synthesis IF the tool maps the array to a block primitive
//   that supports initialisation (Xilinx BRAM, Intel M20K do support this)
// - Portable across tools
module initial_rom (
    input  [7:0] addr,
    output reg [31:0] data
);
    reg [31:0] mem [0:255];
    initial $readmemh("data.hex", mem);
    always @(*) data = mem[addr];  // async read (distributed RAM)
endmodule

// METHOD 2: INIT attributes (Xilinx-specific)
// Directly specifies RAM/ROM initialisation in synthesis attributes
// Tied to specific primitives — not portable
// (* INIT = "DEADBEEFCAFEBABE..." *) RAMB18E2 u_bram(...);

// METHOD 3: Inline initialisation (for small ROMs)
module small_rom;
    reg [7:0] mem [0:3];
    initial begin
        mem[0] = 8'hAA;
        mem[1] = 8'h55;
        mem[2] = 8'hF0;
        mem[3] = 8'h0F;
    end
endmodule

// Key insight: initial blocks with loop assignments to large arrays
// are NOT synthesisable — the synthesis tool has no way to implement
// runtime initialisation to block RAM. Use $readmemh or attributes instead.
// Small arrays (< ~64 bits) may be synthesised as registers with reset.
```

---

### Q18. How do you model a stack (LIFO) using a register array?

**Answer:**

```verilog
module stack #(
    parameter DEPTH      = 16,
    parameter DATA_WIDTH = 32
) (
    input                    clk, rst_n,
    input                    push, pop,
    input  [DATA_WIDTH-1:0]  din,
    output reg [DATA_WIDTH-1:0] dout,
    output                   full,
    output                   empty,
    output reg [$clog2(DEPTH):0] count
);
    localparam ADDR_W = $clog2(DEPTH);
    reg [DATA_WIDTH-1:0] stk [0:DEPTH-1];
    reg [ADDR_W-1:0]     sp;   // stack pointer — points to next free location

    assign full  = (count == DEPTH);
    assign empty = (count == '0);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sp    <= '0;
            count <= '0;
            dout  <= '0;
        end else begin
            case ({push & ~full, pop & ~empty})
                2'b10: begin  // push only
                    stk[sp] <= din;
                    sp    <= sp + 1'b1;
                    count <= count + 1'b1;
                end
                2'b01: begin  // pop only
                    sp    <= sp - 1'b1;
                    dout  <= stk[sp - 1'b1];
                    count <= count - 1'b1;
                end
                2'b11: begin  // simultaneous push and pop
                    stk[sp] <= din;
                    dout    <= stk[sp - 1'b1];
                    // sp and count unchanged
                end
                default: ;   // hold
            endcase
        end
    end
endmodule
```
