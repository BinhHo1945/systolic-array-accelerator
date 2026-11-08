`timescale 1ns/1ps
module tb_main_control_fsm;
 reg clk=0,rst_n=0,start=0;wire load,accum,drain,piso_load,piso_shift,busy,valid;integer i;
 main_control_fsm dut(clk,rst_n,start,load,accum,drain,piso_load,piso_shift,busy,valid);always #5 clk=~clk;
 initial begin
   #2 rst_n=1;start=1;@(posedge clk);#1;start=0;
   // LOAD is visible immediately after the start edge, then for 15 more edges.
   if(!load||!busy)$fatal(1,"FAIL tb_main_control_fsm load start");
   for(i=0;i<15;i=i+1)begin @(posedge clk);#1;if(!load||!busy)$fatal(1,"FAIL tb_main_control_fsm load");end
   // The sixteenth load edge changes state to COMPUTE.
   @(posedge clk);#1;if(!accum||!busy)$fatal(1,"FAIL tb_main_control_fsm compute start");
   for(i=0;i<9;i=i+1)begin @(posedge clk);#1;if(!accum||!busy)$fatal(1,"FAIL tb_main_control_fsm compute");end
   // The tenth compute edge changes state to DRAIN.
   @(posedge clk);#1;if(!valid||!piso_shift||!drain)$fatal(1,"FAIL tb_main_control_fsm drain start");
   for(i=1;i<16;i=i+1)begin @(posedge clk);#1;if(!valid||!piso_shift)$fatal(1,"FAIL tb_main_control_fsm drain");if(((i%4)==0)!==drain)$fatal(1,"FAIL tb_main_control_fsm drain pulse");end
   @(posedge clk);#1;if(busy)$fatal(1,"FAIL tb_main_control_fsm idle");$display("PASS tb_main_control_fsm");$finish;
 end
endmodule
