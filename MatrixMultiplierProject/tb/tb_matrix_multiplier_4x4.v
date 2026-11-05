`timescale 1ns/1ps

module tb_matrix_multiplier_4x4;
    reg clk;
    reg reset_inverted_input;
    reg [7:0] matrix_a_input;
    reg [7:0] matrix_b_input;
    reg signed [19:0] bias_value;
    reg [1:0] quantization_shift;
    wire [7:0] matrix_o_output;

    reg [7:0] matrix_a [0:15];
    reg [7:0] matrix_b [0:15];
    reg [19:0] expected_sum [0:15];
    integer row_index;
    integer column_index;
    integer shared_index;
    integer active_edge;
    integer vector_number;
    integer output_index;

    matrix_multiplier_4x4 dut (
        .clk(clk),
        .reset_inverted_input(reset_inverted_input),
        .matrix_a_input(matrix_a_input),
        .matrix_b_input(matrix_b_input),
        .bias_value(bias_value),
        .quantization_shift(quantization_shift),
        .matrix_o_output(matrix_o_output)
    );

    always #5 clk = ~clk;

    function [7:0] quantize_reference;
        input [19:0] raw_sum;
        input signed [19:0] reference_bias;
        input [1:0] reference_shift;
        reg signed [19:0] biased_sum;
        reg signed [19:0] scaled_sum;
        begin
            biased_sum = $signed(raw_sum) + reference_bias;
            if (biased_sum < 20'sd0)
                scaled_sum = 20'sd0;
            else
                scaled_sum = biased_sum >>> reference_shift;
            if (scaled_sum > 20'sd127)
                quantize_reference = 8'd127;
            else if (scaled_sum < -20'sd128)
                quantize_reference = 8'h80;
            else
                quantize_reference = scaled_sum[7:0];
        end
    endfunction

    // Drive one serial slot of the vector selected by the active clock edge.
    // For t=1, for example, this produces A=[2,5,0,0], B=[5,2,0,0].
    task drive_serial_slot;
        input integer edge_number;
        begin
            matrix_a_input = 8'd0;
            matrix_b_input = 8'd0;
            if (edge_number < 40) begin
                vector_number = edge_number / 4;
                case (edge_number % 4)
                    0: begin
                        if (vector_number <= 3) begin
                            matrix_a_input = matrix_a[vector_number];
                            matrix_b_input = matrix_b[vector_number * 4];
                        end
                    end
                    1: begin
                        if ((vector_number >= 1) && (vector_number <= 4)) begin
                            matrix_a_input = matrix_a[4 + vector_number - 1];
                            matrix_b_input = matrix_b[(vector_number - 1) * 4 + 1];
                        end
                    end
                    2: begin
                        if ((vector_number >= 2) && (vector_number <= 5)) begin
                            matrix_a_input = matrix_a[8 + vector_number - 2];
                            matrix_b_input = matrix_b[(vector_number - 2) * 4 + 2];
                        end
                    end
                    3: begin
                        if ((vector_number >= 3) && (vector_number <= 6)) begin
                            matrix_a_input = matrix_a[12 + vector_number - 3];
                            matrix_b_input = matrix_b[(vector_number - 3) * 4 + 3];
                        end
                    end
                endcase
            end
        end
    endtask

    task check_complete_input_vector;
        input integer t;
        reg [7:0] expected_a_0;
        reg [7:0] expected_a_1;
        reg [7:0] expected_a_2;
        reg [7:0] expected_a_3;
        reg [7:0] expected_b_0;
        reg [7:0] expected_b_1;
        reg [7:0] expected_b_2;
        reg [7:0] expected_b_3;
        begin
            expected_a_0 = (t <= 3) ? matrix_a[t] : 8'd0;
            expected_a_1 = ((t >= 1) && (t <= 4)) ? matrix_a[4 + t - 1] : 8'd0;
            expected_a_2 = ((t >= 2) && (t <= 5)) ? matrix_a[8 + t - 2] : 8'd0;
            expected_a_3 = ((t >= 3) && (t <= 6)) ? matrix_a[12 + t - 3] : 8'd0;
            expected_b_0 = (t <= 3) ? matrix_b[t * 4] : 8'd0;
            expected_b_1 = ((t >= 1) && (t <= 4)) ? matrix_b[(t - 1) * 4 + 1] : 8'd0;
            expected_b_2 = ((t >= 2) && (t <= 5)) ? matrix_b[(t - 2) * 4 + 2] : 8'd0;
            expected_b_3 = ((t >= 3) && (t <= 6)) ? matrix_b[(t - 3) * 4 + 3] : 8'd0;
            if ((dut.a_input_buffer.buffer_0 !== expected_a_0) ||
                (dut.a_input_buffer.buffer_1 !== expected_a_1) ||
                (dut.a_input_buffer.buffer_2 !== expected_a_2) ||
                (dut.a_input_buffer.buffer_3 !== expected_a_3) ||
                (dut.b_input_buffer.buffer_0 !== expected_b_0) ||
                (dut.b_input_buffer.buffer_1 !== expected_b_1) ||
                (dut.b_input_buffer.buffer_2 !== expected_b_2) ||
                (dut.b_input_buffer.buffer_3 !== expected_b_3))
                $fatal(1, "FAIL tb_matrix_multiplier_4x4: skew vector t=%0d is incorrect", t);
        end
    endtask

    task check_accumulator_matrix;
        begin
            for (row_index = 0; row_index < 4; row_index = row_index + 1)
                for (column_index = 0; column_index < 4; column_index = column_index + 1)
                    if (dut.pe_array.sum_pipe[row_index * 4 + column_index] !==
                        expected_sum[row_index * 4 + column_index])
                        $fatal(1, "FAIL tb_matrix_multiplier_4x4: PE(%0d,%0d)=%0d expected %0d",
                               row_index, column_index,
                               dut.pe_array.sum_pipe[row_index * 4 + column_index],
                               expected_sum[row_index * 4 + column_index]);
        end
    endtask

    task check_output_word;
        input integer word_index;
        integer expected_row;
        integer expected_column;
        begin
            expected_row = 3 - (word_index / 4);
            expected_column = word_index % 4;
            if (matrix_o_output !== quantize_reference(
                expected_sum[expected_row * 4 + expected_column], bias_value, quantization_shift))
                $fatal(1, "FAIL tb_matrix_multiplier_4x4: output word %0d=%0d expected O[%0d][%0d]=%0d",
                       word_index, matrix_o_output, expected_row, expected_column,
                       quantize_reference(expected_sum[expected_row * 4 + expected_column],
                                          bias_value, quantization_shift));
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_inverted_input = 1'b1;
        matrix_a_input = 8'd0;
        matrix_b_input = 8'd0;
        // Exercises the ReLU, scale, normal-result, and saturation paths.
        bias_value = -20'sd100;
        quantization_shift = 2'd1;

        // Both matrices have the requested row-major 1..16 values.
        for (row_index = 0; row_index < 16; row_index = row_index + 1) begin
            matrix_a[row_index] = row_index + 1;
            matrix_b[row_index] = row_index + 1;
            expected_sum[row_index] = 20'd0;
        end
        for (row_index = 0; row_index < 4; row_index = row_index + 1)
            for (column_index = 0; column_index < 4; column_index = column_index + 1)
                for (shared_index = 0; shared_index < 4; shared_index = shared_index + 1)
                    expected_sum[row_index * 4 + column_index] =
                        expected_sum[row_index * 4 + column_index] +
                        (matrix_a[row_index * 4 + shared_index] *
                         matrix_b[shared_index * 4 + column_index]);

        #1;
        if ((matrix_o_output !== 0) || (dut.a_input_buffer.buffer_0 !== 0) ||
            (dut.b_input_buffer.buffer_0 !== 0) || (dut.pe_array.sum_pipe[0] !== 0))
            $fatal(1, "FAIL tb_matrix_multiplier_4x4: reset did not clear the design");
        repeat (2) @(posedge clk);

        // The first active edge after reset release is serial slot 0 of t=0.
        @(negedge clk);
        reset_inverted_input = 1'b0;
        for (active_edge = 0; active_edge < 58; active_edge = active_edge + 1) begin
            drive_serial_slot(active_edge);
            #1;
            // Words are observed before their output-buffer shift edge.
            if (active_edge >= 42)
                check_output_word(active_edge - 42);
            @(posedge clk); #1;
            if ((active_edge < 40) && ((active_edge % 4) == 3))
                check_complete_input_vector(active_edge / 4);
            if (active_edge == 40)
                check_accumulator_matrix();
            @(negedge clk);
        end
        #1;
        if (dut.controller.done !== 1'b1)
            $fatal(1, "FAIL tb_matrix_multiplier_4x4: controller did not finish");

        $display("PASS tb_matrix_multiplier_4x4: all 16 output words verified");
        $finish;
    end
endmodule
