`timescale 1ns/1ps
module tb_shift_register;
 reg clk=0,rst_n=0;reg signed[7:0] in=0;wire signed[7:0] out;
 shift_register #(.DEPTH(3)) dut(clk,rst_n,in,out); always #5 clk=~clk;
 initial begin #2 rst_n=1;in=7;@(posedge clk);in=-3;@(posedge clk);in=12;@(posedge clk);#1;if(out!==7)$fatal(1,"FAIL tb_shift_register");$display("PASS tb_shift_register");$finish;end
endmodule
