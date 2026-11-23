// 4x4 signed matrix multiplier. A and B are both supplied row-major during
// LOAD.  The internal SIPO blocks create the properly skewed compute wave.
module systolic_tensor_core_top (
    input wire clk, rst_n, start,
    input wire signed [7:0] data_in_a, data_in_b,
    input wire signed [1:0] shift_scale,
    input wire signed [19:0] bias_val,
    output wire signed [7:0] data_out_c,
    output wire busy, out_valid
);
    wire sipo_shift_en, pe_accum_en, pe_drain_en, piso_load, piso_shift_en;
    wire signed [7:0] a0,a1,a2,a3,b0,b1,b2,b3;
    wire signed [19:0] sum0,sum1,sum2,sum3;
    wire signed [7:0] quant0,quant1,quant2,quant3;

    main_control_fsm fsm(clk,rst_n,start,sipo_shift_en,pe_accum_en,pe_drain_en,
                         piso_load,piso_shift_en,busy,out_valid);
    serial_in_parallel_out #(.STREAM_KIND(0)) a_loader
        (clk,rst_n,sipo_shift_en,pe_accum_en,data_in_a,a0,a1,a2,a3);
    serial_in_parallel_out #(.STREAM_KIND(1)) b_loader
        (clk,rst_n,sipo_shift_en,pe_accum_en,data_in_b,b0,b1,b2,b3);
    mac_pe_array_4x4 array
        (clk,rst_n,pe_accum_en,pe_drain_en,a0,a1,a2,a3,b0,b1,b2,b3,sum0,sum1,sum2,sum3);
    post_processor pp0(sum0,bias_val,shift_scale,quant0);
    post_processor pp1(sum1,bias_val,shift_scale,quant1);
    post_processor pp2(sum2,bias_val,shift_scale,quant2);
    post_processor pp3(sum3,bias_val,shift_scale,quant3);
    parallel_in_serial_out piso
        (clk,rst_n,piso_shift_en,piso_load,quant0,quant1,quant2,quant3,data_out_c);
endmodule
