# RazorCPU

A self-tuning 8-bit processor for one Tiny Tapeout tile (IHP 27a, SG13CMOS5L) that finds its own top speed.
It runs until results start coming out wrong, fixes the affected instructions, and backs off.

It is named after [Razor](https://pages.cs.wisc.edu/~markhill/restricted/micro2003_razor.pdf), the
2003 research it is based on. This repository was called SwizzlePad and held a banked memory, last
seen in commit [3c114e7](../../tree/3c114e791623bccabeb991741f862535e363ba5b). Nothing has been
submitted or fabricated.

## How it works

The core has four stages: fetch, decode, execute, write back. Two clocks come from the same edge:

- `cke` samples the ALU result **early**.
- `ck` runs everything else, and samples the same result again a little **later**.

The next instruction uses the early sample straight away. During the following cycle the two
samples are compared. If they differ and the next instruction used the early one, that instruction
is thrown away and run again with the late sample, which costs three cycles. The late sample is the
only one ever written to a register.

| File | Contents |
|---|---|
| `src/core.v` | pipeline, early and late samples, replay |
| `src/clkgen.v` | ring oscillator, `cke`/`ck` pair, clock gates |
| `src/project.v` | host commands, 16-byte program, speed tuner |
| `src/cells.v` | library cells used directly, with simulation models |
| `src/core.sdc` | clock constraints |
| `test/gap.tcl` | measures the early/late gap on the finished layout |

## Instructions

| Encoding | Instruction |
|---|---|
| `0ooo ddss` | `d = d op s`; ops 0 to 7 are ADD, SUB, AND, XOR, MUL (low byte), MOV, SHR (`d >> 1`), MULH (high byte). `MOV d,d` halts |
| `10dd iiii` | `d = i` |
| `11ss tttt` | branch to `t` if `s` is not zero |

## Host interface

Put a command on `uio[2:0]` and its data on `ui` for one `clk` cycle. Keep the data steady for the whole cycle.

| Command | Action |
|---|---|
| 1 | write the next program byte |
| 2 | mode: bit 0 use the host clock, 1 forward early results, 2 force errors, 3 tuner on, 5:4 gap |
| 3 | speed code, 0 (fastest) to 31 |
| 4 | fastest code the tuner may choose |
| 5, 6 | start, stop |
| 7 | rewind to program address 0 |

With the core stopped, `ui[2:0]` selects what `uo` shows: registers 0 to 3, error count (4), speed code (5).

## Layout results so far

Commit 0bebd8a fills 90% of the tile and passes timing, DRC, LVS, the Tiny Tapeout precheck and the
gate-level tests. These are estimates from the finished layout with its real wiring, at the shortest
gap setting (00). Nothing is measured on silicon.

| Clock period in ns | Fast chip, cold | Typical | Slow chip, hot |
|---|---|---|---|
| No errors are possible above | 3.9 | 5.8 | 9.3 |
| Late sample still good down to | 3.0 | 4.5 | 7.1 |
| Comparison still works down to | 1.5 | 2.3 | 3.7 |

Between the first two rows, errors can happen and are repaired. Below the second row, results can be
wrong without notice.

**Compared with a plain processor.** The same core without the early sample would need about 7.6 ns on
a slow chip. Built the usual way, it runs at that speed everywhere, because it cannot tell which chip it
is on. Running at the first row, before any error, this design is then about 1.3 times as fast on a typical
chip and 2 times on a fast one, and about 0.8 times on a slow one.

**The main weakness.** Most of that gain comes from finding each chip's limit, not from repairing errors.
A plain core tuned by hand to its exact limit would need about 4.8 ns on a typical chip, which beats 5.8.
Repairing errors can at best take this design to 4.5 ns, minus three cycles for each replay. How close
it gets depends on how often a program hits the slowest multiplies, which only the real chip will show.

## Limits to know about

- If the clock is pushed far past the first errors, the late sample is wrong too, and nothing notices.
- Only the ALU result is checked. Fetch, branches and the comparison itself must stay faster than it.
- The tuner sees only the errors its program causes. A program that rarely uses slow instructions can
  mislead it, so set the limit (command 4).
- An early sample taken exactly as the result changes can settle slowly. This is not handled yet.

## Testing

`cd test && make` runs the simulation. It uses made-up ALU and ring delays, so it checks behaviour, not real speed.
