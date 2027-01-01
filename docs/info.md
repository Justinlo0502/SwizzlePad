## How it works

A four-stage 8-bit processor runs from an on-chip ring oscillator. Each ALU result is sampled
twice: once early, so the next instruction can use it straight away, and once a little later. If
the two samples differ, the instruction that used the early one is replayed with the late one. A
tuner speeds the ring up while no errors appear and slows it down when they do.

Work in progress: the numbers and the instruction set may still change.

## How to test

Hold `uio[2:0]` at 0 between commands. Rewind (7), write 16 program bytes (1), set the mode (2) and
speed (3), then start (5). When `done` rises, stop (6) and read a page with `ui[2:0]`:
0 to 3 are the registers, 4 is the error count, 5 is the speed code.

## External hardware

None
