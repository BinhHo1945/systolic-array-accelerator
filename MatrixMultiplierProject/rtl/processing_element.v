`timescale 1ns/1ps

// One unsigned multiply-accumulate processing element for the systolic grid.
// A and B registers advance only during a compute cycle.  During a drain
// cycle the accumulator is replaced with the value from the PE above it.
module processing_element (
    input  wire        clk,
    input  wire        clear,
    input  wire        compute_enable,
    input  wire        accumulator_shift_enable,
    input  wire [7:0]  a_in,
    input  wire [7:0]  b_in,
    input  wire [19:0] sum_in,
    output reg  [19:0] sum_out,
    output reg  [7:0]  a_out,
    output reg  [7:0]  b_out
);

    wire [15:0] product;

    assign product = a_in * b_in;

    always @(posedge clk or posedge clear) begin
        if (clear) begin
            sum_out <= 20'd0;
            a_out   <= 8'd0;
            b_out   <= 8'd0;
        end else if (accumulator_shift_enable) begin
            // Draining has priority over computation.
            sum_out <= sum_in;
        end else if (compute_enable) begin
            a_out   <= a_in;
            b_out   <= b_in;
            sum_out <= sum_out + product;
        end
    end

endmodule
