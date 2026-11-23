// Purpose:
//   Verify the SIPO (serial_in_parallel_out) of ThomasDesign: a 16-byte buffer that is
//   loaded one byte per clock (shift_en) and then read out as four SKEWED lanes while a
//   4-bit compute cycle counter runs (compute_en). Both stream kinds are tested at the
//   same time with two DUTs: STREAM_KIND 0 (A rows) and STREAM_KIND 1 (B columns).
//
// What this testbench checks:
//   TEST 1: Reset clears the buffer, so all eight outputs are 0 (also after dirty data)
//   TEST 2: Loading 16 bytes: outputs follow a reference model after every shift, show
//           byte 1 on lane 0 after 16 shifts, and hold (counter stays 0) when idle
//   TEST 3: shift_en wins when shift_en and compute_en are both high (buffer shifts,
//           the compute counter is cleared and not incremented)
//   TEST 4: compute_en hands out the skewed A and B streams cycle by cycle
//           (cycles 0..6 carry data, 7..15 are zero, the 4-bit counter wraps at 16)
//   TEST 5: 17 shifts push byte 1 out of the buffer
//   TEST 6: Edge values 127, -128, -1, 0 keep their sign through load and compute
//   TEST 7: Asynchronous reset during compute clears the buffer immediately
//   TEST 8: A partial second load keeps the older bytes shifted down; a full second
//           load holds no data from the first one and restarts the compute counter
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs serial_in_parallel_out.v in the compile list.
//   - ThomasDesign behaviour: the lane outputs are combinational from the buffer and the
//     compute counter. They are NOT gated by compute_en and the buffer is NOT dumped or
//     cleared by compute. compute_en only increments the counter, shift_en clears it.
//   - A lane r shows A[r][t-r] for r <= t <= r+3, B lane c shows B[t-c][c] for
//     c <= t <= c+3, where t is the compute cycle and the matrix is row-major in the buffer.
//   - Inputs are driven at negedge clk, outputs are sampled STEP/4 after that negedge.
`timescale 1ns / 1ps
module serial_in_parallel_out_tb;
`define STEP 20

  // Declare inputs
  reg               clk;
  reg               rst_n;           // active-low asynchronous reset
  reg               shift_en;
  reg               compute_en;
  reg signed [7:0]  serial_in;

  // Declare outputs: a* = STREAM_KIND 0 (A rows), b* = STREAM_KIND 1 (B columns)
  wire signed [7:0] a0, a1, a2, a3;
  wire signed [7:0] b0, b1, b2, b3;

  // Variables for loop and error counting
  integer i;
  integer k;
  integer errors;
  integer mi;                        // loop variable used only by the model tasks

  // Reference model: the 16-byte buffer (row-major matrix) and the compute counter
  reg [7:0] mdl [0:15];
  integer   mcyc;
  reg [7:0] ea0, ea1, ea2, ea3;      // expected A lanes
  reg [7:0] eb0, eb1, eb2, eb3;      // expected B lanes

  // Instantiate DUTs (Design under Test)
  serial_in_parallel_out #(.STREAM_KIND(0)) dut_a (
    .clk            (clk),
    .rst_n          (rst_n),
    .shift_en       (shift_en),
    .compute_en     (compute_en),
    .serial_in      (serial_in),
    .parallel_out_0 (a0),
    .parallel_out_1 (a1),
    .parallel_out_2 (a2),
    .parallel_out_3 (a3)
  );

  serial_in_parallel_out #(.STREAM_KIND(1)) dut_b (
    .clk            (clk),
    .rst_n          (rst_n),
    .shift_en       (shift_en),
    .compute_en     (compute_en),
    .serial_in      (serial_in),
    .parallel_out_0 (b0),
    .parallel_out_1 (b1),
    .parallel_out_2 (b2),
    .parallel_out_3 (b3)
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
  // dat_byte: distinct non-trivial byte for load index n (n = 1..17 are all different)
  function [7:0] dat_byte;
    input integer n;
    begin
      dat_byte = n * 17 + 9;
    end
  endfunction

  // dat_inv: second data set, the bitwise inverse of dat_byte
  function [7:0] dat_inv;
    input integer n;
    begin
      dat_inv = ~(n * 17 + 9);
    end
  endfunction

  // ev_byte: edge values in the order 7F, 80, FF, 00 for load index n = 1..16
  function [7:0] ev_byte;
    input integer n;
    begin
      case ((n - 1) % 4)
        0:       ev_byte = 8'h7F;
        1:       ev_byte = 8'h80;
        2:       ev_byte = 8'hFF;
        default: ev_byte = 8'h00;
      endcase
    end
  endfunction

  // Reference model
  // Buffer and counter cleared
  task m_reset;
    begin
      for (mi = 0; mi < 16; mi = mi + 1)
        mdl[mi] = 8'h00;
      mcyc = 0;
    end
  endtask

  // Serial load: everything moves down one place, the new byte enters at [15], counter 0
  task m_shift;
    input [7:0] v;
    begin
      for (mi = 0; mi < 15; mi = mi + 1)
        mdl[mi] = mdl[mi + 1];
      mdl[15] = v;
      mcyc = 0;
    end
  endtask

  // One compute clock: the 4-bit counter advances, the buffer is untouched
  task m_comp;
    begin
      mcyc = (mcyc + 1) % 16;
    end
  endtask

  // Expected lane values for the current model state, written as matrix indexing:
  //   A lane r = A[r][mcyc - r],  B lane c = B[mcyc - c][c]  (window of 4 cycles)
  task m_expect;
    reg [7:0] ta [0:3];
    reg [7:0] tb [0:3];
    integer   r;
    begin
      for (r = 0; r < 4; r = r + 1) begin
        if ((mcyc >= r) && (mcyc - r < 4)) begin
          ta[r] = mdl[r * 4 + (mcyc - r)];
          tb[r] = mdl[(mcyc - r) * 4 + r];
        end else begin
          ta[r] = 8'h00;
          tb[r] = 8'h00;
        end
      end
      ea0 = ta[0]; ea1 = ta[1]; ea2 = ta[2]; ea3 = ta[3];
      eb0 = tb[0]; eb1 = tb[1]; eb2 = tb[2]; eb3 = tb[3];
    end
  endtask

  // Loading and running
  // Reset for two clock cycles; returns at a negedge with an empty buffer.
  task do_reset;
    begin
      rst_n      = 0;
      shift_en   = 0;
      compute_en = 0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
      m_reset;
    end
  endtask

  // One serial load clock
  task load_byte;
    input [7:0] v;
    begin
      shift_en   = 1;
      compute_en = 0;
      serial_in  = v;
      @(negedge clk);
      shift_en = 0;
      m_shift(v);
    end
  endtask

  // Wait n idle clocks (no enables)
  task idle;
    input integer n;
    begin
      shift_en   = 0;
      compute_en = 0;
      repeat (n) @(negedge clk);
    end
  endtask

  // Checkers
  // Compare both DUTs (sampled now) with the reference model
  task chk_model;
    input [8*20-1:0] name;
    begin
      m_expect;
      if (a0 !== ea0 || a1 !== ea1 || a2 !== ea2 || a3 !== ea3) begin
        $display("  FAIL: %0s A out = %h %h %h %h, expected %h %h %h %h (cycle %0d)", name,
                 a0, a1, a2, a3, ea0, ea1, ea2, ea3, mcyc);
        errors = errors + 1;
      end
      if (b0 !== eb0 || b1 !== eb1 || b2 !== eb2 || b3 !== eb3) begin
        $display("  FAIL: %0s B out = %h %h %h %h, expected %h %h %h %h (cycle %0d)", name,
                 b0, b1, b2, b3, eb0, eb1, eb2, eb3, mcyc);
        errors = errors + 1;
      end
    end
  endtask

  // Compare the A lanes with four literal bytes
  task chk_a;
    input [7:0]      e0;
    input [7:0]      e1;
    input [7:0]      e2;
    input [7:0]      e3;
    input [8*20-1:0] name;
    begin
      if (a0 !== e0 || a1 !== e1 || a2 !== e2 || a3 !== e3) begin
        $display("  FAIL: %0s A out = %h %h %h %h, expected %h %h %h %h", name,
                 a0, a1, a2, a3, e0, e1, e2, e3);
        errors = errors + 1;
      end
    end
  endtask

  // Compare the B lanes with four literal bytes
  task chk_b;
    input [7:0]      e0;
    input [7:0]      e1;
    input [7:0]      e2;
    input [7:0]      e3;
    input [8*20-1:0] name;
    begin
      if (b0 !== e0 || b1 !== e1 || b2 !== e2 || b3 !== e3) begin
        $display("  FAIL: %0s B out = %h %h %h %h, expected %h %h %h %h", name,
                 b0, b1, b2, b3, e0, e1, e2, e3);
        errors = errors + 1;
      end
    end
  endtask

  // Sample the outputs STEP/4 after a negedge and compare with the model
  task look;
    input [8*20-1:0] name;
    begin
      shift_en   = 0;
      compute_en = 0;
      #(`STEP/4);
      chk_model(name);
    end
  endtask

  // One compute clock (compute_en high, shift_en low): the outputs of the current
  // cycle are checked against the model, then the counter advances at the clock edge.
  // The caller checks literals right after this task through the sampled lanes of the
  // cycle that was just shown (see sa0..sb3).
  reg [7:0] sa0, sa1, sa2, sa3, sb0, sb1, sb2, sb3;
  task comp_step;
    input [8*20-1:0] name;
    begin
      shift_en   = 0;
      compute_en = 1;
      #(`STEP/4);
      sa0 = a0; sa1 = a1; sa2 = a2; sa3 = a3;
      sb0 = b0; sb1 = b1; sb2 = b2; sb3 = b3;
      chk_model(name);
      m_comp;
      @(negedge clk);
    end
  endtask

  // Literal checks on the lanes captured by comp_step
  task chk_sa;
    input [7:0]      e0;
    input [7:0]      e1;
    input [7:0]      e2;
    input [7:0]      e3;
    input [8*20-1:0] name;
    begin
      if (sa0 !== e0 || sa1 !== e1 || sa2 !== e2 || sa3 !== e3) begin
        $display("  FAIL: %0s A out = %h %h %h %h, expected %h %h %h %h", name,
                 sa0, sa1, sa2, sa3, e0, e1, e2, e3);
        errors = errors + 1;
      end
    end
  endtask

  task chk_sb;
    input [7:0]      e0;
    input [7:0]      e1;
    input [7:0]      e2;
    input [7:0]      e3;
    input [8*20-1:0] name;
    begin
      if (sb0 !== e0 || sb1 !== e1 || sb2 !== e2 || sb3 !== e3) begin
        $display("  FAIL: %0s B out = %h %h %h %h, expected %h %h %h %h", name,
                 sb0, sb1, sb2, sb3, e0, e1, e2, e3);
        errors = errors + 1;
      end
    end
  endtask

  // Load 16 bytes of data set 1 (dat_byte 1..16)
  task load16;
    begin
      for (k = 1; k <= 16; k = k + 1)
        load_byte(dat_byte(k));
    end
  endtask

  initial begin
    errors = 0;
    m_reset;

    // Initialize inputs
    rst_n      = 0;
    shift_en   = 0;
    compute_en = 0;
    serial_in  = 8'h00;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // The buffer is 0 after reset, so every lane is 0 whatever the compute cycle.
    $display("TEST 1: Reset");
    rst_n = 1;
    look("RESET idle");
    chk_a(8'h00, 8'h00, 8'h00, 8'h00, "RESET idle");
    chk_b(8'h00, 8'h00, 8'h00, 8'h00, "RESET idle");
    @(negedge clk);
    for (i = 0; i < 8; i = i + 1)      // counter runs, buffer is empty: still all zero
      comp_step("RESET compute");
    compute_en = 0;
    load_byte(8'hFF);                  // dirty the buffer, then reset again
    load_byte(8'hEE);
    do_reset;
    look("RESET after data");
    chk_a(8'h00, 8'h00, 8'h00, 8'h00, "RESET after data");
    chk_b(8'h00, 8'h00, 8'h00, 8'h00, "RESET after data");

    // TEST 2: Loading 16 bytes
    // After s shifts buffer[j] = byte (s-15+j), 0 if that index is below 1. At compute
    // cycle 0 only lane 0 is active and shows buffer[0], so it is 0 until the 16th
    // shift and then byte 1 (for both stream kinds).
    $display("TEST 2: Load 16 bytes");
    do_reset;
    for (i = 1; i <= 16; i = i + 1) begin
      load_byte(dat_byte(i));
      look("LOAD model");
      if (i == 15) chk_a(8'h00, 8'h00, 8'h00, 8'h00, "LOAD s=15");
      if (i == 15) chk_b(8'h00, 8'h00, 8'h00, 8'h00, "LOAD s=15");
      if (i == 16) chk_a(dat_byte(1), 8'h00, 8'h00, 8'h00, "LOAD s=16");
      if (i == 16) chk_b(dat_byte(1), 8'h00, 8'h00, 8'h00, "LOAD s=16");
    end
    idle(5);                           // buffer and counter hold when idle
    look("LOAD hold");
    chk_a(dat_byte(1), 8'h00, 8'h00, 8'h00, "LOAD hold");
    chk_b(dat_byte(1), 8'h00, 8'h00, 8'h00, "LOAD hold");

    // TEST 3: shift_en wins over compute_en
    // Buffer holds d1..d16 at cycle 0. One clock with both enables high and serial_in = X.
    // At the edge the buffer must shift (d2..d16, X) and the counter must stay at 0.
    $display("TEST 3: shift_en wins");
    shift_en   = 1;
    compute_en = 1;
    serial_in  = 8'hC7;
    #(`STEP/4);
    chk_model("BOTH before edge");
    @(negedge clk);
    shift_en   = 0;
    compute_en = 0;
    m_shift(8'hC7);
    look("BOTH after edge");
    chk_a(dat_byte(2), 8'h00, 8'h00, 8'h00, "BOTH after edge");
    chk_b(dat_byte(2), 8'h00, 8'h00, 8'h00, "BOTH after edge");
    // Next compute clock shows cycle 0, then cycle 1 (counter did not advance during BOTH)
    comp_step("BOTH cycle 0");
    chk_sa(dat_byte(2), 8'h00, 8'h00, 8'h00, "BOTH cycle 0");
    comp_step("BOTH cycle 1");
    chk_sa(dat_byte(3), dat_byte(6), 8'h00, 8'h00, "BOTH cycle 1");
    chk_sb(dat_byte(6), dat_byte(3), 8'h00, 8'h00, "BOTH cycle 1");
    compute_en = 0;

    // TEST 4: compute_en hands out the skewed streams
    // Buffer d1..d16 (row-major 4x4 matrix with element (r,c) = d(4r+c+1)).
    // A lane r = A[r][t-r], B lane c = B[t-c][c]. Then zeros until the 4-bit counter wraps.
    $display("TEST 4: Compute hands out skewed A and B streams, then zeros");
    do_reset;
    load16;
    comp_step("COMP t0");
    chk_sa(dat_byte(1), 8'h00,        8'h00,         8'h00,         "COMP t0");
    chk_sb(dat_byte(1), 8'h00,        8'h00,         8'h00,         "COMP t0");
    comp_step("COMP t1");
    chk_sa(dat_byte(2), dat_byte(5),  8'h00,         8'h00,         "COMP t1");
    chk_sb(dat_byte(5), dat_byte(2),  8'h00,         8'h00,         "COMP t1");
    comp_step("COMP t2");
    chk_sa(dat_byte(3), dat_byte(6),  dat_byte(9),   8'h00,         "COMP t2");
    chk_sb(dat_byte(9), dat_byte(6),  dat_byte(3),   8'h00,         "COMP t2");
    comp_step("COMP t3");
    chk_sa(dat_byte(4), dat_byte(7),  dat_byte(10),  dat_byte(13),  "COMP t3");
    chk_sb(dat_byte(13), dat_byte(10), dat_byte(7),  dat_byte(4),   "COMP t3");
    comp_step("COMP t4");
    chk_sa(8'h00,       dat_byte(8),  dat_byte(11),  dat_byte(14),  "COMP t4");
    chk_sb(8'h00,       dat_byte(14), dat_byte(11),  dat_byte(8),   "COMP t4");
    comp_step("COMP t5");
    chk_sa(8'h00,       8'h00,        dat_byte(12),  dat_byte(15),  "COMP t5");
    chk_sb(8'h00,       8'h00,        dat_byte(15),  dat_byte(12),  "COMP t5");
    comp_step("COMP t6");
    chk_sa(8'h00,       8'h00,        8'h00,         dat_byte(16),  "COMP t6");
    chk_sb(8'h00,       8'h00,        8'h00,         dat_byte(16),  "COMP t6");
    for (i = 7; i < 16; i = i + 1) begin
      comp_step("COMP zeros");
      chk_sa(8'h00, 8'h00, 8'h00, 8'h00, "COMP zeros A");
      chk_sb(8'h00, 8'h00, 8'h00, 8'h00, "COMP zeros B");
    end
    comp_step("COMP wrap t16");        // 4-bit counter wraps to cycle 0 (buffer not cleared)
    chk_sa(dat_byte(1), 8'h00, 8'h00, 8'h00, "COMP wrap");
    chk_sb(dat_byte(1), 8'h00, 8'h00, 8'h00, "COMP wrap");
    compute_en = 0;
    idle(3);                           // counter holds when compute_en is low
    look("COMP idle");

    // TEST 5: 17 shifts
    // The 17th shift pushes byte 1 out; buffer = d2..d17, so lane 0 at cycle 0 is d2.
    $display("TEST 5: 17 shifts push byte 0 out");
    do_reset;
    for (k = 1; k <= 17; k = k + 1)
      load_byte(dat_byte(k));
    look("17 SHIFTS");
    chk_a(dat_byte(2), 8'h00, 8'h00, 8'h00, "17 SHIFTS");
    chk_b(dat_byte(2), 8'h00, 8'h00, 8'h00, "17 SHIFTS");
    for (i = 0; i < 7; i = i + 1)
      comp_step("17 SHIFTS stream");
    chk_sa(8'h00, 8'h00, 8'h00, dat_byte(17), "17 SHIFTS last");
    chk_sb(8'h00, 8'h00, 8'h00, dat_byte(17), "17 SHIFTS last");
    compute_en = 0;

    // TEST 6: Edge values keep their sign
    // Bytes 7F, 80, FF, 00 repeated: matrix row 0 is 7F 80 FF 00, so lane 0 of the
    // A stream shows 7F, 80, FF, 00 in cycles 0..3.
    $display("TEST 6: Edge values 127, -128, -1, 0");
    do_reset;
    for (k = 1; k <= 16; k = k + 1)
      load_byte(ev_byte(k));
    comp_step("EDGE t0");
    if (!($signed(sa0) > 0)) begin
      $display("  FAIL: EDGE sign wrong at t0: %0d", $signed(sa0));
      errors = errors + 1;
    end
    chk_sa(8'h7F, 8'h00, 8'h00, 8'h00, "EDGE t0");
    comp_step("EDGE t1");
    if (!($signed(sa0) < 0) || !($signed(sa1) > 0)) begin
      $display("  FAIL: EDGE sign wrong at t1: %0d %0d", $signed(sa0), $signed(sa1));
      errors = errors + 1;
    end
    chk_sa(8'h80, 8'h7F, 8'h00, 8'h00, "EDGE t1");
    comp_step("EDGE t2");
    if (!($signed(sa0) < 0) || !($signed(sa1) < 0)) begin
      $display("  FAIL: EDGE sign wrong at t2: %0d %0d", $signed(sa0), $signed(sa1));
      errors = errors + 1;
    end
    chk_sa(8'hFF, 8'h80, 8'h7F, 8'h00, "EDGE t2");
    comp_step("EDGE t3");
    chk_sa(8'h00, 8'hFF, 8'h80, 8'h7F, "EDGE t3");
    for (i = 4; i < 7; i = i + 1)
      comp_step("EDGE rest");
    compute_en = 0;

    // TEST 7: Asynchronous reset during compute
    // compute_en stays high; reset is asserted 1 ns after a negedge, long before the next
    // clock edge. The buffer is cleared immediately, so every lane reads 0 at once.
    $display("TEST 7: Asynchronous reset during compute");
    do_reset;
    load16;
    comp_step("ASYNC pre 0");
    comp_step("ASYNC pre 1");
    comp_step("ASYNC pre 2");
    chk_sa(dat_byte(3), dat_byte(6), dat_byte(9), 8'h00, "ASYNC pre 2");
    #1;
    rst_n = 0;
    #1;
    m_reset;
    chk_model("ASYNC no clock");
    chk_a(8'h00, 8'h00, 8'h00, 8'h00, "ASYNC no clock");
    chk_b(8'h00, 8'h00, 8'h00, 8'h00, "ASYNC no clock");
    @(negedge clk);                    // reset held over a clock edge
    rst_n = 1;
    compute_en = 0;
    for (i = 0; i < 8; i = i + 1) begin
      comp_step("ASYNC after");
      chk_sa(8'h00, 8'h00, 8'h00, 8'h00, "ASYNC after A");
      chk_sb(8'h00, 8'h00, 8'h00, 8'h00, "ASYNC after B");
    end
    compute_en = 0;

    // TEST 8: Second load after a full compute
    // (a) A 6-byte load after a full compute: the older bytes shift down (buffer = d7..d16,
    //     inv1..inv6), the counter restarts at 0, so lane 0 shows d7 at cycle 0.
    // (b) A full 16-byte load of a different data set shows only the new data and
    //     the counter again restarts at cycle 0 (no leftover of the first load).
    $display("TEST 8: Second load holds no data from the first load");
    do_reset;
    load16;
    for (i = 0; i < 10; i = i + 1)
      comp_step("SECOND dump 1");
    compute_en = 0;
    for (k = 1; k <= 6; k = k + 1)
      load_byte(dat_inv(k));
    look("SECOND a");
    chk_a(dat_byte(7), 8'h00, 8'h00, 8'h00, "SECOND a t0");
    comp_step("SECOND a t0");
    comp_step("SECOND a t1");
    chk_sa(dat_byte(8), dat_byte(11), 8'h00, 8'h00, "SECOND a t1");
    compute_en = 0;
    for (k = 1; k <= 16; k = k + 1)
      load_byte(dat_inv(k));
    look("SECOND b");
    chk_a(dat_inv(1), 8'h00, 8'h00, 8'h00, "SECOND b first");
    chk_b(dat_inv(1), 8'h00, 8'h00, 8'h00, "SECOND b first");
    for (i = 0; i < 7; i = i + 1) begin
      comp_step("SECOND b stream");
      if (i == 3) begin
        chk_sa(dat_inv(4), dat_inv(7), dat_inv(10), dat_inv(13), "SECOND b t3 A");
        chk_sb(dat_inv(13), dat_inv(10), dat_inv(7), dat_inv(4), "SECOND b t3 B");
      end
    end
    chk_sa(8'h00, 8'h00, 8'h00, dat_inv(16), "SECOND b last");
    chk_sb(8'h00, 8'h00, 8'h00, dat_inv(16), "SECOND b last");
    compute_en = 0;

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
