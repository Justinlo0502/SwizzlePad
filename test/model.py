"""Independent reference model: plain Python, no knowledge of the RTL structure."""


def int4(n):
    n &= 15
    return n - 16 if n & 8 else n


def dot(x, y):
    """Two-lane INT4 dot product of two bytes."""
    return int4(x) * int4(y) + int4(x >> 4) * int4(y >> 4)


def pairs(mask):
    """The 8 address pairs of a run. Mask 0 squares the even addresses."""
    if mask == 0:
        return [(a, a) for a in range(0, 16, 2)]
    low = mask & -mask
    return [(a, a ^ mask) for a in range(16) if not a & low]


def bank(addr, xor_map):
    return (addr & 1) ^ ((addr >> 1) & 1 if xor_map else 0)


def steps(mask, xor_map, serial):
    n = 0
    for a, b in pairs(mask):
        conflict = a != b and (serial or bank(a, xor_map) == bank(b, xor_map))
        n += 2 if conflict else 1
    return n


def total(image, mask):
    return sum(dot(image[a], image[b]) for a, b in pairs(mask))
