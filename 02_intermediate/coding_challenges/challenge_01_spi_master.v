// =============================================================================
// Challenge 01: SPI Master Controller
//
// SPI modes (CPOL/CPHA):
//   Mode 0: CPOL=0, CPHA=0 — clock idles low, data captured on rising edge
//   Mode 1: CPOL=0, CPHA=1 — clock idles low, data captured on falling edge
//   Mode 2: CPOL=1, CPHA=0 — clock idles high, data captured on falling edge
//   Mode 3: CPOL=1, CPHA=1 — clock idles high, data captured on rising edge
//
// This implementation supports all four modes via parameters.
// - 8-bit transfers (WIDTH parameter)
// - MSB-first
// - Active-low chip select (cs_n)
// - Configurable SPI clock divider
// - busy signal asserted during transfer
// - data_out holds received MISO data after transfer completes
// =============================================================================

`timescale 1ns/1ps

// ---------------------------------------------------------------------------
// SPI Master
// ---------------------------------------------------------------------------
module spi_master #(
    parameter WIDTH   = 8,    // bits per transfer
    parameter CLK_DIV = 4,    // SCK = clk / (2 * CLK_DIV)
    parameter CPOL    = 0,    // clock polarity: 0=idle low, 1=idle high
    parameter CPHA    = 0     // clock phase:    0=first edge, 1=second edge
) (
    input              clk,
    input              rst_n,
    // Control
    input              start,         // pulse high for one cycle to begin transfer
    input  [WIDTH-1:0] data_in,       // data to transmit (loaded on start)
    // Status
    output reg         busy,          // high during transfer
    output reg         done,          // pulses high for one cycle when transfer ends
    output reg [WIDTH-1:0] data_out,  // received MISO byte (valid when done)
    // SPI interface
    output reg         sclk,          // SPI clock
    output reg         mosi,          // master out, slave in
    input              miso,          // master in, slave out
    output reg         cs_n           // chip select, active low
);
    // -----------------------------------------------------------------------
    // Internal signals
    // -----------------------------------------------------------------------
    localparam DIV_W  = $clog2(CLK_DIV + 1);

    // States
    localparam [1:0]
        S_IDLE   = 2'd0,
        S_SETUP  = 2'd1,  // assert CS, settle before first edge
        S_SHIFT  = 2'd2,  // shift bits
        S_DONE   = 2'd3;  // deassert CS, pulse done

    reg [1:0]        state;
    reg [DIV_W-1:0]  div_cnt;    // clock divider counter
    reg              sclk_en;    // enable for SCK generation
    reg [WIDTH-1:0]  tx_shift;   // transmit shift register
    reg [WIDTH-1:0]  rx_shift;   // receive shift register
    reg [$clog2(WIDTH*2)-1:0] bit_phase; // counts half-periods (2 per bit)
    reg [$clog2(WIDTH)-1:0]   bit_cnt;   // number of complete bits transferred
    reg              sclk_prev;  // previous SCK value for edge detection

    // -----------------------------------------------------------------------
    // Clock divider: generates a "tick" at half the SPI clock rate
    // -----------------------------------------------------------------------
    wire tick;
    reg [DIV_W-1:0] div_r;

    assign tick = (div_r == CLK_DIV - 1);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)      div_r <= '0;
        else if (!busy)  div_r <= '0;
        else if (tick)   div_r <= '0;
        else             div_r <= div_r + 1'b1;
    end

    // -----------------------------------------------------------------------
    // FSM
    // -----------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state    <= S_IDLE;
            busy     <= 1'b0;
            done     <= 1'b0;
            cs_n     <= 1'b1;
            sclk     <= CPOL[0];    // idle level
            mosi     <= 1'b0;
            bit_cnt  <= '0;
            tx_shift <= '0;
            rx_shift <= '0;
            data_out <= '0;
        end else begin
            done <= 1'b0;  // default: not done

            case (state)
                // -----------------------------------------------------------------
                S_IDLE: begin
                    sclk    <= CPOL[0];
                    cs_n    <= 1'b1;
                    busy    <= 1'b0;
                    bit_cnt <= '0;
                    if (start) begin
                        tx_shift <= data_in;
                        busy     <= 1'b1;
                        cs_n     <= 1'b0;   // assert CS
                        state    <= S_SETUP;
                    end
                end

                // -----------------------------------------------------------------
                // Setup: CS is low, clock still at idle level, pre-load MOSI
                // CPHA=0: data must be valid before the first clock edge
                // CPHA=1: first edge just clocks in, data driven on first edge
                S_SETUP: begin
                    if (tick) begin
                        // Pre-drive MOSI with MSB before first SCK edge (CPHA=0)
                        if (!CPHA)
                            mosi <= tx_shift[WIDTH-1];
                        state <= S_SHIFT;
                    end
                end

                // -----------------------------------------------------------------
                // Shift: generate SCK edges and shift data
                S_SHIFT: begin
                    if (tick) begin
                        sclk <= ~sclk;  // toggle SCK

                        // Determine which edge is the "capture" edge and which is "shift" edge
                        // CPOL=0,CPHA=0: capture on rising (sclk going 0->1), shift on falling
                        // CPOL=0,CPHA=1: shift on rising (sclk going 0->1), capture on falling
                        // CPOL=1,CPHA=0: capture on falling (sclk going 1->0), shift on rising
                        // CPOL=1,CPHA=1: shift on falling (sclk going 1->0), capture on rising

                        // The "active" edge (capture edge):
                        // CPHA=0: edge that takes sclk FROM idle (idle->active)
                        // CPHA=1: edge that returns sclk TO idle (active->idle)
                        // When sclk is currently at idle level, toggling makes it active.

                        if (sclk == CPOL[0]) begin
                            // sclk was at idle, about to become active (capture edge for CPHA=0)
                            // or shift edge for CPHA=1
                            if (!CPHA) begin
                                // Capture MISO on this edge
                                rx_shift <= {rx_shift[WIDTH-2:0], miso};
                                // After last bit captured:
                                if (bit_cnt == WIDTH-1) begin
                                    bit_cnt <= '0;
                                    state   <= S_DONE;
                                end else begin
                                    bit_cnt <= bit_cnt + 1'b1;
                                end
                            end else begin
                                // CPHA=1: drive MOSI on this edge (shift edge)
                                tx_shift <= {tx_shift[WIDTH-2:0], 1'b0};
                                mosi     <= tx_shift[WIDTH-2]; // next bit
                            end
                        end else begin
                            // sclk was active, about to become idle
                            if (CPHA) begin
                                // Capture MISO on returning edge
                                rx_shift <= {rx_shift[WIDTH-2:0], miso};
                                if (bit_cnt == WIDTH-1) begin
                                    bit_cnt <= '0;
                                    state   <= S_DONE;
                                end else begin
                                    bit_cnt  <= bit_cnt + 1'b1;
                                    tx_shift <= {tx_shift[WIDTH-2:0], 1'b0};
                                    mosi     <= tx_shift[WIDTH-2];
                                end
                            end else begin
                                // CPHA=0: shift to next MOSI bit on idle edge
                                if (bit_cnt < WIDTH-1) begin
                                    tx_shift <= {tx_shift[WIDTH-2:0], 1'b0};
                                    mosi     <= tx_shift[WIDTH-2];
                                end
                            end
                        end
                    end
                end

                // -----------------------------------------------------------------
                S_DONE: begin
                    sclk     <= CPOL[0];  // return clock to idle
                    cs_n     <= 1'b1;
                    done     <= 1'b1;
                    data_out <= rx_shift;
                    busy     <= 1'b0;
                    state    <= S_IDLE;
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule


// =============================================================================
// Testbench
// =============================================================================
module tb_spi_master;
    parameter W       = 8;
    parameter CLK_DIV = 2;

    reg         clk, rst_n, start;
    reg  [W-1:0] data_in;
    reg         miso;
    wire        sclk, mosi, cs_n, busy, done;
    wire [W-1:0] data_out;

    // Instantiate Mode 0 (CPOL=0, CPHA=0)
    spi_master #(
        .WIDTH(W), .CLK_DIV(CLK_DIV), .CPOL(0), .CPHA(0)
    ) dut (
        .clk(clk), .rst_n(rst_n), .start(start),
        .data_in(data_in), .busy(busy), .done(done),
        .data_out(data_out), .sclk(sclk), .mosi(mosi),
        .miso(miso), .cs_n(cs_n)
    );

    // 100 MHz clock
    initial clk = 0;
    always #5 clk = ~clk;

    // Slave model: echo back inverted MOSI
    // In a real SPI slave, MISO is driven on the opposite edge to MOSI sampling.
    // For simplicity this model captures MOSI bits and drives them back.
    reg [W-1:0] miso_shift;
    integer     miso_bit;

    // Pre-load a known MISO pattern
    reg [W-1:0] miso_data;

    always @(negedge sclk) begin
        // CPOL=0, CPHA=0: slave drives MISO on falling edge (between active edges)
        if (!cs_n)
            miso <= miso_data[W-1-miso_bit];
    end

    // Count falling edges to track bit position
    always @(negedge sclk or posedge cs_n) begin
        if (cs_n) miso_bit <= 0;
        else      miso_bit <= miso_bit + 1;
    end

    // Task: perform one SPI transaction
    task spi_transfer;
        input [W-1:0] tx_data;
        input [W-1:0] expected_miso;
        begin
            miso_data = expected_miso;
            miso_bit  = 0;
            miso      = expected_miso[W-1];  // pre-drive MSB

            @(negedge clk);
            data_in = tx_data;
            start   = 1'b1;
            @(posedge clk); #1;
            start = 1'b0;

            // Wait for done
            @(posedge done);
            #1;
            $display("TX: 0x%02h  RX: 0x%02h (expected 0x%02h) %s",
                     tx_data, data_out, expected_miso,
                     (data_out === expected_miso) ? "PASS" : "FAIL");
            repeat(3) @(posedge clk);
        end
    endtask

    integer pass_count, fail_count;

    initial begin
        $dumpfile("tb_spi.vcd");
        $dumpvars(0, tb_spi_master);

        pass_count = 0; fail_count = 0;
        rst_n = 0; start = 0; data_in = 0; miso = 0;

        repeat(4) @(posedge clk);
        @(negedge clk); rst_n = 1;
        repeat(2) @(posedge clk);

        // Test vector 1: transmit 0xA5, receive 0x5A
        spi_transfer(8'hA5, 8'h5A);

        // Test vector 2: transmit 0xFF, receive 0x00
        spi_transfer(8'hFF, 8'h00);

        // Test vector 3: transmit 0x00, receive 0xFF
        spi_transfer(8'h00, 8'hFF);

        // Test vector 4: transmit 0xAA, receive 0x55
        spi_transfer(8'hAA, 8'h55);

        // Verify CS is deasserted between transfers
        if (cs_n !== 1'b1)
            $display("FAIL: CS_N not deasserted after transfer");
        else
            $display("PASS: CS_N correctly deasserted");

        // Verify SCLK is at idle level
        if (sclk !== 1'b0)
            $display("FAIL: SCLK not at idle (CPOL=0) after transfer");
        else
            $display("PASS: SCLK at idle level");

        $display("\nSPI Master test complete.");
        $finish;
    end

    // Watchdog
    initial begin
        #500000;
        $display("ERROR: simulation timeout");
        $finish;
    end
endmodule
