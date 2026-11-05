`timescale 1ns/1ps

// Short compatibility wrapper around the documented top-level name.
module matrix_multiplier (
    input  wire       clk,
    input  wire       reset_inverted_input,
    input  wire [7:0] matrix_a_input,
    input  wire [7:0] matrix_b_input,
    input  wire signed [19:0] bias_value,
    input  wire        [1:0]  quantization_shift,
    output wire [7:0] matrix_o_output
);

    matrix_multiplier_4x4 implementation (
        .clk                 (clk),
        .reset_inverted_input(reset_inverted_input),
        .matrix_a_input      (matrix_a_input),
        .matrix_b_input      (matrix_b_input),
        .bias_value          (bias_value),
        .quantization_shift  (quantization_shift),
        .matrix_o_output     (matrix_o_output)
    );

endmodule
