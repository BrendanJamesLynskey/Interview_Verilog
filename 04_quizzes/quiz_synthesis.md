# Quiz: Synthesis and Implementation

Test your knowledge of synthesis-specific concepts and design for implementation.

## Question 1: Synthesizable Constructs

Which of the following are synthesizable?
- $display() and $finish()
- forever loops
- wait statements
- generate blocks
- always @(*) blocks
- initial blocks with fixed delays

## Question 2: Timing Constraints

Explain what the following timing constraint means in an SDC file:

```tcl
create_clock -period 10 -name clk [get_ports clk]
set_input_delay -clock clk 3 [get_ports data_in]
set_output_delay -clock clk 2 [get_ports data_out]
```

How do these constraints affect synthesis?

## Question 3: Combinational Loops

Identify the combinational loop in the following code and explain why it's problematic:

```verilog
assign a = b & c;
assign b = a | d;
```

## Question 4: Latch Inference

Under what conditions does this code infer a latch instead of combinational logic?

```verilog
always @(*) begin
    if (sel_a)
        result = a;
    else if (sel_b)
        result = b;
end
```

## Question 5: Resource Optimization

Explain how each of these impacts area and timing:
- Factoring logic
- Restructuring bit widths
- Sharing hardware across multiple functions

## Question 6: Clock Domain Crossing

What is metastability and how does a synchronizer prevent it?

## Question 7: HDL Style for Synthesis

Rewrite the following in a way that's more synthesis-friendly:

```verilog
always @(posedge clk) begin
    out = a + b;
    temp = out;
end
```

## Question 8: FSM Encoding

Compare one-hot and binary FSM encoding. What are the tradeoffs?
