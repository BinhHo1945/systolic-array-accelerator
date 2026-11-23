// One signed multiply-accumulate cell in the 4x4 systolic array.
module processing_element (
    input wire clk, rst_n, accum_en, drain_en,
    input wire signed [7:0] a_in, b_in,
    input wire signed [19:0] sum_in,
    output reg signed [19:0] sum_out,
    output reg signed [7:0] a_out, b_out
);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sum_out <= 20'sd0;
            a_out <= 8'sd0;
            b_out <= 8'sd0;
        end else if (accum_en) begin
            // Moving data only in COMPUTE avoids pre-filling the PE pipeline
            // during the 16-cycle LOAD phase.
            a_out <= a_in;
            b_out <= b_in;
            sum_out <= sum_out + (a_in * b_in);
        end else if (drain_en) begin
            sum_out <= sum_in;
        end
    end

endmodule
