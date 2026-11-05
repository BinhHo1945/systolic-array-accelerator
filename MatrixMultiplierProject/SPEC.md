# 4×4 Buffered Systolic Matrix-Multiplier ASIC Specification

## 1. Purpose

This ASIC performs one unsigned 4×4 matrix multiplication:

```text
O = A × B
```

`A`, `B`, and `O` are 4×4 matrices of 8-bit unsigned values. The array uses
skewed serial input streams, a 4×4 systolic PE grid, and a serialized
8-bit output stream.

The implementation is synchronous. All state changes described below occur on
the rising edge of `clk`.

## 2. External Interface

The original port list omits a clock. A synchronous ASIC requires one, so
`clk` is included here as an assumed required input.

| Signal | Direction | Width | Description |
|---|---:|---:|---|
| `clk` | input | 1 | Rising-edge clock. |
| `matrixAInput` | input | 8 | Serial A-stream word. |
| `matrixBInput` | input | 8 | Serial B-stream word. |
| `biasValue` | input | 20 | Signed bias shared by all four post-processors. Hold stable while running. |
| `quantizationShift` | input | 2 | Unsigned power-of-two right-shift amount for post-processing. Hold stable while running. |
| `matrixOOutput` | output | 8 | Serial O-stream word. |
| `resetInvertedInput` | input | 1 | Reset control. Per the requested behavior, `1` asserts reset and `0` starts/continues operation. |

`resetInvertedInput` is an awkward name for the stated active-high behavior.
For a new interface, prefer either `reset` for active-high reset or `reset_n`
for active-low reset. This specification preserves the requested behavior:
**high means reset; low means run**.

There is no `outputValid`, `busy`, `done`, or input-valid port in the stated
interface. Therefore, the environment must supply inputs and sample outputs
at the fixed schedule in this document. Adding `outputValid` and `done` is
strongly recommended for integration and verification.

## 3. Numeric Format and Quantization

- `A` and `B` elements are unsigned 8-bit integers (`0` through `255`).
- Each PE product is unsigned 16 bits:

  ```text
  product = sampled_A_input × sampled_B_input
  ```

- Each PE accumulator is unsigned 20 bits.

  The maximum exact 4-term dot product is:

  ```text
  4 × 255 × 255 = 260,100
  ```

  This needs 18 bits, so a 20-bit accumulator provides margin.

- Each output lane is combinationally post-processed using a signed 20-bit
  `bias_value` and a two-bit `quantization_shift`:

  ```text
  biased = accumulator + bias_value
  relu = max(biased, 0)
  scaled = relu >>> quantization_shift
  quantized_output = min(scaled, 127)
  ```

  The four post-processors sit between the bottom PE row and the output shift
  buffer. Their values are captured only on accumulator-drain edges, so the
  fixed schedule is unchanged.

## 4. Internal Architecture

The ASIC contains:

- One **top input shift buffer** with four 8-bit registers. It receives the
  serial B stream and supplies the top boundary of the PE grid.
- One **left input shift buffer** with four 8-bit registers. It receives the
  serial A stream and supplies the left boundary of the PE grid.
- One **output shift buffer** with four 8-bit registers. It is loaded in
  parallel from the quantized bottom PE row and shifts one word at a time to
  `matrixOOutput`.
- Sixteen PEs arranged as four rows by four columns.
- Four combinational post-processors between the bottom PE row and the output
  shift buffer. Each adds the shared bias, applies ReLU and the configured
  right shift, then saturates to signed 8-bit range.
- An internal controller/FSM that generates buffer-shift, compute, accumulator
  shift, clear, and output-shift enables.

The buffers are indexed `0` through `3`. Serial input enters at index `3` and
shifts toward index `0`. After four shifts, the word inserted first appears at
index `0`.

## 5. Processing Element Definition

Each PE contains:

- `compute_enable` input flag.
- `accumulator_shift_enable` input flag.
- `clear` input flag.
- 8-bit A input and 8-bit A output.
- 8-bit B input and 8-bit B output.
- 8-bit A register.
- 8-bit B register.
- Unsigned 8×8 multiplier with a 16-bit result.
- Unsigned 20-bit accumulator register and accumulator output.

Each PE therefore has 36 bits of sequential storage:

```text
20-bit accumulator + 8-bit A register + 8-bit B register = 36 bits
```

For PE `(row, column)`, during a compute edge:

```text
if column == 0:
    A_input = left_buffer[row]
else:
    A_input = A_register of PE(row, column - 1)

if row == 0:
    B_input = top_buffer[column]
else:
    B_input = B_register of PE(row - 1, column)
```

When `compute_enable` is asserted at a rising edge, every PE performs:

```text
A_register   <= A_input
B_register   <= B_input
accumulator  <= accumulator + (A_input × B_input)
```

All rightward/downward transfer is therefore one clock hop per PE compute
cycle. A PE must read the **previous** values of its neighbors' registers;
nonblocking sequential assignments naturally implement this behavior.

When `accumulator_shift_enable` is asserted, compute is disabled. Accumulator
values shift down by one PE row:

```text
PE(0, column).accumulator <= 0
PE(row, column).accumulator <= PE(row - 1, column).accumulator   for row = 1..3
```

At that same edge, the pre-shift accumulators from `PE(3, column)` pass through
the quantizers and load the four output-buffer registers in parallel.

## 6. Reset Behavior

While `resetInvertedInput = 1`:

- All PE `clear` inputs are asserted.
- All A registers, B registers, and accumulators clear to zero.
- All three buffers clear to zero.
- `compute_enable`, `accumulator_shift_enable`, and output-shift enables are
  deasserted.
- The controller returns to its initial state.

After reset is deasserted (`resetInvertedInput = 0`), the controller begins a
new fixed 4×4 multiplication sequence at the next rising edge.

## 7. Skewed Input Schedule

The input data must be skewed so that the operands for each dot-product term
meet in the correct PE. There are ten PE compute cycles, numbered `t = 0…9`:

```text
4 rows + 4 shared dimension values + 4 columns - 2 = 10 PE cycles
```

Before PE compute cycle `t`, the buffers must contain:

```text
left_buffer[row] = A[row][t - row]       when 0 <= t - row < 4; otherwise 0
top_buffer[column] = B[t - column][column] when 0 <= t - column < 4; otherwise 0
```

This is the triangularly skewed input wave. The number of non-zero-source
matrix values in each stream vector is:

| PE cycle `t` | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Matrix-sourced values per stream | 1 | 2 | 3 | 4 | 3 | 2 | 1 | 0 | 0 | 0 |

All remaining positions are explicitly zero-filled. The three all-zero vectors
at the end are required to flush the final operands through to the lower-right
PE.

### Serial buffer loading

Each skewed vector is loaded over four serial-shift edges. On serial slot `s`
(`0…3`), the environment presents:

```text
matrixAInput = A[s][t - s]       if 0 <= t - s < 4; otherwise 8'h00
matrixBInput = B[t - s][s]       if 0 <= t - s < 4; otherwise 8'h00
```

Both input buffers shift on the same edge. The first word of a vector enters
the buffer tail first; after four shifts, buffer indexes `0…3` are aligned to
PE rows/columns `0…3`.

## 8. Input/Compute Overlap Optimization

The first skewed vector requires four serial-load cycles before the first PE
clock. After that, the first serial word of the *next* vector is shifted in at
the same rising edge as the current PE compute cycle:

```text
At a compute+load edge:
1. Every PE samples the old, complete input buffers and advances/accumulates.
2. The input buffers simultaneously shift, inserting serial slot 0 for the
   next skewed vector.
```

The remaining serial slots 1, 2, and 3 of that next vector are loaded on the
following three edges. This is safe only if the PE boundary inputs sample the
pre-edge buffer contents. In RTL, use clearly defined nonblocking register
updates or an equivalent two-phase implementation.

### Fixed clock schedule for one 4×4 operation

`t` below is the PE-cycle number, not an external clock count.

| Clock edge | Action |
|---:|---|
| 0–3 | Serially load all four slots of skewed vector `t=0`. |
| 4 | Compute PE cycle `t=0`; simultaneously load serial slot 0 for vector `t=1`. |
| 5–7 | Load serial slots 1–3 for vector `t=1`. |
| 8 | Compute `t=1`; simultaneously load serial slot 0 for vector `t=2`. |
| … | Repeat the same four-edge pattern. |
| 36 | Compute `t=8`; simultaneously load slot 0 for vector `t=9`. |
| 37–39 | Load serial slots 1–3 for vector `t=9`. |
| 40 | Compute final PE cycle `t=9`; no following input load is needed. |

The input-and-compute portion therefore consumes **41 clock edges** (0 through
40). It includes 40 serial input shifts per stream and 10 PE compute cycles.

## 9. Output Shift and Serialization Schedule

After the final compute cycle, the completed accumulator matrix is still
distributed across the PE grid. The result is drained bottom row first.

1. Assert `accumulator_shift_enable` for all PEs.
   - The prior bottom PE row is quantized and loaded into the output buffer in
     parallel.
   - Accumulators shift down one PE row.
   - The first emitted row is `O[3][0..3]`.
2. On each output-shift edge, present the pre-edge value of
   `output_buffer[0]` on `matrixOOutput`, then shift the output buffer toward
   index 0.
3. After the fourth word of a row is emitted, assert
   `accumulator_shift_enable` on that same edge to load the next result row.
   This overlaps the last serial word of one row with the parallel capture of
   the next row.
4. Repeat until rows `O[3]`, `O[2]`, `O[1]`, and `O[0]` have been emitted.

The 16 output words appear in this order:

```text
O[3][0], O[3][1], O[3][2], O[3][3],
O[2][0], O[2][1], O[2][2], O[2][3],
O[1][0], O[1][1], O[1][2], O[1][3],
O[0][0], O[0][1], O[0][2], O[0][3]
```

The output phase occupies 17 edges:

| Clock edge | Action |
|---:|---|
| 41 | Shift accumulators down; capture quantized row `O[3]` into the output buffer. |
| 42–44 | Emit `O[3][0..2]`. |
| 45 | Emit `O[3][3]` and simultaneously capture row `O[2]`. |
| 46–48 | Emit `O[2][0..2]`. |
| 49 | Emit `O[2][3]` and simultaneously capture row `O[1]`. |
| 50–52 | Emit `O[1][0..2]`. |
| 53 | Emit `O[1][3]` and simultaneously capture row `O[0]`. |
| 54–57 | Emit `O[0][0..3]`. |

One complete operation therefore takes **58 active clock edges** after reset is
released: 41 input/compute edges plus 17 output edges.

## 10. Control-Signal Timing Rule

Control signals must be stable for setup and hold around the rising edge on
which they take effect. The controller can implement them as combinational FSM
outputs for the current state, or it can register them one edge earlier. The
essential observable behavior is:

- `clear` takes effect on the edge where it is asserted.
- `compute_enable` takes effect on the edge where it is asserted.
- `accumulator_shift_enable` takes effect on the edge where it is asserted.
- `compute_enable` and `accumulator_shift_enable` are mutually exclusive.
- An output-buffer read/shift and the next accumulator-row capture may share
  an edge only when the output port exposes the buffer's pre-edge value and the
  buffer loads its replacement at that edge.

## 11. Verification Requirements

At minimum, the RTL testbench should verify:

- Reset clears all PE and buffer state.
- The skew schedule inserts the expected zero fills and triangular input wave.
- A and B advance exactly one PE hop per compute edge.
- Every PE receives the correct four non-zero dot-product terms.
- The final 20-bit accumulator matrix equals an ordinary unsigned 4×4 matrix
  multiplication result.
- Post-processing correctly applies signed bias, ReLU, configured right shift,
  and saturation before serialization.
- Output word order is bottom row to top row, left to right within each row.
- The compute/load and output/accumulator-shift overlap edges preserve both
  operations' intended pre-edge data.
