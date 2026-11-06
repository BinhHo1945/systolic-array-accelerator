// 4x4 MAC (Multiply-Accumulate) Processing Element Array is a net of wires
// that connects 16 processing elements together in a 4x4 grid.
// Buses are flattened for Verilog-2001: element k of an N-element bus
// occupies bits [k*W +: W].
module mac_pe_array_4x4 (
    input wire clk, rst_n, accum_en, drain_en,
    input wire [31:0] a_in,     // {a3, a2, a1, a0}, 8 bits each
    input wire [31:0] b_in,     // {b3, b2, b1, b0}, 8 bits each
    output wire [79:0] sum_out  // {s3, s2, s1, s0}, 20 bits each
);

    // Internal wires: PE (i,j) uses slot index i*4+j
    wire [127:0] a_wire;   // 16 x 8 bits
    wire [127:0] b_wire;   // 16 x 8 bits
    wire [319:0] sum_wire; // 16 x 20 bits

    genvar i, j;
    generate
        for (i = 0; i < 4; i = i + 1) begin : row
            for (j = 0; j < 4; j = j + 1) begin : col
                wire signed [7:0]  pe_a_in;
                wire signed [7:0]  pe_b_in;
                wire signed [19:0] pe_sum_in;

                // A comes from the left neighbour (or the external bus)
                if (j == 0) begin : a_edge
                    assign pe_a_in = a_in[i*8 +: 8];
                end else begin : a_inner
                    assign pe_a_in = a_wire[(i*4 + j - 1)*8 +: 8];
                end

                // B comes from the neighbour above (or the external bus)
                if (i == 0) begin : b_edge
                    assign pe_b_in = b_in[j*8 +: 8];
                end else begin : b_inner
                    assign pe_b_in = b_wire[((i-1)*4 + j)*8 +: 8];
                end

                // Sum comes from the neighbour above (or zero on the top row)
                if (i == 0) begin : s_edge
                    assign pe_sum_in = 20'sd0;
                end else begin : s_inner
                    assign pe_sum_in = sum_wire[((i-1)*4 + j)*20 +: 20];
                end

                processing_element pe (
                    .clk(clk),
                    .rst_n(rst_n),
                    .accum_en(accum_en),
                    .drain_en(drain_en),
                    .a_in(pe_a_in),
                    .b_in(pe_b_in),
                    .sum_in(pe_sum_in),
                    .sum_out(sum_wire[(i*4 + j)*20 +: 20]),
                    .a_out(a_wire[(i*4 + j)*8 +: 8]),
                    .b_out(b_wire[(i*4 + j)*8 +: 8])
                );
            end
        end
    endgenerate

    // Bottom row (row 3) goes to the module outputs
    assign sum_out[19:0]  = sum_wire[(12)*20 +: 20];
    assign sum_out[39:20] = sum_wire[(13)*20 +: 20];
    assign sum_out[59:40] = sum_wire[(14)*20 +: 20];
    assign sum_out[79:60] = sum_wire[(15)*20 +: 20];

endmodule