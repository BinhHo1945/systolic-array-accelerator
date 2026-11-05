`timescale 1ns/1ps

// Verilog-2001-compatible 4x4 PE grid.  The scalar boundary ports avoid
// SystemVerilog unpacked-array ports while retaining the row/column topology.
module systolic_array_4x4 (
    input  wire        clk,
    input  wire        clear,
    input  wire        compute_enable,
    input  wire        accumulator_shift_enable,
    input  wire [7:0]  a_row_0,
    input  wire [7:0]  a_row_1,
    input  wire [7:0]  a_row_2,
    input  wire [7:0]  a_row_3,
    input  wire [7:0]  b_column_0,
    input  wire [7:0]  b_column_1,
    input  wire [7:0]  b_column_2,
    input  wire [7:0]  b_column_3,
    output wire [19:0] bottom_sum_0,
    output wire [19:0] bottom_sum_1,
    output wire [19:0] bottom_sum_2,
    output wire [19:0] bottom_sum_3
);

    wire [7:0] left_boundary [0:3];
    wire [7:0] top_boundary  [0:3];
    wire [7:0] a_pipe        [0:15];
    wire [7:0] b_pipe        [0:15];
    wire [19:0] sum_pipe     [0:15];

    assign left_boundary[0] = a_row_0;
    assign left_boundary[1] = a_row_1;
    assign left_boundary[2] = a_row_2;
    assign left_boundary[3] = a_row_3;
    assign top_boundary[0] = b_column_0;
    assign top_boundary[1] = b_column_1;
    assign top_boundary[2] = b_column_2;
    assign top_boundary[3] = b_column_3;

    genvar row;
    genvar column;
    generate
        for (row = 0; row < 4; row = row + 1) begin : rows
            for (column = 0; column < 4; column = column + 1) begin : columns
                processing_element pe (
                    .clk                     (clk),
                    .clear                   (clear),
                    .compute_enable          (compute_enable),
                    .accumulator_shift_enable(accumulator_shift_enable),
                    .a_in((column == 0) ? left_boundary[row] :
                          a_pipe[(row * 4) + column - 1]),
                    .b_in((row == 0) ? top_boundary[column] :
                          b_pipe[((row - 1) * 4) + column]),
                    .sum_in((row == 0) ? 20'd0 :
                            sum_pipe[((row - 1) * 4) + column]),
                    .sum_out(sum_pipe[(row * 4) + column]),
                    .a_out  (a_pipe[(row * 4) + column]),
                    .b_out  (b_pipe[(row * 4) + column])
                );
            end
        end
    endgenerate

    assign bottom_sum_0 = sum_pipe[12];
    assign bottom_sum_1 = sum_pipe[13];
    assign bottom_sum_2 = sum_pipe[14];
    assign bottom_sum_3 = sum_pipe[15];

endmodule
