// Skew Network staggers the input arrays across time so they hit the 
// Processing Elements at the exact right clock cycle.
module skew_network (
    input wire clk, rst_n,
    input wire signed [7:0] in_0, in_1, in_2, in_3,
    output wire signed [7:0] out_0, out_1, out_2, out_3
);
    assign out_0 = in_0;
    shift_register #(.DEPTH(1)) delay_1 (.clk(clk), .rst_n(rst_n), .in(in_1), .out(out_1));
    shift_register #(.DEPTH(2)) delay_2 (.clk(clk), .rst_n(rst_n), .in(in_2), .out(out_2));
    shift_register #(.DEPTH(3)) delay_3 (.clk(clk), .rst_n(rst_n), .in(in_3), .out(out_3));
endmodule
