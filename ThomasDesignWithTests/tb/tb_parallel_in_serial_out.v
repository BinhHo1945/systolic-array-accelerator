`timescale 1ns/1ps
module tb_parallel_in_serial_out;
 reg clk=0,rst_n=0,shift_en=0,load_en=0;reg signed[7:0]p0=0,p1=0,p2=0,p3=0;wire signed[7:0] serial_out;
 parallel_in_serial_out dut(clk,rst_n,shift_en,load_en,p0,p1,p2,p3,serial_out);always #5 clk=~clk;
 initial begin #2 rst_n=1;p0=1;p1=2;p2=3;p3=4;load_en=1;@(posedge clk);#1;if(serial_out!==1)$fatal(1,"FAIL tb_parallel_in_serial_out load");load_en=0;shift_en=1;@(posedge clk);#1;if(serial_out!==2)$fatal(1,"FAIL tb_parallel_in_serial_out shift");$display("PASS tb_parallel_in_serial_out");$finish;end
endmodule
