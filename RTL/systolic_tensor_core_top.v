// The top module for the systolic tensor core. It ties everything together
module systolic_tensor_core_top (
    input wire clk, rst_n, start,
    input wire signed [7:0] data_in_a, data_in_b,
    input wire signed [1:0] shift_scale,
    input wire signed [19:0] bias_val, // This could be multiplexed or hardcoded to save pins
    output wire signed [7:0] data_out_c, 
    output wire busy, out_valid
);

    // FSM driven enables
    wire sipo_shift_en, pe_accum_en, pe_drain_en, piso_load, piso_shift_en;

    wire signed [7:0] sipo_a_out [0:3]; // SIPO to skew
    wire signed [7:0] skew_a_out [0:3]; // Skew to MAC array
    wire signed [7:0] sipo_b_out [0:3];
    wire signed [7:0] skew_b_out [0:3];

    wire signed [19:0] array_col_sums [0:3]; // MAC array to post processor
    wire signed [7:0] quantized_cols [0:3]; // Post processor to PISO

    main_control_fsm fsm (
        .clk(clk), .rst_n(rst_n), .start(start),
        .sipo_shift_en(sipo_shift_en), .pe_accum_en(pe_accum_en), .pe_drain_en(pe_drain_en),
        .piso_load(piso_load), .piso_shift_en(piso_shift_en), .busy(busy), .out_valid(out_valid)
    );

    serial_in_parallel_out sipo_a (
        .clk(clk), .rst_n(rst_n), 
        .shift_en(sipo_shift_en), .compute_en(pe_accum_en),
        .serial_in(data_in_a), 
        .parallel_out_0(sipo_a_out[0]), .parallel_out_1(sipo_a_out[1]),
        .parallel_out_2(sipo_a_out[2]), .parallel_out_3(sipo_a_out[3])
    );

    serial_in_parallel_out sipo_b (
        .clk(clk), .rst_n(rst_n), 
        .shift_en(sipo_shift_en), .compute_en(pe_accum_en),
        .serial_in(data_in_b), 
        .parallel_out_0(sipo_b_out[0]), .parallel_out_1(sipo_b_out[1]),
        .parallel_out_2(sipo_b_out[2]), .parallel_out_3(sipo_b_out[3])
    );

    skew_network skew_a (
        .clk(clk), .rst_n(rst_n),
        .in_bus(sipo_a_out),
        .out_bus(skew_a_out)
    );

    skew_network skew_b (
        .clk(clk), .rst_n(rst_n),
        .in_bus(sipo_b_out),
        .out_bus(skew_b_out)
    );

    mac_pe_array_4x4 mac_array (
        .clk(clk), .rst_n(rst_n), .accum_en(pe_accum_en), .drain_en(pe_drain_en),
        .a_in(skew_a_out), .b_in(skew_b_out),
        .sum_out(array_col_sums)
    );

    genvar i;
    generate
        for (i = 0; i < 4; i = i + 1) begin : post_processing
            post_processor pp (
                .raw_sum_in(array_col_sums[i]),
                .bias_val(bias_val),
                .shift_scale(shift_scale),
                .quantized_out(quantized_cols[i])
            );
        end
    endgenerate

    parallel_in_serial_out piso (
        .clk(clk), .rst_n(rst_n), .load_en(piso_load), .shift_en(piso_shift_en),
        .parallel_in_0(quantized_cols[0]), .parallel_in_1(quantized_cols[1]),
        .parallel_in_2(quantized_cols[2]), .parallel_in_3(quantized_cols[3]),
        .serial_out(data_out_c)
    );

endmodule