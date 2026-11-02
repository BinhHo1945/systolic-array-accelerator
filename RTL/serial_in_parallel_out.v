// Serial in parallel out (SIPO) takes the 1-byte inputs and turns them into a 
// 4-byte parallel output.
module serial_in_parallel_out (
    input wire clk, rst_n, shift_en,
    input wire signed [7:0] serial_in,
    output reg signed [7:0] parallel_out_0, parallel_out_1, 
    output reg signed [7:0] parallel_out_2, parallel_out_3
);

    reg [1:0] counter;
    reg [7:0] pipeline [0:2]; // 3-stage pipeline for 4 bytes
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            counter <= 2'd0;
            parallel_out_0 <= 0;
            parallel_out_1 <= 0;
            parallel_out_2 <= 0;
            parallel_out_3 <= 0;

            for (i=0; i<3; i=i+1) begin
                pipeline[i] <= 0;
            end
        end else begin
            if (shift_en) begin
                // Shift the pipeline
                pipeline[0] <= serial_in;
                pipeline[1] <= pipeline[0];
                pipeline[2] <= pipeline[1];

                if (counter == 2'd3) begin
                    // Reset counter after 4 shifts
                    counter <= 2'd0;

                    // Update parallel outputs
                    parallel_out_0 <= serial_in;
                    parallel_out_1 <= pipeline[0];
                    parallel_out_2 <= pipeline[1];
                    parallel_out_3 <= pipeline[2];
                end else begin
                    counter <= counter + 1;
                end
            end
        end
    end

endmodule