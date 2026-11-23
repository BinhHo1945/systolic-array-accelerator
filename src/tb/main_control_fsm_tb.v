// Purpose:
//   Verify the main_control_fsm by launching runs with a start pulse and comparing all
//   seven outputs, the state and the counter with the expected schedule on every cycle.
//
// What this testbench checks:
//   TEST 1: Reset and idle: state IDLE, counter 0, all outputs 0
//   TEST 2: Full schedule after one start pulse, cycle by cycle:
//           LOAD 16, COMPUTE 10, DRAIN 16 (pulses at 4-cycle spacing), busy for 42
//           cycles (n=1..42, the start cycle n=0 is still IDLE and not busy),
//           out_valid for 16 cycles (n=27..42)
//   TEST 3: Holding start high during the whole run does not change the schedule
//   TEST 4: Asynchronous reset in LOAD, COMPUTE and DRAIN returns to IDLE at once
//   TEST 5: out_valid is combinational in DRAIN: it rises in the same cycle as the first
//           piso_load / pe_drain_en (n=27) and the event counts match the schedule
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs main_control_fsm.v in the compile list.
//   - n is the cycle number: n = 0 is the cycle in which start is high in IDLE.
//     Inputs are driven at negedge clk, outputs are sampled 2 ns after that negedge.
//   - ThomasDesign: busy is combinational from the state, so it is LOW in the start cycle
//     (IDLE with start = 1) and high for 16 + 10 + 16 = 42 cycles. The whole run from the
//     start cycle until the FSM is back in IDLE takes 43 clock edges.
//   - out_valid is not registered. It is high exactly while the state is DRAIN.
//   - dut.state (2 bits) and dut.cycle_count (5 bits) are read by hierarchical reference
//     because the FSM has no port for them. ThomasDesign restarts cycle_count at 0 on
//     every state change: LOAD 0..15, COMPUTE 0..9, DRAIN 0..15.
`timescale 1ns / 1ps
module main_control_fsm_tb;
`define STEP 20

  // Declare inputs
  reg  clk;
  reg  rst_n;                        // active-low asynchronous reset
  reg  start;

  // Declare outputs
  wire sipo_shift_en;
  wire pe_accum_en;
  wire pe_drain_en;
  wire piso_load;
  wire piso_shift_en;
  wire busy;
  wire out_valid;

  // Variables for loop and error counting
  integer i;
  integer n;
  integer exp_cnt;
  integer errors;

  // Event counters filled by run_schedule
  integer cnt_sipo, cnt_accum, cnt_drain, cnt_pload, cnt_pshift, cnt_busy, cnt_valid;
  integer first_valid_n, first_pload_n, last_valid_n;
  integer dl_mismatch;               // cycles where pe_drain_en differs from piso_load

  // State encodings (same as the DUT)
  localparam S_IDLE    = 3'd0;
  localparam S_LOAD    = 3'd1;
  localparam S_COMPUTE = 3'd2;
  localparam S_DRAIN   = 3'd3;

  reg [6:0] got;
  reg [6:0] exp;

  // Instantiate DUT (Design under Test)
  main_control_fsm dut (
    .clk           (clk),
    .rst_n         (rst_n),
    .start         (start),
    .sipo_shift_en (sipo_shift_en),
    .pe_accum_en   (pe_accum_en),
    .pe_drain_en   (pe_drain_en),
    .piso_load     (piso_load),
    .piso_shift_en (piso_shift_en),
    .busy          (busy),
    .out_valid     (out_valid)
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

  // Reference model
  // exp_vec: expected outputs in cycle n, as
  //   {sipo_shift_en, pe_accum_en, pe_drain_en, piso_load, piso_shift_en, busy, out_valid}
  function [6:0] exp_vec;
    input integer n;
    begin
      if (n < 0)        exp_vec = 7'b0000000;
      else if (n == 0)  exp_vec = 7'b0000000;          // start cycle: still IDLE, all low
      else if (n <= 16) exp_vec = 7'b1000010;          // LOAD
      else if (n <= 26) exp_vec = 7'b0100010;          // COMPUTE
      else if (n <= 42) begin                          // DRAIN
        exp_vec = 7'b0000111;
        if (n == 27 || n == 31 || n == 35 || n == 39)
          exp_vec = 7'b0011111;                        // drain + load pulse
      end
      else              exp_vec = 7'b0000000;          // back in IDLE
    end
  endfunction

  // exp_state: expected state in cycle n
  function [2:0] exp_state;
    input integer n;
    begin
      if (n >= 1 && n <= 16)       exp_state = S_LOAD;
      else if (n >= 17 && n <= 26) exp_state = S_COMPUTE;
      else if (n >= 27 && n <= 42) exp_state = S_DRAIN;
      else                         exp_state = S_IDLE;
    end
  endfunction

  // Loading and running
  // Reset for two clock cycles; returns at a negedge with the FSM in IDLE.
  task do_reset;
    begin
      rst_n = 0;
      start = 0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
    end
  endtask

  // Launch one run and check every cycle from n = 0 to n = 46.
  // hold_start = 1 keeps start high from n = 0 to n = 42 (the whole busy time).
  // Starts and ends at a negedge. Fills the event counters.
  task run_schedule;
    input hold_start;
    begin
      cnt_sipo = 0; cnt_accum = 0; cnt_drain = 0; cnt_pload = 0;
      cnt_pshift = 0; cnt_busy = 0; cnt_valid = 0;
      first_valid_n = -1; first_pload_n = -1; last_valid_n = -1;
      dl_mismatch = 0;
      for (n = 0; n <= 46; n = n + 1) begin
        if (n == 0)                         start = 1;
        else if (hold_start && n <= 42)     start = 1;
        else                                start = 0;
        #2;
        got = {sipo_shift_en, pe_accum_en, pe_drain_en, piso_load, piso_shift_en, busy, out_valid};
        exp = exp_vec(n);
        if (got !== exp) begin
          $display("  FAIL: n=%0d outputs = %b, expected %b (sipo,accum,drain,load,pshift,busy,valid)",
                   n, got, exp);
          errors = errors + 1;
        end
        if (dut.state !== exp_state(n)) begin
          $display("  FAIL: n=%0d state = %0d, expected %0d", n, dut.state, exp_state(n));
          errors = errors + 1;
        end
        if (n >= 1 && n <= 42) begin
          // cycle_count restarts at 0 in each state: LOAD n-1, COMPUTE n-17, DRAIN n-27
          if (n <= 16)      exp_cnt = n - 1;
          else if (n <= 26) exp_cnt = n - 17;
          else              exp_cnt = n - 27;
          if (dut.cycle_count !== exp_cnt) begin
            $display("  FAIL: n=%0d cycle_count = %0d, expected %0d", n, dut.cycle_count, exp_cnt);
            errors = errors + 1;
          end
        end
        if (sipo_shift_en === 1'b1) cnt_sipo   = cnt_sipo + 1;
        if (pe_accum_en   === 1'b1) cnt_accum  = cnt_accum + 1;
        if (pe_drain_en   === 1'b1) cnt_drain  = cnt_drain + 1;
        if (piso_load     === 1'b1) cnt_pload  = cnt_pload + 1;
        if (piso_shift_en === 1'b1) cnt_pshift = cnt_pshift + 1;
        if (busy          === 1'b1) cnt_busy   = cnt_busy + 1;
        if (out_valid     === 1'b1) cnt_valid  = cnt_valid + 1;
        if (out_valid === 1'b1 && first_valid_n < 0) first_valid_n = n;
        if (out_valid === 1'b1) last_valid_n = n;
        if (piso_load === 1'b1 && first_pload_n < 0) first_pload_n = n;
        if (pe_drain_en !== piso_load) dl_mismatch = dl_mismatch + 1;
        @(negedge clk);
      end
      start = 0;
    end
  endtask

  // Checkers
  task chk_int;
    input integer    actual;
    input integer    exp;
    input [8*20-1:0] name;
    begin
      if (actual !== exp) begin
        $display("  FAIL: %0s = %0d, expected %0d", name, actual, exp);
        errors = errors + 1;
      end
    end
  endtask

  // FSM is in IDLE with counter 0 and every output low
  task chk_idle;
    input [8*20-1:0] name;
    begin
      if (dut.state !== S_IDLE || dut.cycle_count !== 5'd0) begin
        $display("FAIL: %0s state = %0d, counter = %0d, expected IDLE 0", name, dut.state,
                 dut.cycle_count);
        errors = errors + 1;
      end
      if ({sipo_shift_en, pe_accum_en, pe_drain_en, piso_load, piso_shift_en, busy, out_valid}
          !== 7'b0000000) begin
        $display("FAIL: %0s outputs = %b, expected all 0", name,
                 {sipo_shift_en, pe_accum_en, pe_drain_en, piso_load, piso_shift_en, busy, out_valid});
        errors = errors + 1;
      end
    end
  endtask

  // Start a run, advance to cycle k, assert the asynchronous reset 1 ns after the negedge
  // and check that the FSM is in IDLE again before any clock edge.
  task reset_in_phase;
    input integer    k;
    input [2:0]      phase;
    input [8*20-1:0] name;
    begin
      start = 1;
      @(negedge clk);                  // n = 1
      start = 0;
      for (i = 1; i < k; i = i + 1)
        @(negedge clk);                // n = k
      if (dut.state !== phase) begin
        $display("  FAIL: %0s state = %0d before reset, expected %0d", name, dut.state, phase);
        errors = errors + 1;
      end
      #1;
      rst_n = 0;
      #1;
      chk_idle(name);
      @(negedge clk);                  // held over a clock edge
      chk_idle(name);
      rst_n = 1;
      @(negedge clk);
      chk_idle(name);
    end
  endtask

  initial begin
    errors = 0;

    // Initialize inputs
    rst_n = 0;
    start = 0;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset and idle
    // After reset the FSM is in IDLE, the counter is 0 and no output is high. It stays
    // that way while start is low.
    $display("TEST 1: Reset and idle");
    #2;
    chk_idle("RESET");
    rst_n = 1;
    for (i = 0; i < 5; i = i + 1) begin
      @(negedge clk);
      #2;
      chk_idle("IDLE wait");
    end

    // TEST 2: Full schedule
    // One start pulse. Every output, the state and the counter are compared on every
    // cycle: LOAD n=1..16, COMPUTE n=17..26, DRAIN n=27..42 with pe_drain_en and
    // piso_load at n=27, 31, 35, 39. Busy covers n=1..42, out_valid n=27..42.
    $display("TEST 2: Full schedule after one start pulse");
    do_reset;
    run_schedule(1'b0);
    chk_int(cnt_sipo,   16, "sipo_shift_en cycles");
    chk_int(cnt_accum,  10, "pe_accum_en cycles");
    chk_int(cnt_drain,   4, "pe_drain_en pulses");
    chk_int(cnt_pload,   4, "piso_load pulses");
    chk_int(cnt_pshift, 16, "piso_shift_en cycles");
    chk_int(cnt_busy,   42, "busy cycles");
    chk_int(cnt_valid,  16, "out_valid cycles");
    // The FSM must be reusable: a second run right away gives the same schedule
    run_schedule(1'b0);
    chk_int(cnt_busy,   42, "busy cycles run 2");
    chk_int(cnt_valid,  16, "out_valid run 2");

    // TEST 3: start held high
    // start is high from n = 0 to n = 42. It is ignored outside IDLE, so the schedule
    // is the same as in TEST 2.
    $display("TEST 3: start held high during the run");
    do_reset;
    run_schedule(1'b1);
    chk_int(cnt_sipo,   16, "sipo_shift_en cycles");
    chk_int(cnt_accum,  10, "pe_accum_en cycles");
    chk_int(cnt_drain,   4, "pe_drain_en pulses");
    chk_int(cnt_busy,   42, "busy cycles");
    chk_int(cnt_valid,  16, "out_valid cycles");

    // TEST 4: Asynchronous reset
    // Reset in the middle of LOAD (n=8), COMPUTE (n=20) and DRAIN (n=34). The FSM goes
    // to IDLE with counter 0 and all outputs low before the next clock edge, and a clean
    // run follows.
    $display("TEST 4: Asynchronous reset in LOAD, COMPUTE, DRAIN");
    do_reset;
    reset_in_phase(8,  S_LOAD,    "ASYNC LOAD");
    reset_in_phase(20, S_COMPUTE, "ASYNC COMPUTE");
    reset_in_phase(34, S_DRAIN,   "ASYNC DRAIN");
    run_schedule(1'b0);
    chk_int(cnt_busy,   42, "busy after reset");
    chk_int(cnt_valid,  16, "valid after reset");

    // TEST 5: out_valid timing
    // out_valid is combinational (high while the state is DRAIN), so it rises in the SAME
    // cycle as the first piso_load and pe_drain_en (n = 27), not one cycle later. It falls
    // after n = 42. pe_drain_en and piso_load are always high together.
    $display("TEST 5: out_valid rises with the first piso_load");
    do_reset;
    run_schedule(1'b0);
    chk_int(first_valid_n, 27, "first out_valid n");
    chk_int(first_pload_n, 27, "first piso_load n");
    chk_int(last_valid_n,  42, "last out_valid n");
    chk_int(dl_mismatch,    0, "drain/load mismatch");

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
