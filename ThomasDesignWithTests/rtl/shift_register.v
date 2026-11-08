// Shift registers stores the data in flip-flops
module shift_register #(
    parameter DEPTH = 3
)
(
    input wire clk, rst_n,
    input wire signed [7:0] in,
    output wire signed [7:0] out
);

    reg signed [7:0] pipeline [0:DEPTH-1];
    integer i;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // Reset all pipeline stages to 0
            for (i=0; i<DEPTH; i=i+1) begin
                pipeline[i] <= 0;
            end
        end else begin
            // Stage 0 always gets the fresh input
            pipeline[0] <= in;

            // Every other stage grabs the data from the stage behind it
            for (i=1; i<DEPTH; i=i+1) begin
                pipeline[i] <= pipeline[i-1];
            end
        end
    end

    assign out = pipeline[DEPTH-1]; // Output is the last stage of the pipeline

endmodule