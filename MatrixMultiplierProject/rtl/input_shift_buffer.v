`timescale 1ns/1ps

// Four-entry serial-in, parallel-out input buffer.  A word enters buffer_3
// and moves toward buffer_0 on each enabled shift.
module input_shift_buffer (
    input  wire       clk,
    input  wire       clear,
    input  wire       shift_enable,
    input  wire [7:0] serial_input,
    output wire [7:0] data_0,
    output wire [7:0] data_1,
    output wire [7:0] data_2,
    output wire [7:0] data_3
);

    reg [7:0] buffer_0;
    reg [7:0] buffer_1;
    reg [7:0] buffer_2;
    reg [7:0] buffer_3;

    assign data_0 = buffer_0;
    assign data_1 = buffer_1;
    assign data_2 = buffer_2;
    assign data_3 = buffer_3;

    always @(posedge clk or posedge clear) begin
        if (clear) begin
            buffer_0 <= 8'd0;
            buffer_1 <= 8'd0;
            buffer_2 <= 8'd0;
            buffer_3 <= 8'd0;
        end else if (shift_enable) begin
            buffer_0 <= buffer_1;
            buffer_1 <= buffer_2;
            buffer_2 <= buffer_3;
            buffer_3 <= serial_input;
        end
    end

endmodule
