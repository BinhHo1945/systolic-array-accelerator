`timescale 1ns/1ps
// Human-readable timing trace for one complete matrix multiplication.
module tb_systolic_tensor_core_trace;
    reg clk, rst_n, start;
    reg signed [7:0] data_in_a, data_in_b;
    reg signed [1:0] shift_scale;
    reg signed [19:0] bias_val;
    wire signed [7:0] data_out_c;
    wire busy, out_valid;
    reg signed [7:0] matrix_a [0:15];
    reg signed [7:0] matrix_b [0:15];
    reg signed [7:0] expected [0:15];
    reg signed [7:0] observed [0:15];
    reg observed_valid [0:15];
    reg signed [7:0] used_a0, used_a1, used_a2, used_a3;
    reg signed [7:0] used_b0, used_b1, used_b2, used_b3;
    integer i, index, trace_cycle, errors;

    systolic_tensor_core_top dut (
        clk, rst_n, start, data_in_a, data_in_b, shift_scale, bias_val,
        data_out_c, busy, out_valid
    );
    always #5 clk = ~clk;

    task print_state;
        begin
            case (dut.fsm.state)
                0: $write("IDLE");
                1: $write("LOAD");
                2: $write("COMPUTE");
                3: $write("DRAIN");
                default: $write("UNKNOWN");
            endcase
        end
    endtask

    task print_observed_matrix;
        integer row, col, element;
        begin
            $write("Output captured so far:\n");
            for (row = 0; row < 4; row = row + 1) begin
                $write("  C[%0d] = [", row);
                for (col = 0; col < 4; col = col + 1) begin
                    element = row * 4 + col;
                    if (observed_valid[element]) $write("%0d", observed[element]);
                    else                         $write("--");
                    if (col != 3) $write(", ");
                end
                $write("]\n");
            end
        end
    endtask

    task print_cycle;
        input integer phase;
        begin
            $display("");
            $write("========== Cycle %0d: ", trace_cycle);
            if (phase == 0) $write("RESET");
            else if (phase == 1) $write("LOAD");
            else if (phase == 2) $write("COMPUTE");
            else $write("DRAIN");
            $write(" | controller state after edge="); print_state;
            $display(" | busy=%b out_valid=%b", busy, out_valid);
            $display("Serial inputs used: A=%0d B=%0d | bias=%0d shift=%0d",
                     data_in_a, data_in_b, bias_val, shift_scale);
            $display("A load buffer: [%0d,%0d,%0d,%0d | %0d,%0d,%0d,%0d | %0d,%0d,%0d,%0d | %0d,%0d,%0d,%0d]",
                     dut.a_loader.buffer[0], dut.a_loader.buffer[1], dut.a_loader.buffer[2], dut.a_loader.buffer[3],
                     dut.a_loader.buffer[4], dut.a_loader.buffer[5], dut.a_loader.buffer[6], dut.a_loader.buffer[7],
                     dut.a_loader.buffer[8], dut.a_loader.buffer[9], dut.a_loader.buffer[10], dut.a_loader.buffer[11],
                     dut.a_loader.buffer[12], dut.a_loader.buffer[13], dut.a_loader.buffer[14], dut.a_loader.buffer[15]);
            $display("B load buffer: [%0d,%0d,%0d,%0d | %0d,%0d,%0d,%0d | %0d,%0d,%0d,%0d | %0d,%0d,%0d,%0d]",
                     dut.b_loader.buffer[0], dut.b_loader.buffer[1], dut.b_loader.buffer[2], dut.b_loader.buffer[3],
                     dut.b_loader.buffer[4], dut.b_loader.buffer[5], dut.b_loader.buffer[6], dut.b_loader.buffer[7],
                     dut.b_loader.buffer[8], dut.b_loader.buffer[9], dut.b_loader.buffer[10], dut.b_loader.buffer[11],
                     dut.b_loader.buffer[12], dut.b_loader.buffer[13], dut.b_loader.buffer[14], dut.b_loader.buffer[15]);
            $display("PE boundary streams used: A=[%0d,%0d,%0d,%0d] B=[%0d,%0d,%0d,%0d]",
                     used_a0, used_a1, used_a2, used_a3, used_b0, used_b1, used_b2, used_b3);
            $display("PE sums row 0: [%0d,%0d,%0d,%0d]", dut.array.s00, dut.array.s01, dut.array.s02, dut.array.s03);
            $display("PE sums row 1: [%0d,%0d,%0d,%0d]", dut.array.s10, dut.array.s11, dut.array.s12, dut.array.s13);
            $display("PE sums row 2: [%0d,%0d,%0d,%0d]", dut.array.s20, dut.array.s21, dut.array.s22, dut.array.s23);
            $display("PE sums row 3: [%0d,%0d,%0d,%0d]", dut.array.s30, dut.array.s31, dut.array.s32, dut.array.s33);
            $display("Bottom row raw=[%0d,%0d,%0d,%0d] quantized=[%0d,%0d,%0d,%0d]",
                     dut.sum0, dut.sum1, dut.sum2, dut.sum3, dut.quant0, dut.quant1, dut.quant2, dut.quant3);
            $display("PISO=[%0d,%0d,%0d,%0d] serial_out=%0d", dut.piso.pipeline[0], dut.piso.pipeline[1],
                     dut.piso.pipeline[2], dut.piso.pipeline[3], data_out_c);
            print_observed_matrix;
        end
    endtask

    task capture_compute_inputs;
        begin
            used_a0 = dut.a0; used_a1 = dut.a1; used_a2 = dut.a2; used_a3 = dut.a3;
            used_b0 = dut.b0; used_b1 = dut.b1; used_b2 = dut.b2; used_b3 = dut.b3;
        end
    endtask

    initial begin
        clk = 0; rst_n = 0; start = 0; data_in_a = 0; data_in_b = 0;
        bias_val = 0; shift_scale = 0; trace_cycle = 0; errors = 0;
        used_a0 = 0; used_a1 = 0; used_a2 = 0; used_a3 = 0;
        used_b0 = 0; used_b1 = 0; used_b2 = 0; used_b3 = 0;

        // A is [0..15] and B is identity, so C=A and every result is in range.
        for (i = 0; i < 16; i = i + 1) begin
            matrix_a[i] = i;
            matrix_b[i] = ((i == 0) || (i == 5) || (i == 10) || (i == 15)) ? 1 : 0;
            expected[i] = i;
            observed[i] = 0;
            observed_valid[i] = 0;
        end

        $display("Human-readable systolic multiplier trace");
        $display("A = [0,1,2,3 | 4,5,6,7 | 8,9,10,11 | 12,13,14,15]");
        $display("B = [1,0,0,0 | 0,1,0,0 | 0,0,1,0 | 0,0,0,1] (identity)");
        $display("Expected quantized C = [0,1,2,3 | 4,5,6,7 | 8,9,10,11 | 12,13,14,15]");
        $display("Quantization: bias=0, shift=0; no value is saturated.");

        repeat (2) @(posedge clk);
        #1; print_cycle(0);
        @(negedge clk); rst_n = 1; start = 1;
        @(posedge clk);
        @(negedge clk); start = 0; data_in_a = matrix_a[0]; data_in_b = matrix_b[0];

        // Sixteen matrix-load edges.
        for (i = 0; i < 16; i = i + 1) begin
            if (i != 0) begin
                @(negedge clk); data_in_a = matrix_a[i]; data_in_b = matrix_b[i];
            end
            capture_compute_inputs;
            @(posedge clk); #1; trace_cycle = trace_cycle + 1; print_cycle(1);
        end
        @(negedge clk); data_in_a = 0; data_in_b = 0;

        // Ten systolic compute edges. Inputs captured before the edge are what
        // each left/top array boundary actually sees on that edge.
        for (i = 0; i < 10; i = i + 1) begin
            capture_compute_inputs;
            @(posedge clk); #1; trace_cycle = trace_cycle + 1; print_cycle(2);
        end

        // Sixteen drain edges: four serialized words for each output row.
        for (i = 0; i < 16; i = i + 1) begin
            capture_compute_inputs;
            @(posedge clk); #1;
            index = (3 - (i / 4)) * 4 + (i % 4);
            observed[index] = data_out_c;
            observed_valid[index] = 1;
            trace_cycle = trace_cycle + 1;
            print_cycle(3);
        end

        for (i = 0; i < 16; i = i + 1)
            if (observed[i] !== expected[i]) begin
                errors = errors + 1;
                $display("FAIL trace output[%0d]=%0d expected %0d", i, observed[i], expected[i]);
            end
        if (errors != 0) $fatal(1, "FAIL tb_systolic_tensor_core_trace");
        $display("PASS tb_systolic_tensor_core_trace: all output values match expected C.");
        $finish;
    end
endmodule
