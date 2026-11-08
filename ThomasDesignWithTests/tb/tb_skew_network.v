`timescale 1ns/1ps
module tb_skew_network;
 reg clk=0,rst_n=0;reg signed[7:0] i0=0,i1=0,i2=0,i3=0;wire signed[7:0]o0,o1,o2,o3;
 skew_network dut(clk,rst_n,i0,i1,i2,i3,o0,o1,o2,o3);always #5 clk=~clk;
 initial begin #2 rst_n=1;i0=1;i1=2;i2=3;i3=4;@(posedge clk);#1;if(o0!==1||o1!==2||o2!==0||o3!==0)$fatal(1,"FAIL tb_skew_network");repeat(2)@(posedge clk);#1;if(o2!==3||o3!==4)$fatal(1,"FAIL tb_skew_network delays");$display("PASS tb_skew_network");$finish;end
endmodule
