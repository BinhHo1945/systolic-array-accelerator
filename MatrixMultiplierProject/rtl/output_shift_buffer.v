`timescale 1ns/1ps

// Four-entry parallel-in, serial-out result buffer.  Parallel loading has
// priority so the last word of one row can be emitted while the next row is
// captured on that same clock edge.
module output_shift_buffer (
    input  wire       clk,
    input  wire       clear,
    input  wire       load_enable,
    input  wire       shift_enable,
    input  wire [7:0] parallel_input_0,
    input  wire [7:0] parallel_input_1,
    input  wire [7:0] parallel_input_2,
    input  wire [7:0] parallel_input_3,
    output wire [7:0] serial_output
);

    reg [7:0] buffer_0;
    reg [7:0] buffer_1;
    reg [7:0] buffer_2;
    reg [7:0] buffer_3;

    assign serial_output = buffer_0;

    always @(posedge clk or posedge clear) begin
        if (clear) begin
            buffer_0 <= 8'd0;
            buffer_1 <= 8'd0;
            buffer_2 <= 8'd0;
            buffer_3 <= 8'd0;
        end else if (load_enable) begin
            buffer_0 <= parallel_input_0;
            buffer_1 <= parallel_input_1;
            buffer_2 <= parallel_input_2;
            buffer_3 <= parallel_input_3;
        end else if (shift_enable) begin
            buffer_0 <= buffer_1;
            buffer_1 <= buffer_2;
            buffer_2 <= buffer_3;
            buffer_3 <= 8'd0;
        end
    end

endmodule
