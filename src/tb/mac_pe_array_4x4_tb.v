// Purpose:
//   Verify the 4x4 MAC PE array: with correctly skewed inputs the array computes
//   C = A x B, and the four drain pulses move the rows of C out of the bottom row
//   (row 3 first). A reference matrix product is the model.
//
// What this testbench checks:
//   TEST 1: Reset clears the outputs
//   TEST 2: Structured matrices (A=I, B=I, zeros, ones, permutation, one column,
//           one row). Every case also checks that accum_en=0 keeps the sums (garbage
//           is applied to a_in/b_in while idle) and that four drains empty the array
//   TEST 3: Extremes: all -128 (sum 65536) and all 127 (sum 64516)
//   TEST 4: accum_en wins when drain_en and accum_en are high together (ThomasDesign PE
//           priority): nothing is drained, and the rows still drain in order afterwards
//   TEST 5: Asynchronous reset clears every PE during accumulation
//   TEST 6: Without skew the result is wrong (4-|i-j| for all-ones input)
//   TEST 7: Stopping the accumulation 1 cycle early loses exactly the last product of
//           C[3][3] (the full accumulation needs 10 cycles)
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs mac_pe_array_4x4.v and processing_element.v in the compile list.
//   - Matrices are stored row-major: A_m[i*4+k] = A[i][k], B_m[k*4+j] = B[k][j].
//   - Skew: at cycle t, a_in lane i carries A[i][t-i] and b_in lane j carries B[t-j][j]
//     (zero outside 0..3). PE(i,j) then sees product k at cycle t = k+i+j, so 10 cycles
//     (t = 0..9) cover the whole product.
//   - sum_out is the bottom row (PE row 3). One drain pulse moves every row down by one,
//     so after n drains the bottom row holds row (3-n) of C. After four drains it is 0.
//   - The array is reset between cases so every case starts from empty PEs. ThomasDesign
//     PEs forward a/b only while accum_en is high, so idle garbage never enters the array.
//   - ThomasDesign PE priority is accum_en over drain_en (the FSM never raises both).
`timescale 1ns / 1ps
module mac_pe_array_4x4_tb;
`define STEP 20

  // Declare inputs
  reg         clk;
  reg         rst_n;               // active-low asynchronous reset
  reg         accum_en;
  reg         drain_en;
  reg  [31:0] a_in;                // {a3, a2, a1, a0}
  reg  [31:0] b_in;                // {b3, b2, b1, b0}

  // Declare outputs
  wire [79:0] sum_out;             // {s3, s2, s1, s0}, 20 bits each (bottom row)

  // Variables for loop and error counting
  integer i;
  integer k;
  integer errors;

  // Matrices, reference product and helper variables (each task uses its own loop variables)
  reg signed [7:0] A_m [0:15];
  reg signed [7:0] B_m [0:15];
  integer          c_exp [0:15];
  integer          acc;
  integer          ri, rj, rk;     // used by calc_ref
  integer          ti, tl;         // used by run_matmul
  integer          di;             // used by drain tasks
  reg [19:0]       e20;
  reg [7:0]        va, vb;

  // Instantiate DUT (Design under Test)
  // ThomasDesign uses flattened scalar ports; the testbench keeps its packed buses and
  // slices them here: lane k = bits [8k+7:8k] (inputs) and [20k+19:20k] (sums).
  mac_pe_array_4x4 dut (
    .clk       (clk),
    .rst_n     (rst_n),
    .accum_en  (accum_en),
    .drain_en  (drain_en),
    .a_in_0    (a_in[7:0]),
    .a_in_1    (a_in[15:8]),
    .a_in_2    (a_in[23:16]),
    .a_in_3    (a_in[31:24]),
    .b_in_0    (b_in[7:0]),
    .b_in_1    (b_in[15:8]),
    .b_in_2    (b_in[23:16]),
    .b_in_3    (b_in[31:24]),
    .sum_out_0 (sum_out[19:0]),
    .sum_out_1 (sum_out[39:20]),
    .sum_out_2 (sum_out[59:40]),
    .sum_out_3 (sum_out[79:60])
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
  //   0 zeros, 1 ones, 2 identity, 3 sequence 1..16, 4 permutation (c = (r+1) mod 4),
  //   5 one column (column 2 = r+1), 6 one row (row 1 = c+1), 7 all -128, 8 all 127,
  //   9 signed sequence (idx*9 - 70)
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
        4:       elem = (c == ((r + 1) % 4)) ? 8'd1 : 8'd0;
        5:       elem = (c == 2) ? (r + 1) : 8'd0;
        6:       elem = (r == 1) ? (c + 1) : 8'd0;
        7:       elem = 8'h80;
        8:       elem = 8'h7F;
        9:       elem = (r * 4 + c) * 9 - 70;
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
  // c_exp = A_m x B_m in full integer arithmetic
  task calc_ref;
    begin
      for (ri = 0; ri < 4; ri = ri + 1)
        for (rj = 0; rj < 4; rj = rj + 1) begin
          acc = 0;
          for (rk = 0; rk < 4; rk = rk + 1)
            acc = acc + A_m[ri*4 + rk] * B_m[rk*4 + rj];
          c_exp[ri*4 + rj] = acc;
        end
    end
  endtask

  // Loading and running
  // Reset for two clock cycles; returns at a negedge with every PE cleared.
  task do_reset;
    begin
      rst_n    = 0;
      accum_en = 0;
      drain_en = 0;
      a_in     = 32'h00000000;
      b_in     = 32'h00000000;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
    end
  endtask

  // Drive the matrices into the array for ncyc cycles with accum_en high.
  // skewed = 1: lane i is delayed by i cycles (correct); skewed = 0: all lanes start at t = 0.
  // Returns at a negedge, accum_en low, a_in/b_in back to 0.
  task run_matmul;
    input integer ncyc;
    input         skewed;
    begin
      accum_en = 1;
      for (ti = 0; ti < ncyc; ti = ti + 1) begin
        for (tl = 0; tl < 4; tl = tl + 1) begin
          // a lane tl: A[tl][ti - tl] when skewed, A[tl][ti] otherwise
          if (skewed) begin
            if (ti - tl >= 0 && ti - tl < 4) va = A_m[tl*4 + (ti - tl)];
            else                             va = 8'h00;
            if (ti - tl >= 0 && ti - tl < 4) vb = B_m[(ti - tl)*4 + tl];
            else                             vb = 8'h00;
          end else begin
            if (ti < 4) va = A_m[tl*4 + ti];
            else        va = 8'h00;
            if (ti < 4) vb = B_m[ti*4 + tl];
            else        vb = 8'h00;
          end
          a_in[tl*8 +: 8] = va;
          b_in[tl*8 +: 8] = vb;
        end
        @(negedge clk);
      end
      accum_en = 0;
      a_in     = 32'h00000000;
      b_in     = 32'h00000000;
    end
  endtask

  // Apply non-zero garbage to both buses for n cycles, enables low
  task idle_garbage;
    input integer n;
    begin
      accum_en = 0;
      drain_en = 0;
      repeat (n) begin
        a_in = 32'hA5C31E87;
        b_in = 32'h5A3CE178;
        @(negedge clk);
        a_in = 32'h7F80FF01;
        b_in = 32'h807F01FF;
        @(negedge clk);
      end
    end
  endtask

  // One drain pulse (garbage on the buses, accum_en low)
  task drain_once;
    begin
      a_in     = 32'hC3C3C3C3;
      b_in     = 32'h3C3C3C3C;
      accum_en = 0;
      drain_en = 1;
      @(negedge clk);
      drain_en = 0;
    end
  endtask

  // Checkers
  // Bottom row must equal row r of the reference product
  task chk_row;
    input integer    r;
    input [8*20-1:0] name;
    integer j;
    begin
      for (j = 0; j < 4; j = j + 1) begin
        e20 = c_exp[r*4 + j];
        if (sum_out[j*20 +: 20] !== e20) begin
          $display("  FAIL: %0s C[%0d][%0d] = %0d, expected %0d", name, r, j,
                   $signed(sum_out[j*20 +: 20]), c_exp[r*4 + j]);
          errors = errors + 1;
        end
      end
    end
  endtask

  // Bottom row must be all zero
  task chk_zero;
    input [8*20-1:0] name;
    begin
      if (sum_out !== 80'd0) begin
        $display("  FAIL: %0s sum_out = %h, expected 0", name, sum_out);
        errors = errors + 1;
      end
    end
  endtask

  // Four drains: bottom row shows row 3, 2, 1, 0 of C, then zero. This also proves that
  // the whole array is empty at the end.
  task drain_all;
    input [8*20-1:0] name;
    begin
      for (di = 3; di >= 0; di = di - 1) begin
        chk_row(di, name);
        drain_once;
      end
      chk_zero(name);
    end
  endtask

  // Reference check of the whole result: reset, multiply with skew, hold under garbage,
  // then drain row by row.
  task matrix_case;
    input integer    amode;
    input integer    bmode;
    input [8*20-1:0] name;
    begin
      do_reset;
      load_mats(amode, bmode);
      calc_ref;
      run_matmul(10, 1'b1);
      idle_garbage(3);                 // accum_en = 0: the sums must hold
      chk_row(3, name);
      drain_all(name);
    end
  endtask

  initial begin
    errors = 0;

    // Initialize inputs
    rst_n    = 0;
    accum_en = 0;
    drain_en = 0;
    a_in     = 32'h00000000;
    b_in     = 32'h00000000;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // Outputs are zero after power-up reset, and after a reset that follows a product.
    $display("TEST 1: Reset");
    chk_zero("RESET power-up");
    rst_n = 1;
    load_mats(1, 1);
    run_matmul(10, 1'b1);
    if (sum_out === 80'd0) begin
      $display("  FAIL: RESET pre-check, array did not accumulate");
      errors = errors + 1;
    end
    do_reset;
    chk_zero("RESET after run");

    // TEST 2: Structured matrices
    // Mode: 0 zeros, 1 ones, 2 identity, 3 sequence, 4 permutation, 5 one column, 6 one row
    $display("TEST 2: Structured matrices");
    // A mode  B mode  name
    matrix_case(2, 2, "I x I");
    matrix_case(2, 3, "I x SEQ");
    matrix_case(3, 2, "SEQ x I");
    matrix_case(0, 3, "zeros x SEQ");
    matrix_case(3, 0, "SEQ x zeros");
    matrix_case(1, 1, "ones x ones");
    matrix_case(4, 3, "perm x SEQ");
    matrix_case(3, 4, "SEQ x perm");
    matrix_case(5, 6, "col x row");
    matrix_case(6, 5, "row x col");
    matrix_case(3, 5, "SEQ x col");
    matrix_case(6, 3, "row x SEQ");
    matrix_case(9, 9, "signed x signed");

    // TEST 3: Extremes
    // All -128: every element is 4 * 16384 = 65536. All 127: 4 * 16129 = 64516.
    // Mixed -128 and 127: 4 * -16256 = -65024.
    $display("TEST 3: Extremes");
    matrix_case(7, 7, "all -128");
    matrix_case(8, 8, "all 127");
    matrix_case(7, 8, "-128 x 127");
    do_reset;
    load_mats(7, 7);
    calc_ref;
    if (c_exp[0] != 65536) begin
      $display("  FAIL: reference for all -128 = %0d, expected 65536", c_exp[0]);
      errors = errors + 1;
    end

    // TEST 4: drain_en wins over accum_en
    // After a full product, one cycle with drain_en and accum_en both high and ZERO data
    // on the buses: accum_en wins, so nothing is drained (the bottom row still holds row 3
    // of C) and no non-zero product is added (all skewed data has passed through the array
    // by then). Then four normal drains must still return rows 3, 2, 1, 0 in order.
    $display("TEST 4: accum_en wins over drain_en");
    do_reset;
    load_mats(3, 3);
    calc_ref;
    run_matmul(10, 1'b1);
    chk_row(3, "BOTH before");
    a_in     = 32'h00000000;
    b_in     = 32'h00000000;
    accum_en = 1;
    drain_en = 1;
    @(negedge clk);
    accum_en = 0;
    drain_en = 0;
    chk_row(3, "BOTH not drained");    // a drain would have moved row 2 down here
    drain_all("BOTH then drain");

    // TEST 5: Asynchronous reset during accumulation
    // ones x ones, reset asserted 1 ns after the negedge that follows cycle t = 7, while
    // accum_en would still be high. All bottom sums are non-zero before the reset.
    $display("TEST 5: Asynchronous reset during accumulation");
    do_reset;
    load_mats(1, 1);
    calc_ref;
    run_matmul(8, 1'b1);
    if (sum_out[19:0] === 20'd0 || sum_out[39:20] === 20'd0 ||
        sum_out[59:40] === 20'd0 || sum_out[79:60] === 20'd0) begin
      $display("  FAIL: ASYNC pre-check, bottom sums not all non-zero: %h", sum_out);
      errors = errors + 1;
    end
    accum_en = 1;
    a_in     = 32'h01010101;
    b_in     = 32'h01010101;
    #1;
    rst_n = 0;
    #1;
    chk_zero("ASYNC no clock");
    @(negedge clk);                    // held over a clock edge with accum_en high
    chk_zero("ASYNC held");
    rst_n    = 1;
    accum_en = 0;
    a_in     = 32'h00000000;
    b_in     = 32'h00000000;
    // Every PE (not only the bottom row) must be cleared: the four drains show rows 3..0
    for (di = 0; di < 4; di = di + 1) begin
      chk_zero("ASYNC rows");
      drain_once;
    end
    chk_zero("ASYNC rows end");
    // The array still works after the reset
    matrix_case(3, 2, "ASYNC then SEQ x I");

    // TEST 6: No skew
    // ones x ones with all lanes starting at t = 0: PE(i,j) sees only 4-|i-j| matching
    // pairs instead of 4. For row r the expected values are 4-|r-j|.
    $display("TEST 6: Without skew the result is wrong");
    do_reset;
    load_mats(1, 1);
    for (i = 0; i < 4; i = i + 1)
      for (k = 0; k < 4; k = k + 1)
        c_exp[i*4 + k] = 4 - ((i > k) ? (i - k) : (k - i));
    run_matmul(10, 1'b0);
    idle_garbage(2);
    drain_all("NO SKEW");
    // The right answer would be 4 everywhere, so the unskewed result must differ at the
    // corners (|i-j| = 3 gives 1)
    if (c_exp[3] != 1 || c_exp[12] != 1 || c_exp[0] != 4) begin
      $display("  FAIL: NO SKEW model values wrong");
      errors = errors + 1;
    end

    // TEST 7: Stop 1 cycle early
    // Accumulating for 9 cycles instead of 10 drops only the product of cycle t = 9,
    // which is A[3][3]*B[3][3] in PE(3,3). All other entries stay correct.
    $display("TEST 7: Accumulation stopped 1 cycle early");
    do_reset;
    load_mats(3, 3);
    calc_ref;
    c_exp[15] = c_exp[15] - A_m[15] * B_m[15];
    run_matmul(9, 1'b1);
    idle_garbage(2);
    chk_row(3, "EARLY row 3");
    drain_all("EARLY");
    // Control: the full 10 cycles give the full C[3][3]
    do_reset;
    load_mats(3, 3);
    calc_ref;
    run_matmul(10, 1'b1);
    if (c_exp[15] == c_exp[15] - A_m[15] * B_m[15]) begin
      $display("  FAIL: EARLY control, product A33*B33 is zero");
      errors = errors + 1;
    end
    chk_row(3, "EARLY control");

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
