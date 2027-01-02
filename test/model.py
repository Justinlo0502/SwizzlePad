"""Reference model: runs one instruction at a time, with no pipeline."""

ADD, SUB, AND, XOR, MUL, MOV, SHR, MLH = range(8)


def alu(op, d, s):
    return op << 4 | d << 2 | s


def ldi(d, imm):
    return 0x80 | d << 4 | imm


def bnz(s, target):
    return 0xC0 | s << 4 | target


HALT = alu(MOV, 0, 0)


def run(prog, regs=(0, 0, 0, 0), max_steps=5000):
    """Returns the registers, or None if the program does not halt in time."""
    r, pc = list(regs), 0
    for _ in range(max_steps):
        i = prog[pc]
        pc = (pc + 1) & 15
        if i >> 6 == 2:
            r[i >> 4 & 3] = i & 15
        elif i >> 6 == 3:
            if r[i >> 4 & 3]:
                pc = i & 15
        else:
            op, d, s = i >> 4, i >> 2 & 3, i & 3
            a, b = r[d], r[s]
            if op == MOV and d == s:
                return r
            r[d] = [a + b, a - b, a & b, a ^ b, a * b, b, a >> 1, a * b >> 8][op] & 255
    return None
