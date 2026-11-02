// 4x4 MAC (Multiply-Accumulate) Processing Element Array is a net of wires
// that connects 16 processing elements together in a 4x4 grid
module mac_pe_array_4x4 (
    input wire clk, rst_n, accum_en, drain_en,
    input wire signed [7:0] a_in [0:3], 
    input wire signed [7:0] b_in [0:3],
    output wire signed [19:0] sum_out [0:3]
);

    // Internal wires to connect the processing elements
    wire signed [7:0] a_wire [0:3][0:3];
    wire signed [7:0] b_wire [0:3][0:3];
    wire signed [19:0] sum_wire [0:3][0:3];

    // Instantiate the 4x4 array of processing elements
    genvar i, j;
    generate
        for (i = 0; i < 4; i = i + 1) begin : row
            for (j = 0; j < 4; j = j + 1) begin : col
                processing_element pe (
                    .clk(clk),
                    .rst_n(rst_n),
                    .accum_en(accum_en),
                    .drain_en(drain_en),
                    .a_in(j == 0 ? a_in[i] : a_wire[i][j-1]),
                    .b_in(i == 0 ? b_in[j] : b_wire[i-1][j]),
                    .sum_in(i == 0 ? 20'sd0 : sum_wire[i-1][j]),
                    .sum_out(sum_wire[i][j]),
                    .a_out(a_wire[i][j]),
                    .b_out(b_wire[i][j])
                );
            end
        end
    endgenerate

    // Assign the bottom row directly to the module outputs
    assign sum_out[0] = sum_wire[3][0];
    assign sum_out[1] = sum_wire[3][1];
    assign sum_out[2] = sum_wire[3][2];
    assign sum_out[3] = sum_wire[3][3];

endmodule