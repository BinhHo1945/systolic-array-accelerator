`timescale 1ns/1ps
module tb_post_processor;
 reg signed[19:0] raw=0,bias=0;reg signed[1:0]shift=0;wire signed[7:0]q;
 post_processor dut(raw,bias,shift,q);
 initial begin raw=20'sd100;bias=20'sd20;shift=1;#1;if(q!==60)$fatal(1,"FAIL tb_post_processor scale");raw=-20;bias=0;shift=0;#1;if(q!==0)$fatal(1,"FAIL tb_post_processor relu");raw=200;bias=0;#1;if(q!==127)$fatal(1,"FAIL tb_post_processor clamp");$display("PASS tb_post_processor");$finish;end
endmodule
