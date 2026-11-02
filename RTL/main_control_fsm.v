// The FSM that controls everything
module main_control_fsm (
    input wire clk, rst_n, start,
    output reg sipo_shift_en, pe_accum_en, pe_drain_en,
    output reg piso_load, piso_shift_en, busy, out_valid
);

    localparam IDLE = 3'd0, LOAD = 3'd1, COMPUTE = 3'd2, DRAIN = 3'd3;
    reg [2:0] state, next_state;
    reg [5:0] compute_counter; // Counts the number of compute cycles

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            compute_counter <= 6'd0;
        end else begin
            state <= next_state;

            if (state == IDLE) begin
                compute_counter <= 6'd0; // Reset the counter when going to IDLE
            end else begin
                compute_counter <= compute_counter + 1'b1;
            end
        end
    end

    always @(*) begin
        // Default values for all outputs
        sipo_shift_en = 1'b0;
        pe_accum_en   = 1'b0;
        pe_drain_en   = 1'b0;
        piso_load     = 1'b0;
        piso_shift_en = 1'b0;
        busy          = 1'b0;
        out_valid     = 1'b0;
        next_state    = state;

        case (state)
            IDLE: begin
                if (start) begin
                    busy = 1'b1;
                    next_state = LOAD;
                end
            end
            
            LOAD: begin
                busy = 1'b1;
                sipo_shift_en = 1'b1; // Shift in the serial data

                if (compute_counter == 6'd15) begin // 16 shifts for 4x4 array
                    next_state = COMPUTE;
                end
            end

            COMPUTE: begin
                busy = 1'b1;
                pe_accum_en = 1'b1; // Enable accumulation in the PEs

                if (compute_counter == 6'd25) begin // bottom-right PE has finished its final accumulation
                    next_state = DRAIN;
                end
            end
            DRAIN: begin
                busy = 1'b1;
                piso_shift_en = 1'b1; // Shift out the serial data
                out_valid = 1'b1; // Indicate that the output is valid

                // Pulse the array shift and PISO load once every 4 cycles
                // This grabs row 3, then row 2, then row 1, then row 0
                if (compute_counter == 6'd26 || compute_counter == 6'd30 || 
                    compute_counter == 6'd34 || compute_counter == 6'd38) begin
                    pe_drain_en = 1'b1; // Enable draining in the PEs
                    piso_load = 1'b1;   // Load the PISO with the next set of data
                end

                if (compute_counter == 6'd41) begin
                    next_state = IDLE;
                end
            end
            
            default: next_state = IDLE;
        endcase
    end

endmodule