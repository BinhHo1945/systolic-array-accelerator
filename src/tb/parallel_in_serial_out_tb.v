// Purpose:
//   Verify the PISO (parallel_in_serial_out): load_en captures four bytes at once,
//   shift_en moves them to the serial output one byte per clock.
//
// What this testbench checks:
//   TEST 1: Reset clears the output
//   TEST 2: Load (11,22,33,44): out = 11, holds while idle, then 22, 33, 44, 00
//           on four shifts (the last stage is cleared, so byte 4 shifts in a 0)
//   TEST 3: A second load overwrites old data, and load wins when load_en and
//           shift_en are high in the same cycle (the way the FSM uses it)
//   TEST 4: Asynchronous reset clears the output immediately
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs parallel_in_serial_out.v in the compile list.
//   - Inputs are driven at negedge clk, serial_out is sampled at the next negedge clk.
`timescale 1ns / 1ps
module parallel_in_serial_out_tb;
`define STEP 20

  // Declare inputs
  reg               clk;
  reg               rst_n;           // active-low asynchronous reset
  reg               shift_en;
  reg               load_en;
  reg signed [7:0]  pin0, pin1, pin2, pin3;

  // Declare outputs
  wire signed [7:0] sout;

  // Variables for loop and error counting
  integer i;
  integer errors;

  // Instantiate DUT (Design under Test)
  parallel_in_serial_out dut (
    .clk            (clk),
    .rst_n          (rst_n),
    .shift_en       (shift_en),
    .load_en        (load_en),
    .parallel_in_0  (pin0),
    .parallel_in_1  (pin1),
    .parallel_in_2  (pin2),
    .parallel_in_3  (pin3),
    .serial_out     (sout)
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
  // Reset for two clock cycles; returns at a negedge with all stages cleared.
  task do_reset;
    begin
      rst_n    = 0;
      shift_en = 0;
      load_en  = 0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
    end
  endtask

  // One load clock: the four bytes enter the four stages
  task do_load;
    input [7:0] a;
    input [7:0] b;
    input [7:0] c;
    input [7:0] d;
    begin
      pin0     = a;
      pin1     = b;
      pin2     = c;
      pin3     = d;
      load_en  = 1;
      shift_en = 0;
      @(negedge clk);
      load_en = 0;
    end
  endtask

  // One shift clock
  task do_shift;
    begin
      shift_en = 1;
      load_en  = 0;
      @(negedge clk);
      shift_en = 0;
    end
  endtask

  // One clock with load_en and shift_en both high (load must win)
  task do_load_and_shift;
    input [7:0] a;
    input [7:0] b;
    input [7:0] c;
    input [7:0] d;
    begin
      pin0     = a;
      pin1     = b;
      pin2     = c;
      pin3     = d;
      load_en  = 1;
      shift_en = 1;
      @(negedge clk);
      load_en  = 0;
      shift_en = 0;
    end
  endtask

  // Wait n idle clocks
  task idle;
    input integer n;
    begin
      shift_en = 0;
      load_en  = 0;
      repeat (n) @(negedge clk);
    end
  endtask

  // Checkers
  task chk_out;
    input [7:0]      exp;
    input [8*20-1:0] name;
    begin
      if (sout !== exp) begin
        $display("FAIL: %0s out = %h, expected %h", name, sout, exp);
        errors = errors + 1;
      end
    end
  endtask

  // Four shifts after a load must give b1, b2, b3, then 00
  task chk_tail;
    input [7:0]      b1;
    input [7:0]      b2;
    input [7:0]      b3;
    input [8*20-1:0] name;
    begin
      do_shift;
      chk_out(b1, name);
      do_shift;
      chk_out(b2, name);
      do_shift;
      chk_out(b3, name);
      do_shift;
      chk_out(8'h00, name);
    end
  endtask

  initial begin
    errors = 0;

    // Initialize inputs
    rst_n    = 0;
    shift_en = 0;
    load_en  = 0;
    pin0 = 8'h00;
    pin1 = 8'h00;
    pin2 = 8'h00;
    pin3 = 8'h00;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // Output is 0 after power-up reset, and after a reset that follows a load.
    $display("TEST 1: Reset");
    chk_out(8'h00, "RESET power-up");
    rst_n = 1;
    do_load(8'hA1, 8'hB2, 8'hC3, 8'hD4);
    chk_out(8'hA1, "RESET loaded");
    do_reset;
    chk_out(8'h00, "RESET after load");

    // TEST 2: Load and shift out
    // After the load serial_out shows the first byte and keeps it while idle.
    // Four shifts give 22, 33, 44, then 00 (stage 3 is cleared by every shift).
    // Extra shifts keep the output at 00.
    $display("TEST 2: Load (11,22,33,44) and shift out");
    do_reset;
    do_load(8'h11, 8'h22, 8'h33, 8'h44);
    chk_out(8'h11, "LOAD first byte");
    idle(5);
    chk_out(8'h11, "LOAD hold idle");
    chk_tail(8'h22, 8'h33, 8'h44, "SHIFT out");
    do_shift;
    chk_out(8'h00, "SHIFT extra");
    idle(2);
    chk_out(8'h00, "SHIFT idle zero");

    // TEST 3: Second load, and load wins over shift
    $display("TEST 3: Second load overwrites, load wins over shift");
    // (a) Two loads in a row without shifting: only the second data set survives
    do_reset;
    do_load(8'h11, 8'h22, 8'h33, 8'h44);
    do_load(8'h55, 8'h66, 8'h77, 8'h88);
    chk_out(8'h55, "OVERWRITE first");
    chk_tail(8'h66, 8'h77, 8'h88, "OVERWRITE tail");
    // (b) Load in the middle of a shift sequence replaces the remaining bytes
    do_load(8'h11, 8'h22, 8'h33, 8'h44);
    do_shift;
    chk_out(8'h22, "MIDLOAD shifted");
    do_load(8'h91, 8'h92, 8'h93, 8'h94);
    chk_out(8'h91, "MIDLOAD first");
    chk_tail(8'h92, 8'h93, 8'h94, "MIDLOAD tail");
    // (c) load_en and shift_en together: the load wins, the data is not shifted
    do_load_and_shift(8'hA1, 8'hA2, 8'hA3, 8'hA4);
    chk_out(8'hA1, "BOTH first");
    chk_tail(8'hA2, 8'hA3, 8'hA4, "BOTH tail");
    // (d) same, while old data is still in the pipeline
    do_load(8'h11, 8'h22, 8'h33, 8'h44);
    do_load_and_shift(8'hB1, 8'hB2, 8'hB3, 8'hB4);
    chk_out(8'hB1, "BOTH over data");
    chk_tail(8'hB2, 8'hB3, 8'hB4, "BOTH over tail");
    // (e) edge values keep their sign
    do_load(8'h7F, 8'h80, 8'hFF, 8'h00);
    chk_out(8'h7F, "EDGE first");
    do_shift;
    if (sout !== 8'h80 || !(sout < 0)) begin
      $display("  FAIL: EDGE -128 out = %0d", sout);
      errors = errors + 1;
    end
    do_shift;
    if (sout !== 8'hFF || !(sout < 0)) begin
      $display("  FAIL: EDGE -1 out = %0d", sout);
      errors = errors + 1;
    end

    // TEST 4: Asynchronous reset
    // Reset is asserted 1 ns after a negedge, 9 ns before the next clock edge.
    $display("TEST 4: Asynchronous reset");
    do_reset;
    do_load(8'hA1, 8'hB2, 8'hC3, 8'hD4);
    chk_out(8'hA1, "ASYNC loaded");
    #1;
    rst_n = 0;
    #1;
    chk_out(8'h00, "ASYNC no clock");
    // Load requested while reset is low must be ignored
    pin0    = 8'h5A;
    load_en = 1;
    @(negedge clk);
    load_en = 0;
    chk_out(8'h00, "ASYNC load ignored");
    rst_n = 1;
    #1;
    chk_out(8'h00, "ASYNC released");
    // All stages were cleared, not only the output
    for (i = 0; i < 4; i = i + 1) begin
      do_shift;
      chk_out(8'h00, "ASYNC stages zero");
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
