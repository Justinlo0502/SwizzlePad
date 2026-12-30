## How it works

SwizzlePad stores 16 bytes in two 8-byte flip-flop banks and feeds them, two bytes at a time, to a small dot-product unit on the same tile. Each bank can read one byte per clock. When both bytes of a pair are in different banks, the pair takes one clock. When they share a bank, it takes two.

A mode bit, set at load time, picks the bank for each address:

| Mode | Bank |
|---|---|
| 0, parity | `a[0]` |
| 1, XOR | `a[0] ^ a[1]` |

A run visits the 8 address pairs `(a, a ^ mask)`. Each byte holds two signed 4-bit numbers, and each pair adds `lo*lo + hi*hi` to a 16-bit result. The chip counts the clocks used, so the two mappings, and a one-read-at-a-time mode, can be compared on the same data. Mask 0 squares the even addresses.

## How to test

Put a command on `uio[3:0]` and its payload on `ui`, and hold both for one rising clock edge while READY is high.

| CMD | Name | Payload |
|---|---|---|
| 0 | IDLE | none |
| 1 | RELOAD | bit 0: mapping mode. Clears ERR. |
| 2 | WRITE | next byte, 16 in total |
| 4 | RUN | `[3:0]` mask, `[4]` one read at a time, `[5]` add to the previous result, `[7:6]` 1, 4, 16 or 64 passes |
| 5 | READ | page number, answered on `uo` without a clock |

| READ page | Value |
|---|---|
| `0x00` | status: ERR, 0, FULL, READY, 000, mode |
| `0x01`, `0x02` | result, low then high byte |
| `0x03`, `0x04` | clocks used, low then high byte |
| `0x05` | project ID `0xD6` |
| `0x06` | bytes loaded |
| `0x10` to `0x1F` | stored byte |

Load any 16 bytes, run mask 1, then run mask 2 with bit 5 set. The result is the same in every mode. The clock count is 32 with one read at a time, 24 with parity and 16 with XOR.

Other masks change the winner: with mask 3, parity takes 8 clocks and XOR takes 16.

## External hardware

None. The demo board's microcontroller can drive every pin.
