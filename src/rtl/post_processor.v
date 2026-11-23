// The post_processor cleans up the 20-bit raw accumulation
module post_processor (
    input wire signed [19:0] raw_sum_in, bias_val,
    input wire signed [1:0] shift_scale,
    output reg signed [7:0] quantized_out
);

    wire signed [19:0] biased_sum;
    assign biased_sum = raw_sum_in + bias_val;

    // ReLU (Rectified Linear Unit): If the number is negative, make it 0.
    reg signed [19:0] relu_out;
    always @* begin
        if (biased_sum[19] == 1'b1) begin
            relu_out = 20'sd0; // It's negative, clamp to 0
        end else begin
            relu_out = biased_sum; // It's postive, pass it through
        end
    end

    // Divide the output by a power of 2 to be able to be an 8-bit integer again
    wire signed [19:0] scaled_val;
    assign scaled_val = relu_out >>> shift_scale;

    // Clamp quantized value from -128 to 127
    always @* begin
        if (scaled_val > 127) begin
            quantized_out = 8'sd127; // Clamp to 127
        end else if (scaled_val < -128) begin
            quantized_out = -8'sd128; // Clamp to -128
        end else begin
            // Safe to cast down to 8 bits
            quantized_out = scaled_val[7:0];
        end
    end


endmodule