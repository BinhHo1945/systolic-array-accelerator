# 4x4 Buffered Systolic Matrix Multiplier

This is a strict Verilog-2001 implementation of the architecture in
`SPEC.md`.  The top-level module is `matrix_multiplier_4x4`; the shorter
`matrix_multiplier` module is a port-for-port wrapper.

The external reset is active high despite its inherited name:
`reset_inverted_input=1` clears all state and `0` runs one fixed operation.
Inputs are unsigned 8-bit values and accumulators are 20 bits. In addition to
the two serial operand inputs, the top level accepts a signed 20-bit
`bias_value` and a two-bit `quantization_shift`. The bias and shift remain
stable while reset is low; their values are captured only when each result row
is drained. Each output lane performs `raw + bias`, ReLU, right shift, and
signed-8-bit saturation (0 through 127 after ReLU).

## Clock schedule

After reset falls, there are 58 active clock edges:

- Edges 0–39 shift the ten four-word skewed vectors into both input buffers.
- Edges 4, 8, …, 40 compute the ten PE cycles.  Edges 4–36 overlap a compute
  edge with the first serial word of the next vector.
- Edges 41, 45, 49, and 53 drain accumulator rows and capture output rows.
- Edges 42–57 emit 16 bytes in O[3] through O[0] row order.

For row-major matrices containing 1 through 16, the initial skewed serial
pairs are `(A1,B1), (0,0), (0,0), (0,0), (A2,B5), (A5,B2), (0,0), (0,0)`.
Those values follow the conventional `A × B` data dependency; `B6` or `A6` in
the second vector would not implement ordinary matrix multiplication.

## Run the self-checking tests

```sh
make test
```

The suite covers every RTL module and checks reset, buffer ordering, fixed
controller timing, individual operand hops, all 16 PE accumulators, output
quantization, output order, and both overlap cases. `tb_matrix_multiplier` is
also a human-readable wrapper-level trace: it prints every active edge's input
word, controls, A/B/output buffers, all PE A and B registers, and all PE
accumulators before reporting `PASS`. Its Verilog-2001 `run_case` task accepts
16 row-major A bytes, 16 row-major B bytes, one signed 20-bit bias, one
two-bit shift scale, and 16 expected quantized results.

`make test` deterministically generates and verifies 50 additional random
matrix/bias/shift configurations (seed `20261105`) through that same task.
Customize the regression size or seed, for example:

```sh
make test RANDOM_CASES=250 RANDOM_SEED=42
```
