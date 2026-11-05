`timescale 1ns/1ps

// Converts one 20-bit accumulator value to an 8-bit activation value.
// The PE grid produces unsigned products, but the bias and post-processing
// path are signed so a negative bias can make the ReLU clamp to zero.
module post_processor (
    input  wire signed [19:0] raw_sum_in,
    input  wire signed [19:0] bias_value,
    input  wire        [1:0]  shift_scale,
    output reg  signed [7:0]  quantized_out
);

    wire signed [19:0] biased_sum;
    reg  signed [19:0] relu_value;
    wire signed [19:0] scaled_value;

    assign biased_sum = raw_sum_in + bias_value;

    always @(*) begin
        if (biased_sum[19])
            relu_value = 20'sd0;
        else
            relu_value = biased_sum;
    end

    assign scaled_value = relu_value >>> shift_scale;

    always @(*) begin
        // ReLU guarantees this value is non-negative; the lower saturation
        // check is retained so the interface is robust to future changes.
        if (scaled_value > 20'sd127)
            quantized_out = 8'sd127;
        else if (scaled_value < -20'sd128)
            quantized_out = -8'sd128;
        else
            quantized_out = scaled_value[7:0];
    end

endmodule
