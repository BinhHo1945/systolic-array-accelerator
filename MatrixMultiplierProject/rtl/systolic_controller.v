`timescale 1ns/1ps

// Fixed-schedule controller for one 4x4 multiplication.
// It starts at the first rising edge after clear is released and remains idle
// after its 58th active edge.  Reassert clear to begin another operation.
module systolic_controller (
    input  wire clk,
    input  wire clear,
    output reg  input_buffer_shift_enable,
    output reg  compute_enable,
    output reg  accumulator_shift_enable,
    output reg  output_buffer_shift_enable,
    output reg  done
);

    reg [5:0] cycle_count;

    always @(posedge clk or posedge clear) begin
        if (clear) begin
            cycle_count <= 6'd0;
            done        <= 1'b0;
        end else if (!done) begin
            if (cycle_count == 6'd57)
                done <= 1'b1;
            else
                cycle_count <= cycle_count + 6'd1;
        end
    end

    always @(*) begin
        input_buffer_shift_enable  = 1'b0;
        compute_enable             = 1'b0;
        accumulator_shift_enable   = 1'b0;
        output_buffer_shift_enable = 1'b0;

        if (!clear && !done) begin
            // Serial slots for vectors t=0 through t=9.
            if (cycle_count < 6'd40)
                input_buffer_shift_enable = 1'b1;

            // PE cycles t=0 through t=9 occur at active edges 4,8,...,40.
            if ((cycle_count >= 6'd4) && (cycle_count <= 6'd40) &&
                ((cycle_count % 6'd4) == 6'd0))
                compute_enable = 1'b1;

            // Capture a bottom accumulator row while shifting all sums down.
            if ((cycle_count == 6'd41) || (cycle_count == 6'd45) ||
                (cycle_count == 6'd49) || (cycle_count == 6'd53))
                accumulator_shift_enable = 1'b1;

            // Edges 42 through 57 emit the 16 serialized result words.
            if ((cycle_count >= 6'd42) && (cycle_count <= 6'd57))
                output_buffer_shift_enable = 1'b1;
        end
    end

endmodule
