`timescale 1ns/1ps
module tb_systolic_tensor_core_top;
 reg clk=0,rst_n=0,start=0; reg signed[7:0]data_in_a=0,data_in_b=0; reg signed[1:0]shift_scale=0;reg signed[19:0]bias_val=0;
 wire signed[7:0]data_out_c;wire busy,out_valid;
 reg signed[7:0]matrix_a[0:15],matrix_b[0:15],expected_output[0:15],observed_output[0:15];
 integer i,index,errors,case_count;
 systolic_tensor_core_top dut(clk,rst_n,start,data_in_a,data_in_b,shift_scale,bias_val,data_out_c,busy,out_valid);
 always #5 clk=~clk;

 task run_case;
   input [8*32-1:0] case_label;
   begin
     case_count=case_count+1; errors=0; rst_n=0;start=0;data_in_a=0;data_in_b=0;
     repeat(2)@(posedge clk); @(negedge clk);rst_n=1;start=1;@(posedge clk);
     // The first LOAD edge follows this negedge, so present word zero now.
     @(negedge clk);start=0;data_in_a=matrix_a[0];data_in_b=matrix_b[0];
     for(i=0;i<16;i=i+1) begin
       if(i!=0) begin @(negedge clk);data_in_a=matrix_a[i];data_in_b=matrix_b[i];end
       @(posedge clk);
     end
     @(negedge clk);data_in_a=0;data_in_b=0;
     repeat(10)@(posedge clk);
     for(i=0;i<16;i=i+1) begin
       @(posedge clk);#1; index=(3-(i/4))*4+(i%4);observed_output[index]=data_out_c;
       if(data_out_c!==expected_output[index]) begin errors=errors+1;$display("FAIL %0s word %0d: got %0d expected %0d",case_label,index,data_out_c,expected_output[index]);end
       // The FSM returns to IDLE just after the final drain edge, although
       // that edge still contains the final valid serialized word.
       if((i<15)&&!out_valid) begin errors=errors+1;$display("FAIL %0s: out_valid low",case_label);end
     end
     if(errors!=0)$fatal(1,"FAIL tb_systolic_tensor_core_top %0s",case_label);
     $display("Case %0d (%0s) passed",case_count,case_label);
   end
 endtask

 initial begin
   case_count=0;
   for(i=0;i<16;i=i+1)begin matrix_a[i]=1;matrix_b[i]=1;expected_output[i]=4;end
   bias_val=0;shift_scale=0;run_case("all_ones");
   matrix_a[0]=1;matrix_a[1]=2;matrix_a[2]=3;matrix_a[3]=4;matrix_a[4]=5;matrix_a[5]=6;matrix_a[6]=7;matrix_a[7]=8;
   matrix_a[8]=9;matrix_a[9]=10;matrix_a[10]=11;matrix_a[11]=12;matrix_a[12]=13;matrix_a[13]=14;matrix_a[14]=15;matrix_a[15]=1;
   for(i=0;i<16;i=i+1)matrix_b[i]=matrix_a[i];
   expected_output[0]=90;expected_output[1]=100;expected_output[2]=110;expected_output[3]=60;
   expected_output[4]=127;expected_output[5]=127;expected_output[6]=127;expected_output[7]=127;
   expected_output[8]=127;expected_output[9]=127;expected_output[10]=127;expected_output[11]=127;
   expected_output[12]=127;expected_output[13]=127;expected_output[14]=127;expected_output[15]=127;
   bias_val=0;shift_scale=0;run_case("one_through_fifteen_repeat");
`include "tb/top_random_cases.vh"
   $display("PASS tb_systolic_tensor_core_top: %0d cases verified",case_count);$finish;
 end
endmodule
