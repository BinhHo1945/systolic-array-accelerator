// Purpose:
//   Verify the post_processor: biased = raw + bias (20-bit, wraps), ReLU, arithmetic
//   right shift by shift_scale, clamp to 127. The block is purely combinational.
//
// What this testbench checks:
//   TEST 1: Pass-through, bias add and ReLU around zero
//   TEST 2: Right shift by 1, 2, 3 (floor, no rounding in this RTL)
//   TEST 3: Clamp to 127 (with and without shift)
//   TEST 4: Largest and smallest bias with raw = 0
//   TEST 5: raw + bias that overflows 20 bits wraps around (RTL behaviour, see Notes)
//   TEST 6: All shift values 0..3 (shift_scale is 2 bits), plus a swept comparison
//           against the reference function
//
// Clock:
//   None (combinational). STEP = 10 ns is the settle time after every input change.
//
// Notes:
//   - Needs post_processor.v in the compile list.
//   - shift_scale is only 2 bits wide, so the largest shift is 3. A shift amount is always
//     treated as unsigned in Verilog, so 2'b10 = 2 and 2'b11 = 3 although the port is signed.
//   - There is no rounding: the shift is a floor, e.g. 100 >> 3 = 12 (not 13).
//   - The biased sum is only 20 bits wide. When raw + bias overflows, the sum wraps. A positive
//     overflow becomes negative and ReLU gives 0, a negative overflow becomes a large positive
//     value and the result clamps to 127. TEST 5 pins this behaviour down.
//   - pp_ref is the reference model; literal expected values are used in the directed cases.
`timescale 1ns / 1ps
module post_processor_tb;
`define STEP 10

  // Declare inputs
  reg signed [19:0] raw_sum_in;
  reg signed [19:0] bias_val;
  reg        [1:0]  shift_scale;

  // Declare outputs
  wire signed [7:0] quantized_out;

  // Variables for loop and error counting
  integer i;
  integer k;
  integer s;
  integer errors;

  // Instantiate DUT (Design under Test)
  post_processor dut (
    .raw_sum_in    (raw_sum_in),
    .bias_val      (bias_val),
    .shift_scale   (shift_scale),
    .quantized_out (quantized_out)
  );

  // Watchdog: stop the simulation if it never finishes
  initial begin
    #(`STEP*400000);
    $display("TIMEOUT: testbench did not finish");
    $finish;
  end

  // Reference model
  // pp_ref: expected output, computed in 20-bit signed arithmetic like the hardware
  function [7:0] pp_ref;
    input [19:0] raw;
    input [19:0] bias;
    input [1:0]  ss;
    reg signed [19:0] b;
    reg signed [19:0] sc;
    begin
      b = raw + bias;
      if (b[19]) b = 20'sd0;
      sc = b >>> ss;
      if (sc > 127) pp_ref = 8'd127;
      else          pp_ref = sc[7:0];
    end
  endfunction

  // Checkers
  // One directed case: apply the inputs, wait for settling, compare with the literal value
  task pp_case;
    input signed [19:0] raw;
    input signed [19:0] bias;
    input [1:0]         ss;
    input [7:0]         exp;
    input [8*20-1:0]    name;
    begin
      raw_sum_in  = raw;
      bias_val    = bias;
      shift_scale = ss;
      #(`STEP);
      if (quantized_out !== exp) begin
        $display("  FAIL: %0s out = %0d, expected %0d (raw=%0d bias=%0d shift=%0d)", name,
                 quantized_out, $signed(exp), raw, bias, ss);
        errors = errors + 1;
      end
    end
  endtask

  // One swept case: expected value comes from pp_ref
  task pp_ref_case;
    input signed [19:0] raw;
    input signed [19:0] bias;
    input [1:0]         ss;
    begin
      raw_sum_in  = raw;
      bias_val    = bias;
      shift_scale = ss;
      #(`STEP);
      if (quantized_out !== pp_ref(raw, bias, ss)) begin
        $display("  FAIL: sweep out = %0d, expected %0d (raw=%0d bias=%0d shift=%0d)",
                 quantized_out, $signed(pp_ref(raw, bias, ss)), raw, bias, ss);
        errors = errors + 1;
      end
    end
  endtask

  initial begin
    errors = 0;

    // Initialize inputs
    raw_sum_in  = 20'sd0;
    bias_val    = 20'sd0;
    shift_scale = 2'd0;
    #(`STEP);

    // TEST 1: Pass-through, bias, ReLU around zero
    // Without shift and bias small non-negative sums pass unchanged. Anything negative
    // after the bias add becomes 0, including the exact boundary biased = -1.
    $display("TEST 1: Pass-through, bias and ReLU");
    // raw      bias     shift expected  name
    pp_case( 20'sd0,    20'sd0,    2'd0, 8'd0,   "0 + 0");
    pp_case( 20'sd5,    20'sd0,    2'd0, 8'd5,   "5 + 0");
    pp_case( 20'sd100,  20'sd0,    2'd0, 8'd100, "100 + 0");
    pp_case( 20'sd100,  20'sd27,   2'd0, 8'd127, "100 + 27");
    pp_case( 20'sd0,    20'sd1,    2'd0, 8'd1,   "0 + 1");
    pp_case( 20'sd3,   -20'sd2,    2'd0, 8'd1,   "3 - 2");
    pp_case( 20'sd10,  -20'sd10,   2'd0, 8'd0,   "10 - 10");
    pp_case( 20'sd10,  -20'sd11,   2'd0, 8'd0,   "10 - 11 (ReLU)");
    pp_case(-20'sd1,    20'sd0,    2'd0, 8'd0,   "-1 + 0 (ReLU)");
    pp_case(-20'sd5,    20'sd5,    2'd0, 8'd0,   "-5 + 5");
    pp_case(-20'sd6,    20'sd5,    2'd0, 8'd0,   "-6 + 5 (ReLU)");
    pp_case(-20'sd5,    20'sd8,    2'd0, 8'd3,   "-5 + 8");
    pp_case(-20'sd1000, 20'sd0,    2'd0, 8'd0,   "-1000 + 0");
    pp_case( 20'sd0,    20'sd3,    2'd0, 8'd3,   "bias +3");
    pp_case( 20'sd2,   -20'sd5,    2'd0, 8'd0,   "bias -5 (ReLU)");

    // TEST 2: Right shift by 1, 2, 3
    // Floor division by 2, 4 and 8. There is no rounding: 100 >> 3 is 12.
    $display("TEST 2: Right shift by 1, 2, 3");
    // raw      bias   shift expected  name
    pp_case(20'sd100,  20'sd0, 2'd1, 8'd50,  "100 >> 1");
    pp_case(20'sd100,  20'sd0, 2'd2, 8'd25,  "100 >> 2");
    pp_case(20'sd100,  20'sd0, 2'd3, 8'd12,  "100 >> 3");
    pp_case(20'sd7,    20'sd0, 2'd1, 8'd3,   "7 >> 1");
    pp_case(20'sd7,    20'sd0, 2'd2, 8'd1,   "7 >> 2");
    pp_case(20'sd7,    20'sd0, 2'd3, 8'd0,   "7 >> 3");
    pp_case(20'sd8,    20'sd0, 2'd3, 8'd1,   "8 >> 3");
    pp_case(20'sd255,  20'sd0, 2'd1, 8'd127, "255 >> 1");
    pp_case(20'sd255,  20'sd0, 2'd2, 8'd63,  "255 >> 2");
    pp_case(20'sd255,  20'sd0, 2'd3, 8'd31,  "255 >> 3");
    pp_case(20'sd96,   20'sd4, 2'd2, 8'd25,  "(96+4) >> 2");
    pp_case(-20'sd50,  20'sd0, 2'd1, 8'd0,   "-50 >> 1 (ReLU)");
    pp_case(-20'sd20,  20'sd60, 2'd3, 8'd5,  "(-20+60) >> 3");

    // TEST 3: Clamp to 127
    // 127 is the largest value that passes; 128 and above clamp. With a shift the clamp
    // applies after the shift: 254 >> 1 = 127 still passes, 256 >> 1 = 128 clamps.
    $display("TEST 3: Clamp to 127");
    // raw        bias   shift expected  name
    pp_case(20'sd126,    20'sd0, 2'd0, 8'd126, "126");
    pp_case(20'sd127,    20'sd0, 2'd0, 8'd127, "127");
    pp_case(20'sd128,    20'sd0, 2'd0, 8'd127, "128 clamp");
    pp_case(20'sd1000,   20'sd0, 2'd0, 8'd127, "1000 clamp");
    pp_case(20'sd524287, 20'sd0, 2'd0, 8'd127, "max clamp");
    pp_case(20'sd252,    20'sd0, 2'd1, 8'd126, "252 >> 1");
    pp_case(20'sd254,    20'sd0, 2'd1, 8'd127, "254 >> 1");
    pp_case(20'sd256,    20'sd0, 2'd1, 8'd127, "256 >> 1 clamp");
    pp_case(20'sd507,    20'sd0, 2'd2, 8'd126, "507 >> 2");
    pp_case(20'sd508,    20'sd0, 2'd2, 8'd127, "508 >> 2");
    pp_case(20'sd512,    20'sd0, 2'd2, 8'd127, "512 >> 2 clamp");
    pp_case(20'sd1015,   20'sd0, 2'd3, 8'd126, "1015 >> 3");
    pp_case(20'sd1016,   20'sd0, 2'd3, 8'd127, "1016 >> 3");
    pp_case(20'sd1024,   20'sd0, 2'd3, 8'd127, "1024 >> 3 clamp");
    pp_case(20'sd100,    20'sd100, 2'd0, 8'd127, "100+100 clamp");

    // TEST 4: Largest and smallest bias with raw = 0
    // Largest bias (+524287) clamps to 127; smallest bias (-524288) gives 0 after ReLU.
    $display("TEST 4: Largest and smallest bias with raw = 0");
    // raw     bias                 shift expected  name
    pp_case(20'sd0, 20'sd524287,  2'd0, 8'd127, "max bias");
    pp_case(20'sd0, -20'sd524288, 2'd0, 8'd0,   "min bias");
    pp_case(20'sd0, 20'sd524287,  2'd3, 8'd127, "max bias >> 3");
    pp_case(20'sd0, -20'sd524288, 2'd3, 8'd0,   "min bias >> 3");

    // TEST 5: 20-bit overflow of raw + bias
    // The biased sum is 20 bits wide and wraps. Positive overflow turns negative and ReLU
    // gives 0; negative overflow turns positive and the output clamps to 127. The last
    // two cases are the closest sums that do NOT overflow.
    $display("TEST 5: raw + bias overflows 20 bits (wrap-around)");
    // raw          bias           shift expected  name
    pp_case( 20'sd524287,  20'sd1,       2'd0, 8'd0,   "max + 1 wraps neg");
    pp_case( 20'sd524287,  20'sd524287,  2'd0, 8'd0,   "max + max wraps neg");
    pp_case( 20'sd262144,  20'sd262144,  2'd0, 8'd0,   "2^18 + 2^18 wraps");
    pp_case( 20'sd524287,  20'sd1,       2'd3, 8'd0,   "max + 1 >> 3");
    pp_case(-20'sd524288, -20'sd1,       2'd0, 8'd127, "min - 1 wraps pos");
    pp_case(-20'sd524288, -20'sd524288,  2'd0, 8'd0,   "min + min = 0");
    pp_case( 20'sd524286,  20'sd1,       2'd0, 8'd127, "max-1 + 1 no wrap");
    pp_case(-20'sd524288,  20'sd524287,  2'd0, 8'd0,   "min + max = -1");

    // TEST 6: All shift values
    // shift_scale has two bits: 0..3. raw = 524287 clamps for every shift, and a sweep
    // of raw, bias and shift is compared against the reference function.
    $display("TEST 6: All shift values 0..3 and sweep");
    for (s = 0; s < 4; s = s + 1)
      pp_case(20'sd524287, 20'sd0, s[1:0], 8'd127, "max raw all shifts");
    for (s = 0; s < 4; s = s + 1)
      pp_case(20'sd0, 20'sd0, s[1:0], 8'd0, "zero all shifts");
    for (i = -40; i < 1100; i = i + 1)
      for (k = 0; k < 3; k = k + 1)
        for (s = 0; s < 4; s = s + 1) begin
          if (k == 0) pp_ref_case(i, 20'sd0,  s[1:0]);
          if (k == 1) pp_ref_case(i, -20'sd3, s[1:0]);
          if (k == 2) pp_ref_case(i, 20'sd5,  s[1:0]);
        end

    #(`STEP);

    // Report result
    if (errors == 0)
      $display("ALL TESTS PASSED");
    else
      $display("TEST FINISHED WITH %0d ERRORS", errors);

    // End the simulation
    $finish;
  end

endmodule
