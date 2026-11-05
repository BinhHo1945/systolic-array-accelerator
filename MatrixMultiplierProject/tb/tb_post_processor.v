`timescale 1ns/1ps

module tb_post_processor;
    reg signed [19:0] raw_sum_in;
    reg signed [19:0] bias_value;
    reg [1:0] shift_scale;
    wire signed [7:0] quantized_out;

    post_processor dut (
        .raw_sum_in(raw_sum_in),
        .bias_value(bias_value),
        .shift_scale(shift_scale),
        .quantized_out(quantized_out)
    );

    task expect_output;
        input signed [7:0] expected;
        begin
            #1;
            if (quantized_out !== expected)
                $fatal(1, "FAIL tb_post_processor: raw=%0d bias=%0d shift=%0d got=%0d expected=%0d",
                       raw_sum_in, bias_value, shift_scale, quantized_out, expected);
        end
    endtask

    initial begin
        // Negative biased sum clamps at ReLU.
        raw_sum_in = 20'sd90;
        bias_value = -20'sd100;
        shift_scale = 2'd0;
        expect_output(8'sd0);

        // Positive result is right-shifted.
        raw_sum_in = 20'sd250;
        bias_value = -20'sd10;
        shift_scale = 2'd2;
        expect_output(8'sd60);

        // Large positive result saturates to signed 127.
        raw_sum_in = 20'sd1000;
        bias_value = 20'sd0;
        shift_scale = 2'd1;
        expect_output(8'sd127);

        // A raw signed-negative value also clamps at ReLU.
        raw_sum_in = -20'sd1;
        bias_value = 20'sd0;
        shift_scale = 2'd0;
        expect_output(8'sd0);

        $display("PASS tb_post_processor");
        $finish;
    end
endmodule
