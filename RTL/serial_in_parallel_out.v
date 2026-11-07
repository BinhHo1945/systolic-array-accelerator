// Serial in parallel out (SIPO) takes the 1-byte inputs and turns them into a 
// 4-byte parallel output.
module serial_in_parallel_out (
    input wire clk, rst_n, shift_en, compute_en,
    input wire signed [7:0] serial_in,
    output wire signed [7:0] parallel_out_0, parallel_out_1, 
    output wire signed [7:0] parallel_out_2, parallel_out_3
);

    // reg [1:0] counter;
    // reg [7:0] pipeline [0:2]; // 3-stage pipeline for 4 bytes
    reg signed [7:0] buffer [0:15]; // 16-byte buffer for 4x4 array
    integer i;

    // The outputs always look at the bottom 4 bytes of the buffer
    assign parallel_out_0 = compute_en ? buffer[0] : 8'sd0;
    assign parallel_out_1 = compute_en ? buffer[1] : 8'sd0;
    assign parallel_out_2 = compute_en ? buffer[2] : 8'sd0;
    assign parallel_out_3 = compute_en ? buffer[3] : 8'sd0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 16; i = i + 1) begin
                buffer[i] <= 8'sd0;
            end
        end else if (shift_en) begin
            // Serial load (1 byte per cycle for 16 cycles)
            buffer[15] <= serial_in;
            for (i = 0; i < 15; i = i + 1) begin
                buffer[i] <= buffer[i+1];
            end
        end else if (compute_en) begin
            // Parallel Dump (4 bytes per cycle into the skew network)
            // Shift the next row/col of the matrix down to the output pins
            buffer[0] <= buffer[4];
            buffer[1] <= buffer[5];
            buffer[2] <= buffer[6];
            buffer[3] <= buffer[7];
            
            buffer[4] <= buffer[8];
            buffer[5] <= buffer[9];
            buffer[6] <= buffer[10];
            buffer[7] <= buffer[11];
            
            buffer[8] <= buffer[12];
            buffer[9] <= buffer[13];
            buffer[10] <= buffer[14];
            buffer[11] <= buffer[15];
            
            // Backfill the top of the buffer with zeros
            buffer[12] <= 8'sd0;
            buffer[13] <= 8'sd0;
            buffer[14] <= 8'sd0;
            buffer[15] <= 8'sd0;
        end
    end

endmodule