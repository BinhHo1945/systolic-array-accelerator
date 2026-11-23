// Purpose:
//   Verify the processing_element (PE): multiply-accumulate with a 20-bit signed
//   sum, drain input with priority, and registered forwarding of a and b.
//
// What this testbench checks:
//   TEST 1: Reset clears sum_out, a_out and b_out
//   TEST 2: Accumulate chain 2*3, 4*5, 1*1 = 6, 26, 27 and hold when accum_en is low
//           (the sum AND the a_out/b_out forwarding registers hold)
//   TEST 3: Single products incl. negatives, zero and the 8-bit extremes
//   TEST 4: Drain copies sum_in, accumulate wins over drain (as in the RTL if/else
//           priority), accumulation then continues from the drained value
//   TEST 5: 32 products of 16384 wrap around the 20-bit sum (no saturation)
//   TEST 6: Asynchronous reset clears the sum in the middle of accumulation
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs processing_element.v in the compile list.
//   - ThomasDesign: a_out and b_out follow a_in and b_in one clock later ONLY when
//     accum_en is high. They hold their value when accum_en is low (idle or drain).
//   - ThomasDesign: accum_en has priority over drain_en. The FSM never raises both.
//   - Inputs are driven at negedge clk, outputs are sampled at the next negedge clk.
`timescale 1ns / 1ps
module processing_element_tb;
`define STEP 20

  // Declare inputs
  reg                clk;
  reg                rst_n;           // active-low asynchronous reset
  reg                accum_en;
  reg                drain_en;
  reg  signed [7:0]  a_in;
  reg  signed [7:0]  b_in;
  reg  signed [19:0] sum_in;

  // Declare outputs
  wire signed [19:0] sum_out;
  wire signed [7:0]  a_out;
  wire signed [7:0]  b_out;

  // Variables for loop and error counting
  integer i;
  integer errors;
  reg [19:0] e20;

  // Instantiate DUT (Design under Test)
  processing_element dut (
    .clk      (clk),
    .rst_n    (rst_n),
    .accum_en (accum_en),
    .drain_en (drain_en),
    .a_in     (a_in),
    .b_in     (b_in),
    .sum_in   (sum_in),
    .sum_out  (sum_out),
    .a_out    (a_out),
    .b_out    (b_out)
  );

  // Clock Generation (period 20ns)
  always begin
    clk = 0;
    #(`STEP/2);
    clk = 1;
    #(`STEP/2);
  end

  // Watchdog: stop the simulation if it never finishes
  initial begin
    #(`STEP*400000);
    $display("TIMEOUT: testbench did not finish");
    $finish;
  end

  // Loading and running
  // Reset for two clock cycles; returns at a negedge. All inputs go back to 0.
  task do_reset;
    begin
      rst_n    = 0;
      accum_en = 0;
      drain_en = 0;
      a_in     = 8'sd0;
      b_in     = 8'sd0;
      sum_in   = 20'sd0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
    end
  endtask

  // Apply one set of inputs for one clock
  task step;
    input signed [7:0]  a;
    input signed [7:0]  b;
    input               acc;
    input               drn;
    input signed [19:0] sin;
    begin
      a_in     = a;
      b_in     = b;
      accum_en = acc;
      drain_en = drn;
      sum_in   = sin;
      @(negedge clk);
    end
  endtask

  // Checkers
  task chk_sum;
    input [19:0]     exp;
    input [8*20-1:0] name;
    begin
      if (sum_out !== exp) begin
        $display("FAIL: %0s sum_out = %0d (%h), expected %0d (%h)", name, sum_out, sum_out,
                 $signed(exp), exp);
        errors = errors + 1;
      end
    end
  endtask

  // a_out and b_out must show the inputs of the previous clock
  task chk_fwd;
    input [7:0]      a;
    input [7:0]      b;
    input [8*20-1:0] name;
    begin
      if (a_out !== a || b_out !== b) begin
        $display("  FAIL: %0s a_out = %h, b_out = %h, expected %h %h", name, a_out, b_out, a, b);
        errors = errors + 1;
      end
    end
  endtask

  // One product from reset: sum_out = a*b, forwarding shows a and b
  task pe_case;
    input signed [7:0] a;
    input signed [7:0] b;
    input [19:0]       exp;
    input [8*20-1:0]   name;
    begin
      do_reset;
      step(a, b, 1'b1, 1'b0, 20'sd0);
      if (sum_out !== exp) begin
        $display("  FAIL: %0s sum_out = %0d, expected %0d (a=%0d b=%0d)", name, sum_out,
                 $signed(exp), a, b);
        errors = errors + 1;
      end
      chk_fwd(a, b, name);
    end
  endtask

  initial begin
    errors = 0;

    // Initialize inputs
    rst_n    = 0;
    accum_en = 0;
    drain_en = 0;
    a_in     = 8'sd0;
    b_in     = 8'sd0;
    sum_in   = 20'sd0;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // All three registers are 0 after power-up reset and after a reset that follows
    // non-zero values.
    $display("TEST 1: Reset");
    chk_sum(20'd0, "RESET sum");
    chk_fwd(8'h00, 8'h00, "RESET fwd");
    rst_n = 1;
    step(8'sd7, 8'sd9, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd63, "RESET pre");
    do_reset;
    chk_sum(20'd0, "RESET after run");
    chk_fwd(8'h00, 8'h00, "RESET after fwd");

    // TEST 2: Accumulate chain
    // 2*3 = 6, +4*5 = 26, +1*1 = 27. With accum_en low the sum must hold (the product
    // inputs are non-zero) and a_out/b_out must hold the last accumulated inputs (1, 1).
    $display("TEST 2: Accumulate chain 6, 26, 27, then hold");
    do_reset;
    step(8'sd2, 8'sd3, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd6, "CHAIN 2*3");
    chk_fwd(8'd2, 8'd3, "CHAIN 2*3");
    step(8'sd4, 8'sd5, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd26, "CHAIN 4*5");
    chk_fwd(8'd4, 8'd5, "CHAIN 4*5");
    step(8'sd1, 8'sd1, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd27, "CHAIN 1*1");
    for (i = 0; i < 3; i = i + 1) begin
      step(8'sd9, 8'sd9, 1'b0, 1'b0, 20'sd0);
      chk_sum(20'd27, "CHAIN hold");
      chk_fwd(8'd1, 8'd1, "CHAIN hold fwd");
    end

    // TEST 3: Single products
    // (a) small values with every sign combination and zero
    // (b) 8-bit extremes: 127*127, -128*-128, -128*127, -128*-1
    $display("TEST 3: Single products");
    // a      b      expected product       name
    pe_case( 8'sd3,    8'sd4,    20'sd12,     "3*4");
    pe_case(-8'sd3,    8'sd4,   -20'sd12,     "-3*4");
    pe_case( 8'sd3,   -8'sd4,   -20'sd12,     "3*-4");
    pe_case(-8'sd3,   -8'sd4,    20'sd12,     "-3*-4");
    pe_case( 8'sd0,    8'sd55,   20'sd0,      "0*55");
    pe_case( 8'sd55,   8'sd0,    20'sd0,      "55*0");
    pe_case( 8'sd0,    8'sd0,    20'sd0,      "0*0");
    pe_case(-8'sd1,   -8'sd1,    20'sd1,      "-1*-1");
    pe_case( 8'sd127,  8'sd127,  20'sd16129,  "127*127");
    pe_case(-8'sd128, -8'sd128,  20'sd16384,  "-128*-128");
    pe_case(-8'sd128,  8'sd127, -20'sd16256,  "-128*127");
    pe_case( 8'sd127, -8'sd128, -20'sd16256,  "127*-128");
    pe_case(-8'sd128, -8'sd1,    20'sd128,    "-128*-1");
    pe_case( 8'sd1,   -8'sd128, -20'sd128,    "1*-128");
    pe_case(-8'sd1,    8'sd127, -20'sd127,    "-1*127");

    // TEST 4: Drain
    // drain_en loads sum_in into the sum when accum_en is low. accum_en wins over
    // drain_en, and sum_in only matters when drain_en is high and accum_en is low.
    $display("TEST 4: Drain");
    do_reset;
    step(8'sd2, 8'sd3, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd6, "DRAIN pre");
    // (a) drain replaces the sum (not added)
    step(8'sd5, 8'sd5, 1'b0, 1'b1, 20'sd1234);
    chk_sum(20'd1234, "DRAIN copy");
    // drain does not forward: a_out/b_out keep the last accumulated inputs (2, 3)
    chk_fwd(8'd2, 8'd3, "DRAIN copy fwd");
    // (b) drain and accumulate together: accumulate wins, 1234 + 7*7 = 1283 and
    //     sum_in (500) is ignored; forwarding shows 7, 7
    step(8'sd7, 8'sd7, 1'b1, 1'b1, 20'sd500);
    chk_sum(20'd1283, "ACCUM wins");
    chk_fwd(8'd7, 8'd7, "ACCUM wins fwd");
    // (c) accumulation continues: 1283 + 2*3 = 1289
    step(8'sd2, 8'sd3, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd1289, "DRAIN continue");
    // (d) negative drained value, then accumulate a negative product
    step(8'sd0, 8'sd0, 1'b0, 1'b1, -20'sd77);
    chk_sum(-20'sd77, "DRAIN negative");
    step(8'sd10, -8'sd3, 1'b1, 1'b0, 20'sd0);
    chk_sum(-20'sd107, "DRAIN neg accum");
    // (e) sum_in is ignored when drain_en is low (idle and accumulating)
    step(8'sd1, 8'sd1, 1'b0, 1'b0, 20'sd9999);
    chk_sum(-20'sd107, "DRAIN ignore idle");
    step(8'sd1, 8'sd1, 1'b1, 1'b0, 20'sd9999);
    chk_sum(-20'sd106, "DRAIN ignore acc");

    // TEST 5: Wrap-around
    // -128 * -128 = 16384 = 2^14, so the sum is n * 2^14. The 20-bit signed sum goes
    // negative at n = 32 (2^19) and is back to 0 at n = 64. No saturation.
    $display("TEST 5: 32 products of 16384 wrap around");
    do_reset;
    for (i = 1; i <= 64; i = i + 1) begin
      step(-8'sd128, -8'sd128, 1'b1, 1'b0, 20'sd0);
      e20 = i * 16384;
      chk_sum(e20, "WRAP loop");
      if (i == 31) chk_sum(20'h7C000, "WRAP 31");
      if (i == 32) begin
        chk_sum(20'h80000, "WRAP 32");
        if (!(sum_out < 0)) begin
          $display("  FAIL: WRAP 32 sum is not negative: %0d", sum_out);
          errors = errors + 1;
        end
      end
      if (i == 64) chk_sum(20'h00000, "WRAP 64");
    end

    // TEST 6: Asynchronous reset in the middle of accumulation
    // Reset is asserted 1 ns after a negedge, before the next clock edge, while
    // accum_en is still high.
    $display("TEST 6: Asynchronous reset during accumulation");
    do_reset;
    step(8'sd3, 8'sd3, 1'b1, 1'b0, 20'sd0);
    step(8'sd3, 8'sd3, 1'b1, 1'b0, 20'sd0);
    step(8'sd3, 8'sd3, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd27, "ASYNC pre");
    #1;
    rst_n = 0;
    #1;
    chk_sum(20'd0, "ASYNC no clock");
    chk_fwd(8'h00, 8'h00, "ASYNC no clock fwd");
    @(negedge clk);                    // held over a clock edge with accum_en high
    chk_sum(20'd0, "ASYNC held");
    rst_n = 1;
    // Accumulation restarts from zero
    step(8'sd5, 8'sd6, 1'b1, 1'b0, 20'sd0);
    chk_sum(20'd30, "ASYNC restart");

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
