// 16 load edges, 10 systolic compute edges, then 16 drain/serial-output edges.
module main_control_fsm (
    input wire clk, rst_n, start,
    output reg sipo_shift_en, pe_accum_en, pe_drain_en,
    output reg piso_load, piso_shift_en, busy, out_valid
);
    localparam IDLE = 2'd0, LOAD = 2'd1, COMPUTE = 2'd2, DRAIN = 2'd3;
    reg [1:0] state;
    reg [4:0] cycle_count;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            cycle_count <= 5'd0;
        end else begin
            case (state)
                IDLE: if (start) begin state <= LOAD; cycle_count <= 5'd0; end
                LOAD: if (cycle_count == 5'd15) begin state <= COMPUTE; cycle_count <= 5'd0; end
                      else cycle_count <= cycle_count + 1'b1;
                COMPUTE: if (cycle_count == 5'd9) begin state <= DRAIN; cycle_count <= 5'd0; end
                         else cycle_count <= cycle_count + 1'b1;
                DRAIN: if (cycle_count == 5'd15) begin state <= IDLE; cycle_count <= 5'd0; end
                       else cycle_count <= cycle_count + 1'b1;
                default: begin state <= IDLE; cycle_count <= 5'd0; end
            endcase
        end
    end

    always @(*) begin
        sipo_shift_en = 1'b0; pe_accum_en = 1'b0; pe_drain_en = 1'b0;
        piso_load = 1'b0; piso_shift_en = 1'b0; busy = 1'b0; out_valid = 1'b0;
        case (state)
            LOAD: begin busy = 1'b1; sipo_shift_en = 1'b1; end
            COMPUTE: begin busy = 1'b1; pe_accum_en = 1'b1; end
            DRAIN: begin
                busy = 1'b1; out_valid = 1'b1; piso_shift_en = 1'b1;
                if ((cycle_count == 0) || (cycle_count == 4) ||
                    (cycle_count == 8) || (cycle_count == 12)) begin
                    pe_drain_en = 1'b1;
                    piso_load = 1'b1;
                end
            end
        endcase
    end
endmodule
