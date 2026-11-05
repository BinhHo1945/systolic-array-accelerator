`timescale 1ns/1ps

module tb_processing_element;
    reg clk;
    reg clear;
    reg compute_enable;
    reg accumulator_shift_enable;
    reg [7:0] a_in;
    reg [7:0] b_in;
    reg [19:0] sum_in;
    wire [19:0] sum_out;
    wire [7:0] a_out;
    wire [7:0] b_out;

    processing_element dut (
        .clk(clk), .clear(clear), .compute_enable(compute_enable),
        .accumulator_shift_enable(accumulator_shift_enable),
        .a_in(a_in), .b_in(b_in), .sum_in(sum_in), .sum_out(sum_out),
        .a_out(a_out), .b_out(b_out)
    );

    always #5 clk = ~clk;

    task expect_value;
        input [19:0] expected_sum;
        input [7:0] expected_a;
        input [7:0] expected_b;
        begin
            if ((sum_out !== expected_sum) || (a_out !== expected_a) ||
                (b_out !== expected_b)) begin
                $display("FAIL tb_processing_element: sum=%0d a=%0d b=%0d, expected sum=%0d a=%0d b=%0d",
                         sum_out, a_out, b_out, expected_sum, expected_a, expected_b);
                $fatal(1);
            end
        end
    endtask

    initial begin
        clk = 1'b0;
        clear = 1'b1;
        compute_enable = 1'b0;
        accumulator_shift_enable = 1'b0;
        a_in = 8'd0;
        b_in = 8'd0;
        sum_in = 20'd0;
        #1;
        expect_value(20'd0, 8'd0, 8'd0);

        @(negedge clk);
        clear = 1'b0;
        a_in = 8'd3;
        b_in = 8'd4;
        compute_enable = 1'b1;
        @(posedge clk); #1;
        expect_value(20'd12, 8'd3, 8'd4);

        @(negedge clk);
        a_in = 8'd2;
        b_in = 8'd10;
        @(posedge clk); #1;
        expect_value(20'd32, 8'd2, 8'd10);

        // Draining replaces the accumulator and does not advance A or B.
        @(negedge clk);
        compute_enable = 1'b1;
        accumulator_shift_enable = 1'b1;
        sum_in = 20'd55;
        @(posedge clk); #1;
        expect_value(20'd55, 8'd2, 8'd10);

        clear = 1'b1;
        #1;
        expect_value(20'd0, 8'd0, 8'd0);
        $display("PASS tb_processing_element");
        $finish;
    end
endmodule
