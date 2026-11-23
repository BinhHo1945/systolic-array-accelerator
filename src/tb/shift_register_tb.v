// Purpose:
//   Verify the shift_register delay line by running two instances (DEPTH=1 and
//   DEPTH=3) side by side with the same input, and comparing both outputs
//   against a small reference model after every clock.
//
// What this testbench checks:
//   TEST 1: Reset clears the output of the DEPTH=1 and DEPTH=3 instances
//   TEST 2: DEPTH=1 and DEPTH=3 delay a known sequence by the right number of clocks
//   TEST 3: Extreme values 127, -128, -1, 0 keep their sign
//   TEST 4: Asynchronous reset clears the pipeline immediately (no clock edge needed)
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs shift_register.v in the compile list.
//   - Reference model m0/m1/m2 is a 3-stage pipeline: DEPTH=1 output = m0, DEPTH=3 output = m2.
//   - Inputs are driven at negedge clk, outputs are sampled at the next negedge clk.
`timescale 1ns / 1ps
module shift_register_tb;
`define STEP 20

  // Declare inputs
  reg               clk;
  reg               rst_n;           // active-low asynchronous reset
  reg signed [7:0]  din;

  // Declare outputs
  wire signed [7:0] out_d1;          // DEPTH=1 instance
  wire signed [7:0] out_d3;          // DEPTH=3 instance

  // Variables for loop and error counting
  integer i;
  integer errors;

  // Reference model of the pipeline (m0 = newest stage, m2 = oldest stage)
  reg [7:0] m0, m1, m2;

  // Instantiate DUT (Design under Test)
  shift_register #(
    .DEPTH (1)
  ) dut_d1 (
    .clk   (clk),
    .rst_n (rst_n),
    .in    (din),
    .out   (out_d1)
  );

  shift_register #(
    .DEPTH (3)
  ) dut_d3 (
    .clk   (clk),
    .rst_n (rst_n),
    .in    (din),
    .out   (out_d3)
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

  // Stimulus builders
  // seq_val: pseudo-random but fixed byte for step n (never repeats within 256 steps)
  function [7:0] seq_val;
    input integer n;
    begin
      seq_val = n * 29 + 5;
    end
  endfunction

  // Loading and running
  // Reset for two clock cycles; returns at a negedge. Also clears the model.
  task do_reset;
    begin
      rst_n = 0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
      m0 = 8'h00;
      m1 = 8'h00;
      m2 = 8'h00;
    end
  endtask

  // Checkers
  // Compare both outputs with the model. Called one clock after a push.
  task chk_outputs;
    input [8*20-1:0] name;
    begin
      if (out_d1 !== m0) begin
        $display("  FAIL: %0s DEPTH=1 out = %h, expected %h", name, out_d1, m0);
        errors = errors + 1;
      end
      if (out_d3 !== m2) begin
        $display("  FAIL: %0s DEPTH=3 out = %h, expected %h", name, out_d3, m2);
        errors = errors + 1;
      end
    end
  endtask

  // Both outputs must be zero
  task chk_zero;
    input [8*20-1:0] name;
    begin
      if (out_d1 !== 8'h00 || out_d3 !== 8'h00) begin
        $display("  FAIL: %0s out_d1 = %h, out_d3 = %h, expected 00", name, out_d1, out_d3);
        errors = errors + 1;
      end
    end
  endtask

  // Apply one input byte for one clock, update the model, then check both outputs.
  task push;
    input [7:0]      v;
    input [8*20-1:0] name;
    begin
      din = v;
      @(negedge clk);
      m2 = m1;
      m1 = m0;
      m0 = v;
      chk_outputs(name);
    end
  endtask

  // Push one value and also check that the sign of both outputs follows bit 7.
  // The DEPTH=3 output is checked against the value that is 3 pushes old.
  task push_sign;
    input [7:0]      v;
    input [8*20-1:0] name;
    begin
      push(v, name);
      if ((out_d1 < 0) !== m0[7]) begin
        $display("  FAIL: %0s DEPTH=1 sign wrong, out = %0d", name, out_d1);
        errors = errors + 1;
      end
      if ((out_d3 < 0) !== m2[7]) begin
        $display("  FAIL: %0s DEPTH=3 sign wrong, out = %0d", name, out_d3);
        errors = errors + 1;
      end
    end
  endtask

  initial begin
    errors = 0;
    m0 = 8'h00;
    m1 = 8'h00;
    m2 = 8'h00;

    // Initialize inputs
    rst_n = 0;
    din   = 8'h00;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // (a) power-up reset, (b) reset applied while the pipeline holds non-zero data.
    $display("TEST 1: Reset");
    chk_zero("RESET power-up");
    rst_n = 1;
    push(8'hA5, "FILL A5");
    push(8'h5A, "FILL 5A");
    push(8'hC3, "FILL C3");
    din = 8'hFF;                       // keep a non-zero input while reset is low
    do_reset;
    chk_zero("RESET with data");

    // TEST 2: Delay of DEPTH=1 and DEPTH=3
    // DEPTH=1 shows the input one clock later, DEPTH=3 shows it three clocks later.
    $display("TEST 2: Delay by 1 and 3 clocks");
    do_reset;
    push(8'h11, "SEQ 11");
    push(8'h22, "SEQ 22");
    push(8'h33, "SEQ 33");
    push(8'h44, "SEQ 44");
    // Literal cross-check of the model: now d1 = 44, d3 = 22
    if (out_d1 !== 8'h44 || out_d3 !== 8'h22) begin
      $display("FAIL: SEQ literal d1 = %h (exp 44), d3 = %h (exp 22)", out_d1, out_d3);
      errors = errors + 1;
    end
    do_reset;
    for (i = 0; i < 20; i = i + 1)
      push(seq_val(i), "SEQ loop");
    for (i = 0; i < 4; i = i + 1)
      push(8'h00, "SEQ flush");        // zeros push the last values out
    chk_zero("SEQ flushed");

    // TEST 3: Extreme values keep their sign
    // 127 (7F), -128 (80), -1 (FF), 0 (00) go through both instances.
    $display("TEST 3: Extreme values 127, -128, -1, 0");
    do_reset;
    for (i = 0; i < 3; i = i + 1) begin
      push_sign(8'h7F, "EXT 127");
      push_sign(8'h80, "EXT -128");
      push_sign(8'hFF, "EXT -1");
      push_sign(8'h00, "EXT 0");
    end
    for (i = 0; i < 3; i = i + 1)
      push_sign(8'h00, "EXT flush");
    chk_zero("EXT flushed");

    // TEST 4: Asynchronous reset
    // Reset is asserted 1 ns after a negedge, 9 ns before the next clock edge,
    // so the outputs can only clear through the asynchronous path.
    $display("TEST 4: Asynchronous reset");
    do_reset;
    push(8'hA5, "ASYNC A5");
    push(8'h5A, "ASYNC 5A");
    push(8'hC3, "ASYNC C3");
    #1;
    rst_n = 0;
    #1;
    chk_zero("ASYNC no clock");
    m0 = 8'h00;
    m1 = 8'h00;
    m2 = 8'h00;
    din = 8'h77;                       // non-zero input is ignored while reset is low
    @(negedge clk);
    chk_zero("ASYNC held");
    rst_n = 1;
    #1;
    chk_zero("ASYNC released");
    // Old data must be gone from every stage: only the new input is visible
    push(8'h77, "AFTER 77");
    push(8'h00, "AFTER 00 a");
    push(8'h00, "AFTER 00 b");
    push(8'h00, "AFTER 00 c");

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
