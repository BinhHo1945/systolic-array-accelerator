// Purpose:
//   Verify the whole systolic tensor core by streaming 4x4 matrices in, waiting for a run
//   to finish and comparing the 16 output bytes with a reference model (matrix product,
//   bias, ReLU, right shift, clamp to 127).
//
// What this testbench checks:
//   TEST 1: Reset: outputs and busy/out_valid are 0
//   TEST 2: Signed example with negative numbers, first run after reset
//   TEST 3: Structured matrices (I x I, SEQ x I, I x SEQ, zeros, ones, diagonal, permutation)
//   TEST 4: Bias +3, bias -5 (ReLU), shift 1, 2, 3 (shift_scale is 2 bits, floor, no rounding)
//   TEST 5: Saturation: -128 x -128 and 127 x 127 clamp to 127, -128 x 127 gives 0
//   TEST 6: Largest bias: the biased sum is 20 bits and wraps (RTL behaviour, see Notes)
//   TEST 7: Reset in the middle of LOAD, COMPUTE and DRAIN, then a clean run
//   TEST 8: Output protocol: out_valid lasts 16 cycles, bytes follow out_valid by one
//           cycle, data_out_c keeps the last byte when idle (RTL behaviour, see Notes)
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs all RTL files in the compile list: systolic_tensor_core_top.v, main_control_fsm.v,
//     serial_in_parallel_out.v, skew_network.v, shift_register.v, mac_pe_array_4x4.v,
//     processing_element.v, post_processor.v, parallel_in_serial_out.v.
//   - Matrices are row-major: A_m[i*4+k] = A[i][k], B_m[k*4+j] = B[k][j], C = A x B.
//   - Input order (ThomasDesign): BOTH matrices are sent row-major, one byte per cycle in
//     cycles n = 1..16: data_in_a byte 4*i+k = A[i][k] and data_in_b byte 4*k+j = B[k][j].
//     The SIPO blocks inside the core create the skewed compute wave.
//   - Output order: the array drains the bottom row first, so output byte m is
//     C[3-m/4][m%4]. Byte m is on data_out_c in cycle n = 28 + m.
//   - n = 0 is the cycle in which start is high (FSM still IDLE, busy low). busy is high in
//     n = 1..42 (16 LOAD + 10 COMPUTE + 16 DRAIN). Signals are sampled 2 ns after the negedge
//     that starts each cycle.
//   - Known RTL behaviour that this testbench pins down (it differs from a registered
//     out_valid / wider bias design):
//       * out_valid is combinational, high in n = 27..42, while the data bytes are on
//         data_out_c in n = 28..43, one cycle later.
//       * raw + bias is computed in 20 bits and wraps, so a huge positive bias gives 0.
//       * after the last shift the PISO is not cleared, so data_out_c keeps the last byte.
//   - dut.fsm.state is read by hierarchical reference in TEST 7 (the FSM state has no port).
`timescale 1ns / 1ps
module systolic_tensor_core_top_tb;
`define STEP 20

  // Declare inputs
  reg                clk;
  reg                rst_n;           // active-low asynchronous reset
  reg                start;
  reg  signed [7:0]  data_in_a;
  reg  signed [7:0]  data_in_b;
  reg  signed [1:0]  shift_scale;
  reg  signed [19:0] bias_val;

  // Declare outputs
  wire signed [7:0]  data_out_c;
  wire               busy;
  wire               out_valid;

  // Variables for loop and error counting
  integer i;
  integer k;
  integer errors;
  integer n;                         // cycle number inside gemm_run

  // Matrices, reference results and logs
  reg signed [7:0] A_m [0:15];
  reg signed [7:0] B_m [0:15];
  integer          c_exp   [0:15];   // exact C = A x B
  reg [7:0]        exp_bytes [0:15]; // expected 16 output bytes
  reg [7:0]        got_bytes [0:15]; // bytes sampled at n = 28..43
  reg [7:0]        dout_log  [0:49];
  reg              valid_log [0:49];
  reg              busy_log  [0:49];
  integer          v_cnt;
  integer          ci, cj, ck, acc;  // used by calc_c
  integer          mi;               // used by calc_exp and chk_gemm

  // State encodings (same as the FSM)
  localparam S_LOAD    = 3'd1;
  localparam S_COMPUTE = 3'd2;
  localparam S_DRAIN   = 3'd3;

  // Instantiate DUT (Design under Test)
  systolic_tensor_core_top dut (
    .clk         (clk),
    .rst_n       (rst_n),
    .start       (start),
    .data_in_a   (data_in_a),
    .data_in_b   (data_in_b),
    .shift_scale (shift_scale),
    .bias_val    (bias_val),
    .data_out_c  (data_out_c),
    .busy        (busy),
    .out_valid   (out_valid)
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
  // elem: element (r, c) of a matrix of the given mode
  //   0 zeros, 1 ones, 2 identity, 3 sequence 1..16, 4 diagonal (r+2), 5 permutation
  //   (c = (r+1) mod 4), 6 signed sequence (idx*9 - 70), 7 all -128, 8 all 127
  function [7:0] elem;
    input integer mode;
    input integer r;
    input integer c;
    begin
      case (mode)
        0:       elem = 8'd0;
        1:       elem = 8'd1;
        2:       elem = (r == c) ? 8'd1 : 8'd0;
        3:       elem = r * 4 + c + 1;
        4:       elem = (r == c) ? (r + 2) : 8'd0;
        5:       elem = (c == ((r + 1) % 4)) ? 8'd1 : 8'd0;
        6:       elem = (r * 4 + c) * 9 - 70;
        7:       elem = 8'h80;
        8:       elem = 8'h7F;
        default: elem = 8'd0;
      endcase
    end
  endfunction

  // Fill A_m and B_m from two modes
  task load_mats;
    input integer amode;
    input integer bmode;
    integer r, c;
    begin
      for (r = 0; r < 4; r = r + 1)
        for (c = 0; c < 4; c = c + 1) begin
          A_m[r*4 + c] = elem(amode, r, c);
          B_m[r*4 + c] = elem(bmode, r, c);
        end
    end
  endtask

  // Reference model
  // post_ref: bias add (20-bit wrap), ReLU, arithmetic right shift, clamp to 127
  function [7:0] post_ref;
    input [19:0] c;
    input [19:0] bias;
    input [1:0]  ss;
    reg signed [19:0] b;
    reg signed [19:0] sc;
    begin
      b = c + bias;
      if (b[19]) b = 20'sd0;
      sc = b >>> ss;
      if (sc > 127) post_ref = 8'd127;
      else          post_ref = sc[7:0];
    end
  endfunction

  // c_exp = A_m x B_m in full integer arithmetic
  task calc_c;
    begin
      for (ci = 0; ci < 4; ci = ci + 1)
        for (cj = 0; cj < 4; cj = cj + 1) begin
          acc = 0;
          for (ck = 0; ck < 4; ck = ck + 1)
            acc = acc + A_m[ci*4 + ck] * B_m[ck*4 + cj];
          c_exp[ci*4 + cj] = acc;
        end
    end
  endtask

  // exp_bytes[m] = post-processed C[3-m/4][m%4]
  task calc_exp;
    input [19:0] bias;
    input [1:0]  ss;
    begin
      for (mi = 0; mi < 16; mi = mi + 1)
        exp_bytes[mi] = post_ref(c_exp[(3 - mi/4)*4 + (mi % 4)], bias, ss);
    end
  endtask

  // Loading and running
  // Reset for two clock cycles; returns at a negedge with the core idle.
  task do_reset;
    begin
      rst_n = 0;
      start = 0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
    end
  endtask

  // Run one full computation and log it: start at n = 0, A and B bytes in n = 1..16,
  // garbage on the data inputs in all other cycles, logging until n = 49.
  // Starts and ends at a negedge.
  task gemm_run;
    integer s;
    begin
      v_cnt = 0;
      for (n = 0; n < 50; n = n + 1) begin
        start = (n == 0);
        if (n >= 1 && n <= 16) begin
          s = n - 1;
          data_in_a = A_m[s];                      // byte 4*i+k = A[i][k] (row-major)
          data_in_b = B_m[s];                      // byte 4*k+j = B[k][j] (row-major)
        end else begin
          data_in_a = 8'h5A;                       // ignored outside LOAD
          data_in_b = 8'hA5;
        end
        #2;
        dout_log[n]  = data_out_c;
        valid_log[n] = out_valid;
        busy_log[n]  = busy;
        if (out_valid === 1'b1) v_cnt = v_cnt + 1;
        if (n >= 28 && n <= 43) got_bytes[n - 28] = data_out_c;
        @(negedge clk);
      end
      start = 0;
    end
  endtask

  // Checkers
  // Compare the 16 output bytes with the expected ones and check that the run ended
  task chk_gemm;
    input [8*20-1:0] name;
    begin
      for (mi = 0; mi < 16; mi = mi + 1) begin
        if (got_bytes[mi] !== exp_bytes[mi]) begin
          $display("  FAIL: %0s byte %0d (C[%0d][%0d]) = %0d, expected %0d", name, mi, 3 - mi/4,
                   mi % 4, $signed(got_bytes[mi]), $signed(exp_bytes[mi]));
          errors = errors + 1;
        end
      end
      if (v_cnt != 16 || busy_log[42] !== 1'b1 || busy_log[43] !== 1'b0) begin
        $display("  FAIL: %0s out_valid cycles = %0d (exp 16), busy[42] = %b, busy[43] = %b",
                 name, v_cnt, busy_log[42], busy_log[43]);
        errors = errors + 1;
      end
    end
  endtask

  // One case: load matrices, run, compare with the reference
  task gemm_case;
    input integer    amode;
    input integer    bmode;
    input [19:0]     bias;
    input [1:0]      ss;
    input [8*20-1:0] name;
    begin
      load_mats(amode, bmode);
      calc_c;
      bias_val    = bias;
      shift_scale = ss;
      calc_exp(bias, ss);
      gemm_run;
      chk_gemm(name);
    end
  endtask

  // Outputs and busy must all be low
  task chk_quiet;
    input [8*20-1:0] name;
    begin
      if (data_out_c !== 8'h00 || busy !== 1'b0 || out_valid !== 1'b0) begin
        $display("FAIL: %0s data_out_c = %h, busy = %b, out_valid = %b, expected 00 0 0", name,
                 data_out_c, busy, out_valid);
        errors = errors + 1;
      end
    end
  endtask

  // Start a run, advance to cycle k, assert the asynchronous reset 1 ns after the negedge,
  // check that everything is quiet before any clock edge. Ends with the core idle.
  task reset_in_phase;
    input integer    k;
    input [2:0]      phase;
    input [8*20-1:0] name;
    begin
      data_in_a = 8'h33;
      data_in_b = 8'h44;
      start = 1;
      @(negedge clk);                  // n = 1
      start = 0;
      for (i = 1; i < k; i = i + 1)
        @(negedge clk);                // n = k
      if (dut.fsm.state !== phase) begin
        $display("  FAIL: %0s FSM state = %0d before reset, expected %0d", name, dut.fsm.state, phase);
        errors = errors + 1;
      end
      #1;
      rst_n = 0;
      #1;
      chk_quiet(name);
      @(negedge clk);                  // held over a clock edge
      chk_quiet(name);
      rst_n = 1;
      @(negedge clk);
      chk_quiet(name);
    end
  endtask

  initial begin
    errors = 0;

    // Initialize inputs
    rst_n       = 0;
    start       = 0;
    data_in_a   = 8'sd0;
    data_in_b   = 8'sd0;
    shift_scale = 2'd0;
    bias_val    = 20'sd0;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // Outputs, busy and out_valid are 0 after reset and stay 0 while start is low.
    $display("TEST 1: Reset");
    #2;
    chk_quiet("RESET");
    rst_n = 1;
    for (i = 0; i < 5; i = i + 1) begin
      @(negedge clk);
      #2;
      chk_quiet("RESET idle");
    end

    // TEST 2: Signed example, first run after reset
    // A and B contain negative numbers. Hand-computed C:
    //   [-3  3 -5  6]
    //   [ 6 -3  8  1]
    //   [ 6  6  9 -1]
    //   [ 3  0  3  7]
    // After ReLU the output bytes (row 3 first) are
    //   3 0 3 7 | 6 6 9 0 | 6 0 8 1 | 0 3 0 6
    $display("TEST 2: Signed example, first run after reset");
    do_reset;
    A_m[0]  =  8'sd1;  A_m[1]  = -8'sd2;  A_m[2]  =  8'sd3;  A_m[3]  = -8'sd1;
    A_m[4]  =  8'sd2;  A_m[5]  =  8'sd1;  A_m[6]  = -8'sd1;  A_m[7]  =  8'sd3;
    A_m[8]  =  8'sd0;  A_m[9]  =  8'sd4;  A_m[10] = -8'sd2;  A_m[11] =  8'sd1;
    A_m[12] =  8'sd3;  A_m[13] = -8'sd1;  A_m[14] =  8'sd2;  A_m[15] =  8'sd2;
    B_m[0]  =  8'sd2;  B_m[1]  =  8'sd1;  B_m[2]  = -8'sd1;  B_m[3]  =  8'sd0;
    B_m[4]  =  8'sd1;  B_m[5]  =  8'sd3;  B_m[6]  =  8'sd2;  B_m[7]  =  8'sd1;
    B_m[8]  = -8'sd1;  B_m[9]  =  8'sd2;  B_m[10] =  8'sd1;  B_m[11] =  8'sd3;
    B_m[12] =  8'sd0;  B_m[13] = -8'sd2;  B_m[14] =  8'sd3;  B_m[15] =  8'sd1;
    calc_c;
    bias_val    = 20'sd0;
    shift_scale = 2'd0;
    calc_exp(20'd0, 2'd0);
    // Literal cross-check of the reference model
    if (exp_bytes[0] !== 8'd3 || exp_bytes[3] !== 8'd7 || exp_bytes[4] !== 8'd6 ||
        exp_bytes[7] !== 8'd0 || exp_bytes[10] !== 8'd8 || exp_bytes[12] !== 8'd0 ||
        exp_bytes[15] !== 8'd6) begin
      $display("  FAIL: SIGNED reference model does not match the hand-computed result");
      errors = errors + 1;
    end
    gemm_run;
    chk_gemm("SIGNED example");
    // Literal check of the DUT output
    if (got_bytes[0] !== 8'd3 || got_bytes[1] !== 8'd0 || got_bytes[2] !== 8'd3 ||
        got_bytes[3] !== 8'd7 || got_bytes[4] !== 8'd6 || got_bytes[5] !== 8'd6 ||
        got_bytes[6] !== 8'd9 || got_bytes[7] !== 8'd0 || got_bytes[8] !== 8'd6 ||
        got_bytes[9] !== 8'd0 || got_bytes[10] !== 8'd8 || got_bytes[11] !== 8'd1 ||
        got_bytes[12] !== 8'd0 || got_bytes[13] !== 8'd3 || got_bytes[14] !== 8'd0 ||
        got_bytes[15] !== 8'd6) begin
      $display("FAIL: SIGNED literal output mismatch");
      errors = errors + 1;
    end

    // TEST 3: Structured matrices (back to back, no reset between runs)
    // Mode: 0 zeros, 1 ones, 2 identity, 3 sequence, 4 diagonal, 5 permutation
    $display("TEST 3: Structured matrices");
    // A mode  B mode  bias    shift  name
    gemm_case(2, 2, 20'd0, 2'd0, "I x I");
    gemm_case(3, 2, 20'd0, 2'd0, "SEQ x I");
    gemm_case(2, 3, 20'd0, 2'd0, "I x SEQ");
    gemm_case(0, 3, 20'd0, 2'd0, "zeros x SEQ");
    gemm_case(3, 0, 20'd0, 2'd0, "SEQ x zeros");
    gemm_case(1, 1, 20'd0, 2'd0, "ones x ones");
    gemm_case(4, 3, 20'd0, 2'd0, "diag x SEQ");
    gemm_case(3, 4, 20'd0, 2'd0, "SEQ x diag");
    gemm_case(5, 3, 20'd0, 2'd0, "perm x SEQ");
    gemm_case(3, 5, 20'd0, 2'd0, "SEQ x perm");
    gemm_case(3, 3, 20'd0, 2'd0, "SEQ x SEQ");
    gemm_case(6, 3, 20'd0, 2'd0, "signed x SEQ");

    // TEST 4: Bias and shift
    // SEQ x ones gives the row sums 10, 26, 42, 58 in every column. Bias +3 and -5, then
    // shifts 1, 2, 3 (floor). A large negative bias makes the first rows 0 (ReLU).
    $display("TEST 4: Bias and shift");
    // A mode  B mode  bias        shift  name
    gemm_case(3, 1,  20'd3,        2'd0, "bias +3");
    gemm_case(3, 1, -20'sd5,       2'd0, "bias -5 ReLU");
    gemm_case(3, 1, -20'sd30,      2'd0, "bias -30 ReLU");
    gemm_case(3, 1,  20'd0,        2'd1, "shift 1");
    gemm_case(3, 1,  20'd0,        2'd2, "shift 2");
    gemm_case(3, 1,  20'd0,        2'd3, "shift 3");
    gemm_case(3, 1,  20'd3,        2'd1, "bias +3 shift 1");
    gemm_case(3, 1, -20'sd5,       2'd2, "bias -5 shift 2");
    gemm_case(3, 1,  20'd70,       2'd3, "bias +70 shift 3");
    gemm_case(3, 3,  20'd0,        2'd3, "SEQ x SEQ shift 3");
    gemm_case(3, 3,  20'd0,        2'd0, "SEQ x SEQ clamp");
    gemm_case(6, 3, -20'sd5,       2'd1, "signed bias -5 s1");

    // TEST 5: Saturation
    // -128 x -128: every element is 65536 -> 127. 127 x 127: 64516 -> 127.
    // -128 x 127: -65024 -> ReLU -> 0.
    $display("TEST 5: Saturation");
    gemm_case(7, 7, 20'd0, 2'd0, "-128 x -128");
    if (got_bytes[0] !== 8'd127 || got_bytes[15] !== 8'd127) begin
      $display("FAIL: -128 x -128 literal, first = %0d, last = %0d, expected 127", got_bytes[0], got_bytes[15]);
      errors = errors + 1;
    end
    gemm_case(8, 8, 20'd0, 2'd0, "127 x 127");
    if (got_bytes[0] !== 8'd127 || got_bytes[15] !== 8'd127) begin
      $display("FAIL: 127 x 127 literal, first = %0d, last = %0d, expected 127", got_bytes[0], got_bytes[15]);
      errors = errors + 1;
    end
    gemm_case(7, 8, 20'd0, 2'd0, "-128 x 127");
    if (got_bytes[0] !== 8'd0 || got_bytes[15] !== 8'd0) begin
      $display("FAIL: -128 x 127 literal, first = %0d, last = %0d, expected 0", got_bytes[0], got_bytes[15]);
      errors = errors + 1;
    end
    gemm_case(7, 7, 20'd0, 2'd3, "-128x-128 shift 3");

    // TEST 6: Largest bias
    // ones x ones gives 4 everywhere. The biased sum is 20 bits wide and wraps:
    //   bias 524283 -> 524287 (largest positive value)  -> 127
    //   bias 524284 -> wraps to -524288                 -> ReLU -> 0
    //   bias 524287 -> wraps to negative                -> 0
    //   bias -524288 -> -524284                         -> 0
    $display("TEST 6: Largest bias (20-bit wrap-around)");
    gemm_case(1, 1, 20'sd524283,  2'd0, "bias 524283");
    if (got_bytes[0] !== 8'd127) begin
      $display("FAIL: bias 524283 first byte = %0d, expected 127", got_bytes[0]);
      errors = errors + 1;
    end
    gemm_case(1, 1, 20'sd524284,  2'd0, "bias 524284 wraps");
    if (got_bytes[0] !== 8'd0) begin
      $display("FAIL: bias 524284 first byte = %0d, expected 0 (wrap-around)", $signed(got_bytes[0]));
      errors = errors + 1;
    end
    gemm_case(1, 1, 20'sd524287,  2'd0, "bias max wraps");
    gemm_case(1, 1, -20'sd524288, 2'd0, "bias min");
    gemm_case(1, 1, 20'sd524283,  2'd3, "bias 524283 shift 3");

    // TEST 7: Reset in the middle of a run
    // Reset in LOAD (n = 8), COMPUTE (n = 22) and DRAIN (n = 35). Everything goes quiet
    // at once, and a clean run right after the reset gives the correct result.
    $display("TEST 7: Reset in LOAD, COMPUTE, DRAIN, then a clean run");
    do_reset;
    reset_in_phase(8,  S_LOAD,    "RESET in LOAD");
    load_mats(6, 3);
    calc_c;
    bias_val = 20'sd0;
    shift_scale = 2'd0;
    calc_exp(20'd0, 2'd0);
    gemm_run;
    chk_gemm("CLEAN after LOAD");
    reset_in_phase(22, S_COMPUTE, "RESET in COMPUTE");
    gemm_run;
    chk_gemm("CLEAN after COMPUTE");
    reset_in_phase(35, S_DRAIN,   "RESET in DRAIN");
    gemm_run;
    chk_gemm("CLEAN after DRAIN");

    // TEST 8: Output protocol
    // SEQ x SEQ with shift 3 (non-zero bytes). Log of one run:
    //   busy for n = 1..42 (low in the start cycle n = 0), out_valid for n = 27..42 (16 cycles), byte m on data_out_c at
    //   n = 28 + m (one cycle after out_valid rises), data_out_c holds the last byte after
    //   the run, and nothing moves on data_out_c before n = 28.
    $display("TEST 8: Output protocol");
    do_reset;
    load_mats(3, 3);
    calc_c;
    bias_val    = 20'sd0;
    shift_scale = 2'd3;
    calc_exp(20'd0, 2'd3);
    gemm_run;
    chk_gemm("PROTOCOL data");
    for (i = 0; i < 50; i = i + 1) begin
      if (busy_log[i] !== ((i >= 1 && i <= 42) ? 1'b1 : 1'b0)) begin
        $display("  FAIL: PROTOCOL busy at n=%0d = %b", i, busy_log[i]);
        errors = errors + 1;
      end
      if (valid_log[i] !== ((i >= 27 && i <= 42) ? 1'b1 : 1'b0)) begin
        $display("  FAIL: PROTOCOL out_valid at n=%0d = %b", i, valid_log[i]);
        errors = errors + 1;
      end
      if (i < 28 && dout_log[i] !== 8'h00) begin
        $display("  FAIL: PROTOCOL data_out_c at n=%0d = %h, expected 00 before the first byte", i, dout_log[i]);
        errors = errors + 1;
      end
      if (i >= 43 && dout_log[i] !== exp_bytes[15]) begin
        $display("  FAIL: PROTOCOL data_out_c at n=%0d = %h, expected the held last byte %h", i, dout_log[i],
                 exp_bytes[15]);
        errors = errors + 1;
      end
    end
    // The bytes are only valid one cycle after out_valid: out_valid is already high at n = 27
    // while data_out_c still shows 00, and out_valid is low at n = 43 while the last byte is out.
    if (valid_log[27] !== 1'b1 || dout_log[27] !== 8'h00 ||
        valid_log[43] !== 1'b0 || dout_log[43] !== exp_bytes[15]) begin
      $display("  FAIL: PROTOCOL out_valid / data alignment (one cycle offset) not as expected");
      errors = errors + 1;
    end
    // A reset clears the held byte
    do_reset;
    chk_quiet("PROTOCOL reset");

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
