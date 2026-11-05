`timescale 1ns/1ps

module tb_output_shift_buffer;
    reg clk;
    reg clear;
    reg load_enable;
    reg shift_enable;
    reg [7:0] parallel_input_0;
    reg [7:0] parallel_input_1;
    reg [7:0] parallel_input_2;
    reg [7:0] parallel_input_3;
    wire [7:0] serial_output;

    output_shift_buffer dut (
        .clk(clk), .clear(clear), .load_enable(load_enable), .shift_enable(shift_enable),
        .parallel_input_0(parallel_input_0), .parallel_input_1(parallel_input_1),
        .parallel_input_2(parallel_input_2), .parallel_input_3(parallel_input_3),
        .serial_output(serial_output)
    );

    always #5 clk = ~clk;

    task expect_output;
        input [7:0] expected;
        begin
            if (serial_output !== expected)
                $fatal(1, "FAIL tb_output_shift_buffer: got %0h expected %0h", serial_output, expected);
        end
    endtask

    initial begin
        clk = 1'b0;
        clear = 1'b1;
        load_enable = 1'b0;
        shift_enable = 1'b0;
        parallel_input_0 = 0;
        parallel_input_1 = 0;
        parallel_input_2 = 0;
        parallel_input_3 = 0;
        #1;
        expect_output(8'd0);

        @(negedge clk);
        clear = 1'b0;
        load_enable = 1'b1;
        parallel_input_0 = 8'h11;
        parallel_input_1 = 8'h22;
        parallel_input_2 = 8'h33;
        parallel_input_3 = 8'h44;
        @(posedge clk); #1;
        load_enable = 1'b0;
        expect_output(8'h11);

        @(negedge clk); shift_enable = 1'b1; expect_output(8'h11);
        @(posedge clk); #1; expect_output(8'h22);
        @(negedge clk); expect_output(8'h22);
        @(posedge clk); #1; expect_output(8'h33);
        @(negedge clk); expect_output(8'h33);
        @(posedge clk); #1; expect_output(8'h44);

        // The pre-edge value is visible even when a replacement row is loaded.
        @(negedge clk);
        load_enable = 1'b1;
        parallel_input_0 = 8'haa;
        parallel_input_1 = 8'hbb;
        parallel_input_2 = 8'hcc;
        parallel_input_3 = 8'hdd;
        expect_output(8'h44);
        @(posedge clk); #1;
        load_enable = 1'b0;
        expect_output(8'haa);

        $display("PASS tb_output_shift_buffer");
        $finish;
    end
endmodule
