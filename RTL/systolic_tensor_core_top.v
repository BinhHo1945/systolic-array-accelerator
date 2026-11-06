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

	 // Flattened buses (element k occupies bits [k*W +: W])
	 wire [31:0] sipo_a_out; // SIPO to skew, 4 x 8 bits
	 wire [31:0] skew_a_out; // Skew to MAC array, 4 x 8 bits
	 wire [31:0] sipo_b_out;
	 wire [31:0] skew_b_out;

	 wire [79:0] array_col_sums; // MAC array to post processor, 4 x 20 bits
	 wire [31:0] quantized_cols; // Post processor to PISO, 4 x 8 bits

    main_control_fsm fsm (
        .clk(clk), .rst_n(rst_n), .start(start),
        .sipo_shift_en(sipo_shift_en), .pe_accum_en(pe_accum_en), .pe_drain_en(pe_drain_en),
        .piso_load(piso_load), .piso_shift_en(piso_shift_en), .busy(busy), .out_valid(out_valid)
    );

    serial_in_parallel_out sipo_a (
        .clk(clk), .rst_n(rst_n), 
        .shift_en(sipo_shift_en), .compute_en(pe_accum_en),
        .serial_in(data_in_a), 
        .parallel_out_0(sipo_a_out[7:0]),   .parallel_out_1(sipo_a_out[15:8]),
		  .parallel_out_2(sipo_a_out[23:16]), .parallel_out_3(sipo_a_out[31:24])
    );

    serial_in_parallel_out sipo_b (
        .clk(clk), .rst_n(rst_n), 
        .shift_en(sipo_shift_en), .compute_en(pe_accum_en),
        .serial_in(data_in_b), 
        .parallel_out_0(sipo_b_out[7:0]),   .parallel_out_1(sipo_b_out[15:8]),
		  .parallel_out_2(sipo_b_out[23:16]), .parallel_out_3(sipo_b_out[31:24])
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
                .raw_sum_in(array_col_sums[i*20 +: 20]),
                .bias_val(bias_val),
                .shift_scale(shift_scale),
                .quantized_out(quantized_cols[i*8 +: 8])
            );
        end
    endgenerate

    parallel_in_serial_out piso (
        .clk(clk), .rst_n(rst_n), .load_en(piso_load), .shift_en(piso_shift_en),
        .parallel_in_0(quantized_cols[7:0]),   .parallel_in_1(quantized_cols[15:8]),
        .parallel_in_2(quantized_cols[23:16]), .parallel_in_3(quantized_cols[31:24]),
        .serial_out(data_out_c)
    );

endmodule