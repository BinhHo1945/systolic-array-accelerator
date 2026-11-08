`timescale 1ns/1ps
module tb_serial_in_parallel_out;
 reg clk=0,rst_n=0,shift_en=0,compute_en=0;reg signed[7:0]serial_in=0;wire signed[7:0]o0,o1,o2,o3;integer i;
 serial_in_parallel_out #(.STREAM_KIND(0)) dut(clk,rst_n,shift_en,compute_en,serial_in,o0,o1,o2,o3);always #5 clk=~clk;
 initial begin
   #2 rst_n=1;shift_en=1;
   for(i=0;i<16;i=i+1)begin @(negedge clk);serial_in=i+1;@(posedge clk);end
   shift_en=0;compute_en=1;#1;if(o0!==1||o1!==0||o2!==0||o3!==0)$fatal(1,"FAIL tb_serial_in_parallel_out first wave");
   @(posedge clk);#1;if(o0!==2||o1!==5)$fatal(1,"FAIL tb_serial_in_parallel_out second wave");
   $display("PASS tb_serial_in_parallel_out");$finish;
 end
endmodule
