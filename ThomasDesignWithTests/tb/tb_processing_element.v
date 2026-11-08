`timescale 1ns/1ps
module tb_processing_element;
 reg clk=0,rst_n=0,accum_en=0,drain_en=0; reg signed [7:0] a_in=0,b_in=0; reg signed [19:0] sum_in=0;
 wire signed [19:0] sum_out; wire signed [7:0] a_out,b_out;
 processing_element dut(clk,rst_n,accum_en,drain_en,a_in,b_in,sum_in,sum_out,a_out,b_out);
 always #5 clk=~clk;
 initial begin
   #2 rst_n=1; a_in=3;b_in=-2;accum_en=1; @(posedge clk); #1;
   if(sum_out!==-6 || a_out!==3 || b_out!==-2) $fatal(1,"FAIL tb_processing_element");
   accum_en=0;drain_en=1;sum_in=20'sd19;@(posedge clk);#1;if(sum_out!==19)$fatal(1,"FAIL tb_processing_element drain");
   $display("PASS tb_processing_element");$finish;
 end
endmodule
