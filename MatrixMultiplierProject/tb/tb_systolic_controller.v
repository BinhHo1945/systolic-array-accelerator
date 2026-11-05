`timescale 1ns/1ps

module tb_systolic_controller;
    reg clk;
    reg clear;
    wire input_buffer_shift_enable;
    wire compute_enable;
    wire accumulator_shift_enable;
    wire output_buffer_shift_enable;
    wire done;
    integer cycle_number;

    systolic_controller dut (
        .clk(clk), .clear(clear),
        .input_buffer_shift_enable(input_buffer_shift_enable),
        .compute_enable(compute_enable),
        .accumulator_shift_enable(accumulator_shift_enable),
        .output_buffer_shift_enable(output_buffer_shift_enable), .done(done)
    );

    always #5 clk = ~clk;

    task expect_signal;
        input actual;
        input expected;
        input [8*28-1:0] signal_name;
        begin
            if (actual !== expected)
                $fatal(1, "FAIL tb_systolic_controller at edge %0d: %0s=%b expected %b",
                       cycle_number, signal_name, actual, expected);
        end
    endtask

    initial begin
        clk = 1'b0;
        clear = 1'b1;
        repeat (2) @(posedge clk);
        #1;
        if ((input_buffer_shift_enable !== 0) || (compute_enable !== 0) ||
            (accumulator_shift_enable !== 0) || (output_buffer_shift_enable !== 0) ||
            (done !== 0))
            $fatal(1, "FAIL tb_systolic_controller: reset outputs are not inactive");

        @(negedge clk);
        clear = 1'b0;
        for (cycle_number = 0; cycle_number < 58; cycle_number = cycle_number + 1) begin
            #1;
            expect_signal(input_buffer_shift_enable, (cycle_number < 40), "input_shift");
            expect_signal(compute_enable,
                          ((cycle_number >= 4) && (cycle_number <= 40) &&
                           ((cycle_number % 4) == 0)), "compute");
            expect_signal(accumulator_shift_enable,
                          ((cycle_number == 41) || (cycle_number == 45) ||
                           (cycle_number == 49) || (cycle_number == 53)), "accumulator_shift");
            expect_signal(output_buffer_shift_enable,
                          ((cycle_number >= 42) && (cycle_number <= 57)), "output_shift");
            if (compute_enable && accumulator_shift_enable)
                $fatal(1, "FAIL tb_systolic_controller: compute and drain overlap");
            @(posedge clk);
            @(negedge clk);
        end
        #1;
        if ((done !== 1'b1) || input_buffer_shift_enable || compute_enable ||
            accumulator_shift_enable || output_buffer_shift_enable)
            $fatal(1, "FAIL tb_systolic_controller: controller did not become idle");

        $display("PASS tb_systolic_controller");
        $finish;
    end
endmodule
