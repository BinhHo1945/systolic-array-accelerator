// Processing Element (PE) multiplies two 8-bit inputs together and adds it
// to an internal sum, then forwards A and B to its neighbors.
module processing_element (
    input wire clk, rst_n, accum_en, drain_en,
    input wire signed [7:0] a_in, b_in,
    input wire signed [19:0] sum_in,
    output reg signed [19:0] sum_out,
    output reg signed [7:0] a_out, b_out
);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sum_out <= 0;
            a_out <= 0;
            b_out <= 0;
        end else begin
            // Forward inputs to neighbors on every clock cycle
            a_out <= a_in;
            b_out <= b_in;

            // Drain the sum if the control FSM flags it. This takes priority
            if (drain_en) begin
                sum_out <= sum_in;
            end
            // Only accumulate when the control FSM flags it
            else if (accum_en) begin
                sum_out <= sum_out + (a_in * b_in);
            end
        end
    end

endmodule