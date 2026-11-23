// Purpose:
//   Verify the skew_network: lane 0 is a straight wire, lane k (k = 1..3) is a
//   k-clock delay line. A history of the applied input vectors is used as the
//   reference model.
//
// What this testbench checks:
//   TEST 1: Reset clears the output
//   TEST 2: Four distinct vectors followed by zeros come out as a staircase
//           (lane 0 same cycle, lane k k cycles late) and the pipeline flushes to 0
//   TEST 3: A constant held on all lanes settles to out = in after 3 cycles
//           (patterns: distinct lanes, 0x7F, 0x80, 0xFF/0x00)
//   TEST 4: Asynchronous reset clears lanes 1-3 but lane 0 stays combinational
//
// Clock:
//   50 MHz, period = 20 ns (STEP = 20).
//
// Notes:
//   - Needs skew_network.v and shift_register.v in the compile list.
//   - Inputs are driven at negedge clk. Outputs are sampled STEP/4 after that negedge, which
//     is before the next capture edge, so lane k shows the vector applied k cycles earlier.
`timescale 1ns / 1ps
module skew_network_tb;
`define STEP 20

  // Declare inputs
  reg         clk;
  reg         rst_n;               // active-low asynchronous reset
  reg  [31:0] in_bus;              // {in3, in2, in1, in0}

  // Declare outputs
  wire [31:0] out_bus;             // {out3, out2, out1, out0}

  // Variables for loop and error counting
  integer i;
  integer k;
  integer errors;
  integer step_n;                  // number of vectors pushed since reset

  // Reference model: history of every vector applied since reset
  reg [31:0] hist [0:63];
  reg [31:0] last_out;             // out_bus as sampled by the last push_vec
  reg [31:0] tmp;
  reg [7:0]  e;

  // Constants
  localparam [31:0] V0 = 32'h44332211;
  localparam [31:0] V1 = 32'h88776655;
  localparam [31:0] V2 = 32'hCCBBAA99;
  localparam [31:0] V3 = 32'h10FFEEDD;

  // Instantiate DUT (Design under Test)
  // ThomasDesign uses flattened scalar ports; the testbench keeps its packed buses and
  // slices them here: lane k = bits [8k+7:8k].
  skew_network dut (
    .clk   (clk),
    .rst_n (rst_n),
    .in_0  (in_bus[7:0]),
    .in_1  (in_bus[15:8]),
    .in_2  (in_bus[23:16]),
    .in_3  (in_bus[31:24]),
    .out_0 (out_bus[7:0]),
    .out_1 (out_bus[15:8]),
    .out_2 (out_bus[23:16]),
    .out_3 (out_bus[31:24])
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
  // Reset for two clock cycles; returns at a negedge. Restarts the history.
  task do_reset;
    begin
      rst_n = 0;
      @(negedge clk);
      @(negedge clk);
      rst_n = 1;
      step_n = 0;
    end
  endtask

  // Checkers
  // Out bus must equal the expected 32-bit word
  task chk_bus;
    input [31:0]     actual;
    input [31:0]     exp;
    input [8*20-1:0] name;
    begin
      if (actual !== exp) begin
        $display("FAIL: %0s out = %h, expected %h", name, actual, exp);
        errors = errors + 1;
      end
    end
  endtask

  // Apply one vector for one clock and check all four lanes against the history.
  // Expected lane k = vector applied k steps ago (zero before the first vector).
  task push_vec;
    input [31:0]     v;
    input [8*20-1:0] name;
    integer lane;
    begin
      hist[step_n] = v;
      in_bus = v;
      #(`STEP/4);
      last_out = out_bus;
      for (lane = 0; lane < 4; lane = lane + 1) begin
        if (step_n - lane >= 0) begin
          tmp = hist[step_n - lane];
          e   = tmp[lane*8 +: 8];
        end else begin
          e = 8'h00;
        end
        if (out_bus[lane*8 +: 8] !== e) begin
          $display("  FAIL: %0s step %0d lane %0d = %h, expected %h", name, step_n, lane,
                   out_bus[lane*8 +: 8], e);
          errors = errors + 1;
        end
      end
      step_n = step_n + 1;
      @(negedge clk);
    end
  endtask

  // Hold one constant pattern on all lanes and check that the output equals the
  // input after 3 clocks (and is still equal 1 and 2 clocks later).
  task hold_case;
    input [31:0]     pattern;
    input [8*20-1:0] name;
    begin
      in_bus = pattern;
      repeat (3) @(negedge clk);
      #(`STEP/4);
      chk_bus(out_bus, pattern, name);
      @(negedge clk);
      #(`STEP/4);
      chk_bus(out_bus, pattern, name);
      @(negedge clk);
    end
  endtask

  initial begin
    errors = 0;
    step_n = 0;

    // Initialize inputs
    rst_n  = 0;
    in_bus = 32'h00000000;

    // Delay before starting simulation
    @(negedge clk);
    @(negedge clk);
    @(negedge clk);

    // TEST 1: Reset
    // (a) zero input: whole out_bus is zero.
    // (b) non-zero input after the pipeline was filled: lanes 1-3 are cleared,
    //     lane 0 is a wire, so it shows the input.
    $display("TEST 1: Reset");
    chk_bus(out_bus, 32'h00000000, "RESET zero in");
    rst_n = 1;
    push_vec(32'hF1E2D3C4, "FILL 1");
    push_vec(32'hA1B2C3D4, "FILL 2");
    push_vec(32'h91827364, "FILL 3");
    push_vec(32'h81726354, "FILL 4");
    in_bus = 32'hDEADBEEF;
    do_reset;
    chk_bus(out_bus[31:8], 24'h000000,   "RESET lanes 1-3");
    chk_bus(out_bus[7:0],  in_bus[7:0],  "RESET lane 0");

    // TEST 2: Staircase
    // V0..V3 are applied back to back, then zeros. The history model gives the
    // expected value of every lane at every step.
    $display("TEST 2: Staircase of four vectors");
    in_bus = 32'h00000000;
    do_reset;
    push_vec(V0, "STAIR V0");
    push_vec(V1, "STAIR V1");
    push_vec(V2, "STAIR V2");
    push_vec(V3, "STAIR V3");
    // Literal cross-check of the model at the diagonal: lane k carries V(3-k)
    chk_bus(last_out, {V0[31:24], V1[23:16], V2[15:8], V3[7:0]}, "STAIR diagonal");
    for (i = 0; i < 6; i = i + 1)
      push_vec(32'h00000000, "STAIR flush");
    chk_bus(out_bus, 32'h00000000, "STAIR flushed");

    // TEST 3: Constant on all lanes
    // First pattern is applied right after reset: lane k must still be zero until k
    // clock edges have passed, so lane 3 needs 3 edges; then the bus equals the input.
    $display("TEST 3: Constant pattern settles after 3 cycles");
    in_bus = 32'h00000000;
    do_reset;
    in_bus = 32'h04030201;
    @(negedge clk);
    #(`STEP/4);
    chk_bus(out_bus, 32'h00000201, "HOLD after 1");
    @(negedge clk);
    #(`STEP/4);
    chk_bus(out_bus, 32'h00030201, "HOLD after 2");
    @(negedge clk);
    #(`STEP/4);
    chk_bus(out_bus, 32'h04030201, "HOLD after 3");
    @(negedge clk);
    // pattern,      name
    hold_case(32'h04030201, "HOLD distinct");
    hold_case(32'h7F7F7F7F, "HOLD 0x7F");
    hold_case(32'h80808080, "HOLD 0x80");
    hold_case(32'hFF00FF00, "HOLD FF/00");
    hold_case(32'h00FF00FF, "HOLD 00/FF");

    // TEST 4: Asynchronous reset
    // Reset is asserted 1 ns after a negedge, well before the next clock edge.
    $display("TEST 4: Asynchronous reset");
    in_bus = 32'h8A7B6C5D;
    repeat (5) @(negedge clk);
    chk_bus(out_bus, 32'h8A7B6C5D, "ASYNC settled");
    #1;
    rst_n = 0;
    #1;
    chk_bus(out_bus[31:8], 24'h000000, "ASYNC lanes 1-3");
    chk_bus(out_bus[7:0],  8'h5D,      "ASYNC lane 0");
    @(negedge clk);                    // held over a clock edge
    chk_bus(out_bus[31:8], 24'h000000, "ASYNC held");
    chk_bus(out_bus[7:0],  8'h5D,      "ASYNC held lane 0");
    rst_n = 1;
    #1;
    chk_bus(out_bus[31:8], 24'h000000, "ASYNC released");
    repeat (4) @(negedge clk);         // pattern re-settles after release
    chk_bus(out_bus, 32'h8A7B6C5D, "ASYNC resettled");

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
