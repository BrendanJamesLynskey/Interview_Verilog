# Quiz: Verilog Gotchas and Tricky Scenarios

These questions test deeper understanding and highlight common mistakes.

## Question 1: Blocking Assignment Chain

Predict the value of `result` after one clock cycle:

```verilog
always @(posedge clk) begin
    temp = 5;
    result = temp;
    temp = 10;
end
```

Now with non-blocking:

```verilog
always @(posedge clk) begin
    temp <= 5;
    result <= temp;
    temp <= 10;
end
```

Explain the difference.

## Question 2: Partial Assignments

What does this code assign to `out` when `sel` is 0?

```verilog
always @(*) begin
    out = 8'hFF;
    if (sel)
        out[3:0] = 4'h0;
end
```

## Question 3: Wire Assignment Conflicts

Will the following code compile? What happens at runtime?

```verilog
wire [7:0] data;
assign data = 8'hAA;
assign data = 8'h55;
```

## Question 4: Multiple Drivers

How does Verilog resolve conflicts when multiple sources drive the same wire?

```verilog
assign out = a & b;  // One driver
assign out = c | d;  // Another driver
```

## Question 5: Clock Domain Crossing Pitfall

Why is this direct assignment unsafe?

```verilog
always @(*) begin
    async_flag = async_input;
end
```

How should it be corrected?

## Question 6: Edge Case: Negative Indexing

What is the value of `result` after this assignment?

```verilog
reg [7:0] data = 8'hFF;
wire result = data[-1];
```

## Question 7: Parameter Override Scope

In this code, what is the width of `bus` in the second instantiation?

```verilog
module_with_param #(.WIDTH(8)) inst1 (...);
module_with_param inst2 (...);  // Uses default parameter value
```

## Question 8: Race Conditions in Testbenches

Identify the potential race condition:

```verilog
always @(posedge clk) begin
    enable <= 1;
    if (enable) begin
        result = data;
    end
end
```

When is this problematic?

## Question 9: Gray Code Understanding

Why is Gray code used for CDC pointers instead of binary?

## Question 10: Simulation vs. Synthesis Discrepancy

Explain why this code might simulate differently than it synthesizes:

```verilog
always @(*) begin
    a = b;
    b = a;
end
```
