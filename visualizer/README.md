# Systolic Array Multiplier Visualizer

Run the visual application from this directory:

```bash
uv run python SystolicArrayVisualizer.py
```

It visualizes a buffered unsigned matrix multiplier. Before every PE cycle,
the triangularly skewed A and B inputs serially fill a left column and a top
row buffer, with zero-fill in positions whose matrix values have not arrived
or have already passed. Each PE then takes A from its left neighbor and B from
its top neighbor, advances them one hop, multiplies, and accumulates. Once the
wavefront clears the array, accumulator rows shift down into an output shift
register and drain one quantized output word at a time into matrix O.

After the first input buffer fill, the first serial A/B word for the next
skewed PE cycle shifts in concurrently with each PE clock. The canvas shows
the full source A and B matrices and destination O matrix outside the outlined
hardware core, with teal A, amber B, and purple O transfer highlights.

The visualizer has independent input widths for A and B, an independent O
output width, reversible step controls, playback, and a JSON test-vector
export containing the serial load schedule and Verilog-friendly binary words.
