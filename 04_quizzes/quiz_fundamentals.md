# Quiz: Verilog Fundamentals

Test your understanding of core Verilog concepts. Attempt these questions before reviewing answers.

## Question 1: Blocking vs. Non-blocking Assignments

Analyze the following code snippet and predict the output after 10 clock cycles:

```verilog
always @(posedge clk) begin
    a = b;
    b = c;
end
```

Versus:

```verilog
always @(posedge clk) begin
    a <= b;
    b <= c;
end
```

Explain the difference in behavior and why non-blocking is preferred for sequential logic.

## Question 2: Sensitivity Lists

Why does the following combinational logic block have a bug?

```verilog
always @(a) begin
    out = a & b;
end
```

How should it be corrected?

## Question 3: Module Instantiation

Write a module that instantiates a 32-bit ripple carry adder twice in series, with the carry-out of the first adder connected to the carry-in of the second.

## Question 4: Data Types and Nets

Distinguish between the following and explain their typical use:
- wire vs. reg
- wire vs. logic
- parameter vs. localparam

## Question 5: Continuous Assignment

Can you use continuous assignment within an always @(posedge clk) block? Why or why not?

## Question 6: Unintended Latches

Identify why the following code might infer a latch:

```verilog
always @(*) begin
    if (sel)
        out = a;
end
```

How do you fix it?

## Question 7: Parameterization

Write a parameterized module that shifts a value left or right based on an input signal. Use parameters for width.

## Question 8: Reset Behavior

Explain the difference between synchronous and asynchronous reset. Which is more commonly used and why?
