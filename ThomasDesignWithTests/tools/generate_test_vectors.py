#!/usr/bin/env python3
"""Generate Verilog-2001 randomized 4x4 matrix-multiply test cases."""
import argparse
import random
from pathlib import Path

def quantize(raw, bias, shift):
    return min(max(raw + bias, 0) >> shift, 127)

def expected(a, b, bias, shift):
    return [quantize(sum(a[r*4+k] * b[k*4+c] for k in range(4)), bias, shift)
            for r in range(4) for c in range(4)]

def lit(width, value):
    return ("-%d'sd%d" % (width, -value)) if value < 0 else ("%d'sd%d" % (width, value))

def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--count", type=int, default=50)
    parser.add_argument("--seed", type=int, default=20261107)
    parser.add_argument("--output", type=Path, default=root / "tb" / "top_random_cases.vh")
    args = parser.parse_args()
    if args.count < 1:
        parser.error("--count must be positive")
    rng = random.Random(args.seed)
    lines = ["// Generated; seed=%d count=%d\n" % (args.seed, args.count)]
    for number in range(1, args.count + 1):
        limit = 16 if number % 3 == 0 else 128
        a = [rng.randrange(-limit, limit) for _ in range(16)]
        b = [rng.randrange(-limit, limit) for _ in range(16)]
        bias = rng.randrange(-4096, 4097)
        shift = rng.randrange(2)
        e = expected(a, b, bias, shift)
        lines.append("begin // random_%03d\n" % number)
        for index, value in enumerate(a): lines.append("  matrix_a[%d] = %s;\n" % (index, lit(8, value)))
        for index, value in enumerate(b): lines.append("  matrix_b[%d] = %s;\n" % (index, lit(8, value)))
        for index, value in enumerate(e): lines.append("  expected_output[%d] = 8'sd%d;\n" % (index, value))
        lines.append("  bias_val = %s; shift_scale = 2'd%d; run_case(\"random_%03d\");\nend\n" % (lit(20, bias), shift, number))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("".join(lines), encoding="utf-8")
    print("Generated %d random Verilog-2001 cases (seed %d)." % (args.count, args.seed))

if __name__ == "__main__":
    main()
