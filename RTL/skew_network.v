// Skew Network staggers the input arrays across time so they hit the 
// Processing Elements at the exact right clock cycle.
module skew_network (
    input wire clk, rst_n,
    input wire signed [7:0] in_bus [0:3],
    output wire signed [7:0] out_bus [0:3]
);

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : skew_delays
            // If depth is 0, we can't instantiate a 0-length shift register.
            // It just passes straight through as a wire.
            if (i == 0) begin
                assign out_bus[i] = in_bus[i];
            end 
            // For rows 1, 2, and 3, instantiate your shift register
            // and pass 'i' as the DEPTH parameter.
            else begin
                shift_register #(
                    .DEPTH(i)
                ) delay_line (
                    .clk(clk),
                    .rst_n(rst_n),
                    .in(in_bus[i]),
                    .out(out_bus[i])
                );
            end
        end
    endgenerate

endmodule