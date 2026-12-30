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

Clocks for the same 16 bytes, from RTL simulation. "Rows then columns" treats the bytes as 8 rows of 2 and does not reload between passes.

| Memory | Rows then columns | Mask 3 pairs |
|---|---|---|
| One read at a time | 32 | 16 |
| Two banks, parity | 24 | 8 |
| Two banks, XOR | 16 | 16 |
| Plain memory with two read ports (by design, not simulated) | 16 | 8 |

Trial layouts for one IHP 27a tile, at 50 MHz:

| Version | Tile used | Slack, slow corner |
|---|---|---|
| Two banks (this design) | 93.4% | 1.9 ns |
| Two banks, one 4-bit lane | 88.1% | 2.7 ns |
| Plain memory with two read ports | 95.1% | 3.0 ns |

XOR helps when data is read in two directions, and hurts on other patterns. At 16 bytes, banking saves almost no area over a plain two-read memory, which never has to wait. Synthesis of the memory alone puts the saving at about 2% for 16 bytes and 10% for 64.

## Run the tests

```
cd test
pip install -r requirements.txt
make
```

This needs Icarus Verilog. The `gds` workflow runs the layout, Tiny Tapeout's checks and the gate-level test on each push.
