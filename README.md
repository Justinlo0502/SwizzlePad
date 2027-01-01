# Self-tuning processor

An 8-bit processor for one Tiny Tapeout tile (IHP 27a, SG13CMOS5L) that finds its own top speed.
It runs until results start coming out wrong, fixes the affected instructions, and backs off.

This branch replaces the SwizzlePad memory, which is still on `main`. The module is called
`tt_um_razorcpu` for now, after [Razor](https://pages.cs.wisc.edu/~markhill/restricted/micro2003_razor.pdf),
the 2003 research it is based on. Nothing has been submitted or fabricated.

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
| `0ooo ddss` | `d = d op s`; ops 0 to 7 are ADD, SUB, AND, XOR, MUL (low byte), MOV, SHR (`d >> 1`), HALT |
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

## Limits to know about

- If the clock is pushed far past the first errors, the late sample is wrong too, and nothing notices.
- Only the ALU result is checked. Fetch, branches and the comparison itself must stay faster than it.
- The tuner sees only the errors its program causes. A program that rarely uses slow instructions can
  mislead it, so set the limit (command 4).
- An early sample taken exactly as the result changes can settle slowly. This is not handled yet.

## Testing

`cd test && make` runs the simulation. It uses made-up ALU and ring delays, so it checks behaviour, not real speed.
