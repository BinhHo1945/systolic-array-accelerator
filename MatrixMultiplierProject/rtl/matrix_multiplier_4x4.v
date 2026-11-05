`timescale 1ns/1ps

// Top-level serial interface for one unsigned 4x4 matrix multiplication.
// reset_inverted_input follows the requested interface polarity: 1 clears the
// design; after it falls to 0, the controller starts the fixed 58-edge run.
module matrix_multiplier_4x4 (
    input  wire       clk,
    input  wire       reset_inverted_input,
    input  wire [7:0] matrix_a_input,
    input  wire [7:0] matrix_b_input,
    input  wire signed [19:0] bias_value,
    input  wire        [1:0]  quantization_shift,
    output wire [7:0] matrix_o_output
);

    wire input_buffer_shift_enable;
    wire compute_enable;
    wire accumulator_shift_enable;
    wire output_buffer_shift_enable;
    wire done_unused;

    wire [7:0] a_row_0;
    wire [7:0] a_row_1;
    wire [7:0] a_row_2;
    wire [7:0] a_row_3;
    wire [7:0] b_column_0;
    wire [7:0] b_column_1;
    wire [7:0] b_column_2;
    wire [7:0] b_column_3;
    wire [19:0] bottom_sum_0;
    wire [19:0] bottom_sum_1;
    wire [19:0] bottom_sum_2;
    wire [19:0] bottom_sum_3;
    wire signed [7:0] quantized_sum_0;
    wire signed [7:0] quantized_sum_1;
    wire signed [7:0] quantized_sum_2;
    wire signed [7:0] quantized_sum_3;

    systolic_controller controller (
        .clk                       (clk),
        .clear                     (reset_inverted_input),
        .input_buffer_shift_enable (input_buffer_shift_enable),
        .compute_enable            (compute_enable),
        .accumulator_shift_enable  (accumulator_shift_enable),
        .output_buffer_shift_enable(output_buffer_shift_enable),
        .done                      (done_unused)
    );

    input_shift_buffer a_input_buffer (
        .clk         (clk),
        .clear       (reset_inverted_input),
        .shift_enable(input_buffer_shift_enable),
        .serial_input(matrix_a_input),
        .data_0      (a_row_0),
        .data_1      (a_row_1),
        .data_2      (a_row_2),
        .data_3      (a_row_3)
    );

    input_shift_buffer b_input_buffer (
        .clk         (clk),
        .clear       (reset_inverted_input),
        .shift_enable(input_buffer_shift_enable),
        .serial_input(matrix_b_input),
        .data_0      (b_column_0),
        .data_1      (b_column_1),
        .data_2      (b_column_2),
        .data_3      (b_column_3)
    );

    systolic_array_4x4 pe_array (
        .clk                     (clk),
        .clear                   (reset_inverted_input),
        .compute_enable          (compute_enable),
        .accumulator_shift_enable(accumulator_shift_enable),
        .a_row_0                 (a_row_0),
        .a_row_1                 (a_row_1),
        .a_row_2                 (a_row_2),
        .a_row_3                 (a_row_3),
        .b_column_0              (b_column_0),
        .b_column_1              (b_column_1),
        .b_column_2              (b_column_2),
        .b_column_3              (b_column_3),
        .bottom_sum_0            (bottom_sum_0),
        .bottom_sum_1            (bottom_sum_1),
        .bottom_sum_2            (bottom_sum_2),
        .bottom_sum_3            (bottom_sum_3)
    );

    // The results are post-processed between the PE grid and output buffer.
    // Loading remains gated by accumulator_shift_enable (the drain edges).
    post_processor post_processor_0 (
        .raw_sum_in(bottom_sum_0), .bias_value(bias_value),
        .shift_scale(quantization_shift), .quantized_out(quantized_sum_0)
    );
    post_processor post_processor_1 (
        .raw_sum_in(bottom_sum_1), .bias_value(bias_value),
        .shift_scale(quantization_shift), .quantized_out(quantized_sum_1)
    );
    post_processor post_processor_2 (
        .raw_sum_in(bottom_sum_2), .bias_value(bias_value),
        .shift_scale(quantization_shift), .quantized_out(quantized_sum_2)
    );
    post_processor post_processor_3 (
        .raw_sum_in(bottom_sum_3), .bias_value(bias_value),
        .shift_scale(quantization_shift), .quantized_out(quantized_sum_3)
    );

    output_shift_buffer output_buffer (
        .clk             (clk),
        .clear           (reset_inverted_input),
        .load_enable     (accumulator_shift_enable),
        .shift_enable    (output_buffer_shift_enable),
        .parallel_input_0(quantized_sum_0),
        .parallel_input_1(quantized_sum_1),
        .parallel_input_2(quantized_sum_2),
        .parallel_input_3(quantized_sum_3),
        .serial_output   (matrix_o_output)
    );

endmodule
