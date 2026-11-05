`timescale 1ns/1ps

module tb_systolic_array_4x4;
    reg clk;
    reg clear;
    reg compute_enable;
    reg accumulator_shift_enable;
    reg [7:0] a_row_0;
    reg [7:0] a_row_1;
    reg [7:0] a_row_2;
    reg [7:0] a_row_3;
    reg [7:0] b_column_0;
    reg [7:0] b_column_1;
    reg [7:0] b_column_2;
    reg [7:0] b_column_3;
    wire [19:0] bottom_sum_0;
    wire [19:0] bottom_sum_1;
    wire [19:0] bottom_sum_2;
    wire [19:0] bottom_sum_3;

    reg [7:0] matrix_a [0:15];
    reg [7:0] matrix_b [0:15];
    reg [19:0] expected_sum [0:15];
    reg [19:0] saved_row_2 [0:3];
    integer row_index;
    integer column_index;
    integer shared_index;
    integer pe_cycle;

    systolic_array_4x4 dut (
        .clk(clk), .clear(clear), .compute_enable(compute_enable),
        .accumulator_shift_enable(accumulator_shift_enable),
        .a_row_0(a_row_0), .a_row_1(a_row_1), .a_row_2(a_row_2), .a_row_3(a_row_3),
        .b_column_0(b_column_0), .b_column_1(b_column_1),
        .b_column_2(b_column_2), .b_column_3(b_column_3),
        .bottom_sum_0(bottom_sum_0), .bottom_sum_1(bottom_sum_1),
        .bottom_sum_2(bottom_sum_2), .bottom_sum_3(bottom_sum_3)
    );

    always #5 clk = ~clk;

    task drive_skewed_vector;
        input integer t;
        begin
            a_row_0 = (t <= 3) ? matrix_a[t] : 8'd0;
            a_row_1 = ((t >= 1) && (t <= 4)) ? matrix_a[4 + t - 1] : 8'd0;
            a_row_2 = ((t >= 2) && (t <= 5)) ? matrix_a[8 + t - 2] : 8'd0;
            a_row_3 = ((t >= 3) && (t <= 6)) ? matrix_a[12 + t - 3] : 8'd0;
            b_column_0 = (t <= 3) ? matrix_b[t * 4] : 8'd0;
            b_column_1 = ((t >= 1) && (t <= 4)) ? matrix_b[(t - 1) * 4 + 1] : 8'd0;
            b_column_2 = ((t >= 2) && (t <= 5)) ? matrix_b[(t - 2) * 4 + 2] : 8'd0;
            b_column_3 = ((t >= 3) && (t <= 6)) ? matrix_b[(t - 3) * 4 + 3] : 8'd0;
        end
    endtask

    task check_accumulator_matrix;
        begin
            for (row_index = 0; row_index < 4; row_index = row_index + 1)
                for (column_index = 0; column_index < 4; column_index = column_index + 1)
                    if (dut.sum_pipe[row_index * 4 + column_index] !==
                        expected_sum[row_index * 4 + column_index])
                        $fatal(1, "FAIL tb_systolic_array_4x4: PE(%0d,%0d)=%0d expected %0d",
                               row_index, column_index,
                               dut.sum_pipe[row_index * 4 + column_index],
                               expected_sum[row_index * 4 + column_index]);
        end
    endtask

    initial begin
        clk = 1'b0;
        clear = 1'b1;
        compute_enable = 1'b0;
        accumulator_shift_enable = 1'b0;
        a_row_0 = 0; a_row_1 = 0; a_row_2 = 0; a_row_3 = 0;
        b_column_0 = 0; b_column_1 = 0; b_column_2 = 0; b_column_3 = 0;

        // A is 1..16 and B is 16..1.  Both use conventional row-major order.
        for (row_index = 0; row_index < 16; row_index = row_index + 1) begin
            matrix_a[row_index] = row_index + 1;
            matrix_b[row_index] = 16 - row_index;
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
        for (row_index = 0; row_index < 16; row_index = row_index + 1)
            if (dut.sum_pipe[row_index] !== 20'd0)
                $fatal(1, "FAIL tb_systolic_array_4x4: reset did not clear PE %0d", row_index);
        @(negedge clk);
        clear = 1'b0;
        compute_enable = 1'b1;
        for (pe_cycle = 0; pe_cycle < 10; pe_cycle = pe_cycle + 1) begin
            drive_skewed_vector(pe_cycle);
            @(posedge clk); #1;
            // Prove that operands advance exactly one hop per compute edge.
            if (pe_cycle == 0) begin
                if ((dut.a_pipe[0] !== matrix_a[0]) || (dut.b_pipe[0] !== matrix_b[0]) ||
                    (dut.a_pipe[1] !== 0) || (dut.b_pipe[4] !== 0))
                    $fatal(1, "FAIL tb_systolic_array_4x4: first operand hop is incorrect");
            end
            if (pe_cycle == 1) begin
                if ((dut.a_pipe[1] !== matrix_a[0]) || (dut.b_pipe[4] !== matrix_b[0]))
                    $fatal(1, "FAIL tb_systolic_array_4x4: second operand hop is incorrect");
            end
            @(negedge clk);
        end
        compute_enable = 1'b0;
        check_accumulator_matrix();

        // A drain edge exposes the old bottom row and shifts row 2 into it.
        saved_row_2[0] = dut.sum_pipe[8];
        saved_row_2[1] = dut.sum_pipe[9];
        saved_row_2[2] = dut.sum_pipe[10];
        saved_row_2[3] = dut.sum_pipe[11];
        accumulator_shift_enable = 1'b1;
        @(posedge clk); #1;
        if ((bottom_sum_0 !== saved_row_2[0]) || (bottom_sum_1 !== saved_row_2[1]) ||
            (bottom_sum_2 !== saved_row_2[2]) || (bottom_sum_3 !== saved_row_2[3]))
            $fatal(1, "FAIL tb_systolic_array_4x4: accumulator drain did not shift down");
        if ((dut.sum_pipe[0] !== 0) || (dut.sum_pipe[1] !== 0) ||
            (dut.sum_pipe[2] !== 0) || (dut.sum_pipe[3] !== 0))
            $fatal(1, "FAIL tb_systolic_array_4x4: top row not cleared by drain");

        $display("PASS tb_systolic_array_4x4");
        $finish;
    end
endmodule
