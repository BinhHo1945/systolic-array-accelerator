// Skew Network staggers the input arrays across time so they hit the
// Processing Elements at the exact right clock cycle.
module skew_network (
    input wire clk, rst_n,
    input wire [31:0] in_bus,    // {in3, in2, in1, in0}, 8 bits each
    output wire [31:0] out_bus   // {out3, out2, out1, out0}, 8 bits each
);

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : skew_delays
            if (i == 0) begin
                // Depth 0: straight through
                assign out_bus[i*8 +: 8] = in_bus[i*8 +: 8];
            end else begin
                shift_register #(
                    .DEPTH(i)
                ) delay_line (
                    .clk(clk),
                    .rst_n(rst_n),
                    .in(in_bus[i*8 +: 8]),
                    .out(out_bus[i*8 +: 8])
                );
            end
        end
    endgenerate

endmodule