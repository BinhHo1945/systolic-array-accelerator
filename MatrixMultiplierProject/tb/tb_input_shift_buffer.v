`timescale 1ns/1ps

module tb_input_shift_buffer;
    reg clk;
    reg clear;
    reg shift_enable;
    reg [7:0] serial_input;
    wire [7:0] data_0;
    wire [7:0] data_1;
    wire [7:0] data_2;
    wire [7:0] data_3;

    input_shift_buffer dut (
        .clk(clk), .clear(clear), .shift_enable(shift_enable),
        .serial_input(serial_input), .data_0(data_0), .data_1(data_1),
        .data_2(data_2), .data_3(data_3)
    );

    always #5 clk = ~clk;

    task shift_word;
        input [7:0] value;
        begin
            @(negedge clk);
            serial_input = value;
            shift_enable = 1'b1;
            @(posedge clk); #1;
        end
    endtask

    initial begin
        clk = 1'b0;
        clear = 1'b1;
        shift_enable = 1'b0;
        serial_input = 8'd0;
        #1;
        if ((data_0 !== 0) || (data_1 !== 0) || (data_2 !== 0) || (data_3 !== 0))
            $fatal(1, "FAIL tb_input_shift_buffer: reset did not clear buffer");

        @(negedge clk);
        clear = 1'b0;
        shift_word(8'h11);
        shift_word(8'h22);
        shift_word(8'h33);
        shift_word(8'h44);
        if ((data_0 !== 8'h11) || (data_1 !== 8'h22) ||
            (data_2 !== 8'h33) || (data_3 !== 8'h44))
            $fatal(1, "FAIL tb_input_shift_buffer: serial order is incorrect");

        @(negedge clk);
        shift_enable = 1'b0;
        serial_input = 8'hee;
        @(posedge clk); #1;
        if ((data_0 !== 8'h11) || (data_1 !== 8'h22) ||
            (data_2 !== 8'h33) || (data_3 !== 8'h44))
            $fatal(1, "FAIL tb_input_shift_buffer: buffer shifted while disabled");

        $display("PASS tb_input_shift_buffer");
        $finish;
    end
endmodule
