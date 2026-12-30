# SwizzlePad

A 16-byte, two-bank memory feeding a small multiply-accumulate unit, designed for one Tiny Tapeout tile on IHP 27a. Load 16 bytes once, and the chip works through pairs of them by itself, then reports the result and how many clocks it took.

**Status:** the RTL passes simulation and a trial layout. Nothing has been submitted or built in silicon, and there is no FPGA result yet.

## System

![System block diagram](docs/diagrams/system.svg)

## Core

Each bank reads one byte per clock. A pair takes one clock if its bytes are in different banks, and two if they share one.

![Core block diagram](docs/diagrams/core.svg)

One mode bit, set at load time, picks the bank for each address:

| Mode | Bank |
|---|---|
| 0, parity | `a[0]` |
| 1, XOR | `a[0] ^ a[1]` |

Each byte holds two signed 4-bit numbers. A pair adds `lo*lo + hi*hi` to a 16-bit result.

![Dot-product unit](docs/diagrams/mac.svg)

Each diagram has an editable `.drawio` file in [docs/diagrams](docs/diagrams). Commands and pins are in [docs/info.md](docs/info.md).

## Results so far

Clocks to process 8 byte pairs, from RTL simulation. The two bytes of each pair are `mask` apart, so the two low bits of the mask decide which mapping is faster.

| Low bits of mask | Masks | Parity | XOR | Better |
|---|---|---|---|---|
| `01` | 1, 5, 9, 13 | 8 | 8 | tie |
| `10` | 2, 6, 10, 14 | 16 | 8 | XOR |
| `11` | 3, 7, 11, 15 | 8 | 16 | parity |
| `00` | 4, 8, 12 | 16 | 16 | tie |

Over all 15 masks, both mappings take 176 clocks. Reading one byte at a time takes 240. A plain memory with two read ports would take 120, because it never waits. That last figure follows from the design and was not simulated.

XOR wins when a job mixes masks 1 and 2, such as reading 8 rows of 2 bytes by row and then by column: 16 clocks, against 24 for parity.

Trial layouts for one IHP 27a tile at 50 MHz, with the same settings (`AREA 1`, 90% density):

| Version | Tile used | Slack, slow corner |
|---|---|---|
| Two banks (this design) | 93.4% | 1.9 ns |
| Plain memory with two read ports | 93.6% | 1.9 ns |

A cut-down version with one 4-bit lane failed placement at these settings, although it passed with `AREA 0`. The tile is nearly full, so small changes can stop a layout from finishing.

At 16 bytes, banking saves almost no area over a plain two-read memory, which never has to wait. Synthesis of the memory alone puts the saving at about 2% for 16 bytes and 10% for 64.

## Run the tests

```
cd test
pip install -r requirements.txt
make
```

This needs Icarus Verilog. The `gds` workflow runs the layout, Tiny Tapeout's checks and the gate-level test on each push.
