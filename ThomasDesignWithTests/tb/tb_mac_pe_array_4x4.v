`timescale 1ns/1ps
module tb_mac_pe_array_4x4;
 reg clk=0,rst_n=0,accum_en=0,drain_en=0;reg signed[7:0]a0=0,a1=0,a2=0,a3=0,b0=0,b1=0,b2=0,b3=0;
 wire signed[19:0]s0,s1,s2,s3;integer t;
 mac_pe_array_4x4 dut(clk,rst_n,accum_en,drain_en,a0,a1,a2,a3,b0,b1,b2,b3,s0,s1,s2,s3);always #5 clk=~clk;
 task drive_wave; input integer cycle; begin
   a0=((cycle>=0)&&(cycle<4));a1=((cycle>=1)&&(cycle<5));a2=((cycle>=2)&&(cycle<6));a3=((cycle>=3)&&(cycle<7));
   b0=((cycle>=0)&&(cycle<4));b1=((cycle>=1)&&(cycle<5));b2=((cycle>=2)&&(cycle<6));b3=((cycle>=3)&&(cycle<7));
 end endtask
 initial begin
  #2 rst_n=1;accum_en=1;
  for(t=0;t<10;t=t+1)begin @(negedge clk);drive_wave(t);@(posedge clk);end
  #1;if(s0!==4||s1!==4||s2!==4||s3!==4)$fatal(1,"FAIL tb_mac_pe_array_4x4 sums");
  accum_en=0;drain_en=1;@(posedge clk);#1;if(s0!==4||s1!==4||s2!==4||s3!==4)$fatal(1,"FAIL tb_mac_pe_array_4x4 drain");
  $display("PASS tb_mac_pe_array_4x4");$finish;
 end
endmodule
