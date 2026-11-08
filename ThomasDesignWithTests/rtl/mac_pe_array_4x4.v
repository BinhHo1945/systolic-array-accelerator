// Verilog-2001 flattened-port 4x4 systolic MAC array.
module mac_pe_array_4x4 (
    input wire clk, rst_n, accum_en, drain_en,
    input wire signed [7:0] a_in_0, a_in_1, a_in_2, a_in_3,
    input wire signed [7:0] b_in_0, b_in_1, b_in_2, b_in_3,
    output wire signed [19:0] sum_out_0, sum_out_1, sum_out_2, sum_out_3
);
    wire signed [7:0] a00,a01,a02,a03,a10,a11,a12,a13,a20,a21,a22,a23,a30,a31,a32,a33;
    wire signed [7:0] b00,b01,b02,b03,b10,b11,b12,b13,b20,b21,b22,b23,b30,b31,b32,b33;
    wire signed [19:0] s00,s01,s02,s03,s10,s11,s12,s13,s20,s21,s22,s23,s30,s31,s32,s33;

    processing_element pe00(clk,rst_n,accum_en,drain_en,a_in_0,b_in_0,20'sd0,s00,a00,b00);
    processing_element pe01(clk,rst_n,accum_en,drain_en,a00,b_in_1,20'sd0,s01,a01,b01);
    processing_element pe02(clk,rst_n,accum_en,drain_en,a01,b_in_2,20'sd0,s02,a02,b02);
    processing_element pe03(clk,rst_n,accum_en,drain_en,a02,b_in_3,20'sd0,s03,a03,b03);
    processing_element pe10(clk,rst_n,accum_en,drain_en,a_in_1,b00,s00,s10,a10,b10);
    processing_element pe11(clk,rst_n,accum_en,drain_en,a10,b01,s01,s11,a11,b11);
    processing_element pe12(clk,rst_n,accum_en,drain_en,a11,b02,s02,s12,a12,b12);
    processing_element pe13(clk,rst_n,accum_en,drain_en,a12,b03,s03,s13,a13,b13);
    processing_element pe20(clk,rst_n,accum_en,drain_en,a_in_2,b10,s10,s20,a20,b20);
    processing_element pe21(clk,rst_n,accum_en,drain_en,a20,b11,s11,s21,a21,b21);
    processing_element pe22(clk,rst_n,accum_en,drain_en,a21,b12,s12,s22,a22,b22);
    processing_element pe23(clk,rst_n,accum_en,drain_en,a22,b13,s13,s23,a23,b23);
    processing_element pe30(clk,rst_n,accum_en,drain_en,a_in_3,b20,s20,s30,a30,b30);
    processing_element pe31(clk,rst_n,accum_en,drain_en,a30,b21,s21,s31,a31,b31);
    processing_element pe32(clk,rst_n,accum_en,drain_en,a31,b22,s22,s32,a32,b32);
    processing_element pe33(clk,rst_n,accum_en,drain_en,a32,b23,s23,s33,a33,b33);

    assign sum_out_0 = s30;
    assign sum_out_1 = s31;
    assign sum_out_2 = s32;
    assign sum_out_3 = s33;
endmodule
