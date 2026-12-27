# SwizzlePad

A 16-byte, two-bank scratchpad memory, designed to fit in one Tiny Tapeout tile. It takes a pair of addresses and returns both bytes in request order.

**Status:** design stage. There is no RTL, FPGA result or silicon yet. The diagrams show the planned design.

## System

An FPGA loads the chip, requests operand pairs, and feeds the returned bytes to a MAC array.

![System block diagram](docs/diagrams/system.svg)

## Pin link

The link decodes a 4-bit command and returns each pair one byte at a time, A then B.

![Pin link block diagram](docs/diagrams/link.svg)

## Pair core

One mode bit, set at load time, picks how addresses map to banks:

| Mode | Bank |
|---|---|
| 0, parity | `a[0]` |
| 1, XOR | `a[0] ^ a[1]` |

| Request | Bank reads | Service cycles |
|---|---|---|
| Different banks | Both at once | 1 |
| Same address | One, copied to A and B | 1 |
| Same bank, different addresses | A, then B | 2 |

![Pair core block diagram](docs/diagrams/pair_core.svg)

The question is whether choosing the mapping per load saves enough cycles to be worth the extra logic.

Each diagram has an editable `.drawio` file in [docs/diagrams](docs/diagrams).
