`timescale 1ns/1ps

// Wrapper-level trace and regression test. The run_case task is intentionally
// Verilog-2001 compatible: 16 A inputs, 16 B inputs, and 16 expected outputs.
module tb_matrix_multiplier;
    reg clk;
    reg reset_inverted_input;
    reg [7:0] matrix_a_input;
    reg [7:0] matrix_b_input;
    reg signed [19:0] bias_value;
    reg [1:0] quantization_shift;
    wire [7:0] matrix_o_output;

    reg [7:0] matrix_a [0:15];
    reg [7:0] matrix_b [0:15];
    reg [7:0] expected_output [0:15];
    reg [7:0] observed_output [0:15];
    reg trace_enable;
    reg applied_input_shift;
    reg applied_compute;
    reg applied_drain;
    reg applied_output_shift;
    reg [7:0] emitted_output;
    integer row_index;
    integer active_edge;
    integer vector_number;
    integer output_word_index;
    integer case_number;

    matrix_multiplier dut (
        .clk(clk),
        .reset_inverted_input(reset_inverted_input),
        .matrix_a_input(matrix_a_input),
        .matrix_b_input(matrix_b_input),
        .bias_value(bias_value),
        .quantization_shift(quantization_shift),
        .matrix_o_output(matrix_o_output)
    );

    always #5 clk = ~clk;

    task drive_serial_slot;
        input integer edge_number;
        begin
            matrix_a_input = 8'd0;
            matrix_b_input = 8'd0;
            if (edge_number < 40) begin
                vector_number = edge_number / 4;
                case (edge_number % 4)
                    0: if (vector_number <= 3) begin
                        matrix_a_input = matrix_a[vector_number];
                        matrix_b_input = matrix_b[vector_number * 4];
                    end
                    1: if ((vector_number >= 1) && (vector_number <= 4)) begin
                        matrix_a_input = matrix_a[4 + vector_number - 1];
                        matrix_b_input = matrix_b[(vector_number - 1) * 4 + 1];
                    end
                    2: if ((vector_number >= 2) && (vector_number <= 5)) begin
                        matrix_a_input = matrix_a[8 + vector_number - 2];
                        matrix_b_input = matrix_b[(vector_number - 2) * 4 + 2];
                    end
                    3: if ((vector_number >= 3) && (vector_number <= 6)) begin
                        matrix_a_input = matrix_a[12 + vector_number - 3];
                        matrix_b_input = matrix_b[(vector_number - 3) * 4 + 3];
                    end
                endcase
            end
        end
    endtask

    task print_cycle_state;
        input integer cycle_number;
        begin
            $display("Cycle %0d: in=(A=%0d,B=%0d) quantization=[bias=%0d shift=%0d] controls=[load=%b compute=%b drain=%b output_shift=%b] emitted=%0d",
                     cycle_number, matrix_a_input, matrix_b_input, bias_value, quantization_shift,
                     applied_input_shift, applied_compute, applied_drain,
                     applied_output_shift, emitted_output);
            $display("  ABuffer=[%0d,%0d,%0d,%0d], BBuffer=[%0d,%0d,%0d,%0d], OBuffer=[%0d,%0d,%0d,%0d], current_output=%0d",
                     dut.implementation.a_input_buffer.buffer_0, dut.implementation.a_input_buffer.buffer_1,
                     dut.implementation.a_input_buffer.buffer_2, dut.implementation.a_input_buffer.buffer_3,
                     dut.implementation.b_input_buffer.buffer_0, dut.implementation.b_input_buffer.buffer_1,
                     dut.implementation.b_input_buffer.buffer_2, dut.implementation.b_input_buffer.buffer_3,
                     dut.implementation.output_buffer.buffer_0, dut.implementation.output_buffer.buffer_1,
                     dut.implementation.output_buffer.buffer_2, dut.implementation.output_buffer.buffer_3,
                     matrix_o_output);
            $display("  PE A registers: [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d]",
                     dut.implementation.pe_array.a_pipe[0], dut.implementation.pe_array.a_pipe[1], dut.implementation.pe_array.a_pipe[2], dut.implementation.pe_array.a_pipe[3],
                     dut.implementation.pe_array.a_pipe[4], dut.implementation.pe_array.a_pipe[5], dut.implementation.pe_array.a_pipe[6], dut.implementation.pe_array.a_pipe[7],
                     dut.implementation.pe_array.a_pipe[8], dut.implementation.pe_array.a_pipe[9], dut.implementation.pe_array.a_pipe[10], dut.implementation.pe_array.a_pipe[11],
                     dut.implementation.pe_array.a_pipe[12], dut.implementation.pe_array.a_pipe[13], dut.implementation.pe_array.a_pipe[14], dut.implementation.pe_array.a_pipe[15]);
            $display("  PE B registers: [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d]",
                     dut.implementation.pe_array.b_pipe[0], dut.implementation.pe_array.b_pipe[1], dut.implementation.pe_array.b_pipe[2], dut.implementation.pe_array.b_pipe[3],
                     dut.implementation.pe_array.b_pipe[4], dut.implementation.pe_array.b_pipe[5], dut.implementation.pe_array.b_pipe[6], dut.implementation.pe_array.b_pipe[7],
                     dut.implementation.pe_array.b_pipe[8], dut.implementation.pe_array.b_pipe[9], dut.implementation.pe_array.b_pipe[10], dut.implementation.pe_array.b_pipe[11],
                     dut.implementation.pe_array.b_pipe[12], dut.implementation.pe_array.b_pipe[13], dut.implementation.pe_array.b_pipe[14], dut.implementation.pe_array.b_pipe[15]);
            $display("  PE accumulators: [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d] [%0d,%0d,%0d,%0d]",
                     dut.implementation.pe_array.sum_pipe[0], dut.implementation.pe_array.sum_pipe[1], dut.implementation.pe_array.sum_pipe[2], dut.implementation.pe_array.sum_pipe[3],
                     dut.implementation.pe_array.sum_pipe[4], dut.implementation.pe_array.sum_pipe[5], dut.implementation.pe_array.sum_pipe[6], dut.implementation.pe_array.sum_pipe[7],
                     dut.implementation.pe_array.sum_pipe[8], dut.implementation.pe_array.sum_pipe[9], dut.implementation.pe_array.sum_pipe[10], dut.implementation.pe_array.sum_pipe[11],
                     dut.implementation.pe_array.sum_pipe[12], dut.implementation.pe_array.sum_pipe[13], dut.implementation.pe_array.sum_pipe[14], dut.implementation.pe_array.sum_pipe[15]);
            $display("");
        end
    endtask

    task print_case_matrices;
        begin
            $display("Input matrix A (row-major):");
            $display("  [%0d, %0d, %0d, %0d]", matrix_a[0], matrix_a[1], matrix_a[2], matrix_a[3]);
            $display("  [%0d, %0d, %0d, %0d]", matrix_a[4], matrix_a[5], matrix_a[6], matrix_a[7]);
            $display("  [%0d, %0d, %0d, %0d]", matrix_a[8], matrix_a[9], matrix_a[10], matrix_a[11]);
            $display("  [%0d, %0d, %0d, %0d]", matrix_a[12], matrix_a[13], matrix_a[14], matrix_a[15]);
            $display("Input matrix B (row-major):");
            $display("  [%0d, %0d, %0d, %0d]", matrix_b[0], matrix_b[1], matrix_b[2], matrix_b[3]);
            $display("  [%0d, %0d, %0d, %0d]", matrix_b[4], matrix_b[5], matrix_b[6], matrix_b[7]);
            $display("  [%0d, %0d, %0d, %0d]", matrix_b[8], matrix_b[9], matrix_b[10], matrix_b[11]);
            $display("  [%0d, %0d, %0d, %0d]", matrix_b[12], matrix_b[13], matrix_b[14], matrix_b[15]);
            $display("Output matrix (row-major, bias + ReLU + scale + saturation):");
            $display("  [%0d, %0d, %0d, %0d]", observed_output[0], observed_output[1], observed_output[2], observed_output[3]);
            $display("  [%0d, %0d, %0d, %0d]", observed_output[4], observed_output[5], observed_output[6], observed_output[7]);
            $display("  [%0d, %0d, %0d, %0d]", observed_output[8], observed_output[9], observed_output[10], observed_output[11]);
            $display("  [%0d, %0d, %0d, %0d]", observed_output[12], observed_output[13], observed_output[14], observed_output[15]);
        end
    endtask

    // Scalar arguments make this task usable with plain Verilog-2001.
    // Inputs and expected results use conventional row-major indexing.
    task run_case;
        input [7:0] a_0; input [7:0] a_1; input [7:0] a_2; input [7:0] a_3;
        input [7:0] a_4; input [7:0] a_5; input [7:0] a_6; input [7:0] a_7;
        input [7:0] a_8; input [7:0] a_9; input [7:0] a_10; input [7:0] a_11;
        input [7:0] a_12; input [7:0] a_13; input [7:0] a_14; input [7:0] a_15;
        input [7:0] b_0; input [7:0] b_1; input [7:0] b_2; input [7:0] b_3;
        input [7:0] b_4; input [7:0] b_5; input [7:0] b_6; input [7:0] b_7;
        input [7:0] b_8; input [7:0] b_9; input [7:0] b_10; input [7:0] b_11;
        input [7:0] b_12; input [7:0] b_13; input [7:0] b_14; input [7:0] b_15;
        input signed [19:0] case_bias_value;
        input        [1:0]  case_quantization_shift;
        input [7:0] expected_0; input [7:0] expected_1; input [7:0] expected_2; input [7:0] expected_3;
        input [7:0] expected_4; input [7:0] expected_5; input [7:0] expected_6; input [7:0] expected_7;
        input [7:0] expected_8; input [7:0] expected_9; input [7:0] expected_10; input [7:0] expected_11;
        input [7:0] expected_12; input [7:0] expected_13; input [7:0] expected_14; input [7:0] expected_15;
        begin
            matrix_a[0]=a_0; matrix_a[1]=a_1; matrix_a[2]=a_2; matrix_a[3]=a_3;
            matrix_a[4]=a_4; matrix_a[5]=a_5; matrix_a[6]=a_6; matrix_a[7]=a_7;
            matrix_a[8]=a_8; matrix_a[9]=a_9; matrix_a[10]=a_10; matrix_a[11]=a_11;
            matrix_a[12]=a_12; matrix_a[13]=a_13; matrix_a[14]=a_14; matrix_a[15]=a_15;
            matrix_b[0]=b_0; matrix_b[1]=b_1; matrix_b[2]=b_2; matrix_b[3]=b_3;
            matrix_b[4]=b_4; matrix_b[5]=b_5; matrix_b[6]=b_6; matrix_b[7]=b_7;
            matrix_b[8]=b_8; matrix_b[9]=b_9; matrix_b[10]=b_10; matrix_b[11]=b_11;
            matrix_b[12]=b_12; matrix_b[13]=b_13; matrix_b[14]=b_14; matrix_b[15]=b_15;
            bias_value=case_bias_value;
            quantization_shift=case_quantization_shift;
            expected_output[0]=expected_0; expected_output[1]=expected_1; expected_output[2]=expected_2; expected_output[3]=expected_3;
            expected_output[4]=expected_4; expected_output[5]=expected_5; expected_output[6]=expected_6; expected_output[7]=expected_7;
            expected_output[8]=expected_8; expected_output[9]=expected_9; expected_output[10]=expected_10; expected_output[11]=expected_11;
            expected_output[12]=expected_12; expected_output[13]=expected_13; expected_output[14]=expected_14; expected_output[15]=expected_15;
            for (row_index = 0; row_index < 16; row_index = row_index + 1)
                observed_output[row_index] = 8'd0;

            case_number = case_number + 1;
            reset_inverted_input = 1'b1;
            matrix_a_input = 8'd0;
            matrix_b_input = 8'd0;
            #1;
            if ((dut.implementation.a_input_buffer.buffer_0 !== 0) ||
                (dut.implementation.a_input_buffer.buffer_1 !== 0) ||
                (dut.implementation.a_input_buffer.buffer_2 !== 0) ||
                (dut.implementation.a_input_buffer.buffer_3 !== 0) ||
                (dut.implementation.b_input_buffer.buffer_0 !== 0) ||
                (dut.implementation.b_input_buffer.buffer_1 !== 0) ||
                (dut.implementation.b_input_buffer.buffer_2 !== 0) ||
                (dut.implementation.b_input_buffer.buffer_3 !== 0))
                $fatal(1, "FAIL tb_matrix_multiplier case %0d: reset did not clear input buffers", case_number);
            if (trace_enable)
                $display("Reset ABuffer=[0,0,0,0], BBuffer=[0,0,0,0]");

            repeat (2) @(posedge clk);
            @(negedge clk);
            reset_inverted_input = 1'b0;
            for (active_edge = 0; active_edge < 58; active_edge = active_edge + 1) begin
                drive_serial_slot(active_edge);
                #1;
                applied_input_shift = dut.implementation.controller.input_buffer_shift_enable;
                applied_compute = dut.implementation.controller.compute_enable;
                applied_drain = dut.implementation.controller.accumulator_shift_enable;
                applied_output_shift = dut.implementation.controller.output_buffer_shift_enable;
                emitted_output = matrix_o_output;
                if ((bias_value !== case_bias_value) ||
                    (quantization_shift !== case_quantization_shift))
                    $fatal(1, "FAIL tb_matrix_multiplier case %0d: bias or shift changed while running", case_number);
                if (active_edge >= 42) begin
                    output_word_index = active_edge - 42;
                    observed_output[(3 - (output_word_index / 4)) * 4 + (output_word_index % 4)] = emitted_output;
                    if (emitted_output !== expected_output[(3 - (output_word_index / 4)) * 4 + (output_word_index % 4)])
                        $fatal(1, "FAIL tb_matrix_multiplier case %0d: output word %0d=%0d expected %0d",
                               case_number, output_word_index, emitted_output,
                               expected_output[(3 - (output_word_index / 4)) * 4 + (output_word_index % 4)]);
                end
                @(posedge clk); #1;
                if (trace_enable)
                    print_cycle_state(active_edge + 1);
                @(negedge clk);
            end

            if (dut.implementation.controller.done !== 1'b1)
                $fatal(1, "FAIL tb_matrix_multiplier case %0d: wrapper did not complete", case_number);
            if (trace_enable)
                print_case_matrices();
            $display("Case %0d passed: all 16 bias/ReLU/scaled outputs verified", case_number);
        end
    endtask

    initial begin
        clk = 1'b0;
        reset_inverted_input = 1'b1;
        matrix_a_input = 8'd0;
        matrix_b_input = 8'd0;
        bias_value = 20'sd0;
        quantization_shift = 2'd0;
        trace_enable = 1'b1;
        case_number = 0;

        // Readable reference case: A=B=[1,2,...,16].
        run_case(
            8'd1,8'd2,8'd3,8'd4,8'd5,8'd6,8'd7,8'd8,8'd9,8'd10,8'd11,8'd12,8'd13,8'd14,8'd15,8'd16,
            8'd1,8'd2,8'd3,8'd4,8'd5,8'd6,8'd7,8'd8,8'd9,8'd10,8'd11,8'd12,8'd13,8'd14,8'd15,8'd16,
            -20'sd100,2'd1,
            8'd0,8'd0,8'd5,8'd10,8'd51,8'd64,8'd77,8'd90,8'd107,8'd127,8'd127,8'd127,8'd127,8'd127,8'd127,8'd127
        );

        // Generated calls use the same run_case task without verbose tracing.
        trace_enable = 1'b0;
`include "tb/tb_matrix_multiplier_random_cases.vh"

        $display("PASS tb_matrix_multiplier: %0d deterministic and random cases verified", case_number);
        $finish;
    end
endmodule
