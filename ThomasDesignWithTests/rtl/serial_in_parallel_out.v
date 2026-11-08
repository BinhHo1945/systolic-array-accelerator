// Load a 4x4 matrix in row-major order, then emit the four input streams
// required at a systolic-array boundary. STREAM_KIND 0 is A rows; 1 is B columns.
module serial_in_parallel_out #(
    parameter STREAM_KIND = 0
) (
    input wire clk, rst_n, shift_en, compute_en,
    input wire signed [7:0] serial_in,
    output reg signed [7:0] parallel_out_0, parallel_out_1,
    output reg signed [7:0] parallel_out_2, parallel_out_3
);
    reg signed [7:0] buffer [0:15];
    reg [3:0] compute_cycle;
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            compute_cycle <= 4'd0;
            for (i = 0; i < 16; i = i + 1) buffer[i] <= 8'sd0;
        end else if (shift_en) begin
            buffer[15] <= serial_in;
            for (i = 0; i < 15; i = i + 1) buffer[i] <= buffer[i + 1];
            compute_cycle <= 4'd0;
        end else if (compute_en) begin
            compute_cycle <= compute_cycle + 1'b1;
        end
    end

    always @(*) begin
        parallel_out_0 = 8'sd0;
        parallel_out_1 = 8'sd0;
        parallel_out_2 = 8'sd0;
        parallel_out_3 = 8'sd0;
        if (STREAM_KIND == 0) begin
            // A lane r presents A[r][cycle-r].
            if (compute_cycle < 4) parallel_out_0 = buffer[compute_cycle];
            if ((compute_cycle >= 1) && (compute_cycle <= 4)) parallel_out_1 = buffer[4 + compute_cycle - 1];
            if ((compute_cycle >= 2) && (compute_cycle <= 5)) parallel_out_2 = buffer[8 + compute_cycle - 2];
            if ((compute_cycle >= 3) && (compute_cycle <= 6)) parallel_out_3 = buffer[12 + compute_cycle - 3];
        end else begin
            // B lane c presents B[cycle-c][c].
            if (compute_cycle < 4) parallel_out_0 = buffer[compute_cycle * 4];
            if ((compute_cycle >= 1) && (compute_cycle <= 4)) parallel_out_1 = buffer[(compute_cycle - 1) * 4 + 1];
            if ((compute_cycle >= 2) && (compute_cycle <= 5)) parallel_out_2 = buffer[(compute_cycle - 2) * 4 + 2];
            if ((compute_cycle >= 3) && (compute_cycle <= 6)) parallel_out_3 = buffer[(compute_cycle - 3) * 4 + 3];
        end
    end
endmodule
