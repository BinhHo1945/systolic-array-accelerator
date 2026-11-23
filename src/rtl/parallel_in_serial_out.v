// Parallel in serial out (PISO) takes the 4-byte inputs and turns them into a 
// 1-byte serial output.
//
// Proper use waits for all four bytes to be loaded (sending load_en for one 
// cycle), then sends shift_en for four cycles to shift out the data.
module parallel_in_serial_out (
    input wire clk, rst_n,
    input wire shift_en, load_en,
    input wire signed [7:0] parallel_in_0, parallel_in_1, 
    input wire signed [7:0] parallel_in_2, parallel_in_3,
    output wire signed [7:0] serial_out
);

    reg signed [7:0] pipeline [0:3]; // 4-stage pipeline for 4 bytes

    assign serial_out = pipeline[0]; // Output is the first stage of the pipeline

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Reset all pipeline stages to 0
            pipeline[0] <= 8'sd0;
            pipeline[1] <= 8'sd0;
            pipeline[2] <= 8'sd0;
            pipeline[3] <= 8'sd0;
        end else if (load_en) begin
            // Load the parallel inputs into the flip-flop pipeline simultaneously
            pipeline[0] <= parallel_in_0;
            pipeline[1] <= parallel_in_1;
            pipeline[2] <= parallel_in_2;
            pipeline[3] <= parallel_in_3;
        end else if (shift_en) begin
            // Shift the pipeline
            pipeline[0] <= pipeline[1];
            pipeline[1] <= pipeline[2];
            pipeline[2] <= pipeline[3];
            pipeline[3] <= 8'sd0; // Clear the last stage
        end
    end

endmodule