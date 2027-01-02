import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge, Timer

from model import ADD, HALT, MLH, MOV, MUL, SHR, SUB, XOR, alu, bnz, ldi, run

PROG, MODE, CODE, LIMIT, START, STOP, REWIND = range(1, 8)
EXT, SPEC, INJECT, AUTO = 1, 2, 4, 8
GATES = os.environ.get("GATES") == "yes"
rtl_only = cocotb.test(skip=GATES)

# r0 accumulates; every step depends on the one before it
CHAIN = [ldi(0, 1), ldi(1, 15), ldi(2, 7), ldi(3, 15),
         alu(MUL, 2, 1), alu(ADD, 0, 2), alu(MUL, 2, 0), alu(XOR, 0, 2),
         alu(MLH, 2, 0), alu(ADD, 2, 1), ldi(1, 1), alu(SUB, 3, 1),
         alu(MOV, 1, 3), bnz(3, 4), HALT, HALT]
# The same work for ever, for the tuner. 0xFF * x is the slowest multiply here.
FOREVER = [ldi(0, 1), ldi(1, 0), alu(SUB, 1, 0), alu(MOV, 2, 1),
           alu(MUL, 2, 1), alu(ADD, 2, 0), alu(MOV, 3, 1), alu(MLH, 3, 2),
           alu(ADD, 3, 0), bnz(1, 3)] + [HALT] * 6


class Chip:
    def __init__(self, dut):
        self.dut = dut

    async def reset(self, period=20):
        d = self.dut
        cocotb.start_soon(Clock(d.clk, period, unit="ns").start())
        self.q = period / 4
        d.ena.value, d.ui_in.value, d.uio_in.value, d.rst_n.value = 1, 0, 0, 0
        await ClockCycles(d.clk, 4)
        await FallingEdge(d.clk)
        d.rst_n.value = 1
        await self.cmd(0)

    async def cmd(self, c, data=0):
        # change inputs in the middle of the low phase
        await FallingEdge(self.dut.clk)
        await Timer(self.q, unit="ns")
        self.dut.uio_in.value = c
        self.dut.ui_in.value = data
        await FallingEdge(self.dut.clk)
        await Timer(self.q, unit="ns")
        self.dut.uio_in.value = 0

    async def load(self, prog):
        await self.cmd(REWIND)
        await self.cmd(0)
        for b in prog:
            await self.cmd(PROG, b)

    async def page(self, n):
        self.dut.ui_in.value = n
        await Timer(5, unit="ns")
        return int(self.dut.uo_out.value)

    async def regs(self):
        return [await self.page(i) for i in range(4)]

    async def go(self, prog, mode, code=31, limit=0, timeout=4000):
        """Load, run to HALT, stop. Returns registers, error count and clk cycles."""
        await self.load(prog)
        await self.cmd(MODE, mode)
        await self.cmd(CODE, code)
        await self.cmd(LIMIT, limit)
        await self.cmd(START)
        n = 0
        while not int(self.dut.uio_out.value) >> 7:
            await RisingEdge(self.dut.clk)
            n += 1
            assert n < timeout, "did not halt"
        await self.stop()
        return await self.regs(), await self.page(4), n

    async def stop(self):
        await self.cmd(STOP)
        while int(self.dut.uio_out.value) >> 6 & 1:
            await RisingEdge(self.dut.clk)


def random_prog(rng):
    """Random straight-line code with one counted loop, always halting."""
    while True:
        p = [rng.choice([ldi(rng.randrange(4), rng.randrange(16)),
                         alu(rng.randrange(8), rng.randrange(4), rng.randrange(4)),
                         alu(rng.randrange(8), rng.randrange(4), rng.randrange(4)),
                         bnz(rng.randrange(4), rng.randrange(16))])
             for _ in range(15)] + [HALT]
        if run(p, max_steps=400) is not None:
            return p


@cocotb.test()
async def host_clock_matches_model(dut):
    """With and without speculation, and with forced errors, results match the model."""
    c = Chip(dut)
    await c.reset()
    want = run(CHAIN)
    cycles = {}
    for name, mode in [("wait", EXT), ("spec", EXT | SPEC), ("inject", EXT | SPEC | INJECT)]:
        regs, errs, n = await c.go(CHAIN, mode)
        # registers keep their old value across runs, CHAIN sets them all first
        assert regs == want, (name, regs, want)
        assert (errs > 0) == (name == "inject"), (name, errs)
        cycles[name] = n
    dut._log.info(f"clk cycles {cycles}")
    assert cycles["spec"] < cycles["inject"] and cycles["spec"] < cycles["wait"]


@cocotb.test()
async def random_programs(dut):
    c = Chip(dut)
    await c.reset()
    rng = random.Random(1)
    regs = [0] * 4
    for k in range(20 if GATES else 300):
        p = random_prog(rng)
        want = run(p, regs)
        if want is None:
            continue
        regs, _, _ = await c.go(p, rng.choice([EXT, EXT | SPEC, EXT | SPEC | INJECT, EXT | SPEC | INJECT]))
        assert regs == want, (k, p, regs, want)


@cocotb.test()
async def stop_and_resume(dut):
    """Stopping in the middle and starting again does not lose anything."""
    c = Chip(dut)
    await c.reset()
    await c.load(CHAIN)
    await c.cmd(MODE, EXT | SPEC | INJECT)
    for _ in range(200):
        await c.cmd(START)
        await ClockCycles(dut.clk, 13)
        await c.stop()
        if int(dut.uio_out.value) >> 7:
            break
    assert await c.regs() == run(CHAIN)


@rtl_only
async def ring_speed_sweep(dut):
    """At every ring speed the answer is right, until even the late copy is too early."""
    c = Chip(dut)
    await c.reset()
    want = run(CHAIN)
    rows = []
    for code in range(31, -1, -1):
        regs, errs, _ = await c.go(CHAIN, SPEC | 2 << 4, code)
        rows.append((code, errs, regs == want))
    for r in rows:
        dut._log.info("code %2d  errors %3d  correct %s" % r)
    assert all(ok for _, e, ok in rows if e == 0), "wrong answer with no error flagged"
    first_err = next(i for i, r in enumerate(rows) if r[1])
    # One code is 0.6 ns here and ck trails cke by about 1.8 ns, so the late copy stays
    # good for the first error code and the two after it.
    assert all(ok for _, _, ok in rows[:first_err + 3]), "no margin after the first error"


@rtl_only
async def tuner_finds_the_edge(dut):
    """The tuner settles where errors begin, and follows the chip when it slows down."""
    c = Chip(dut)
    await c.reset()
    delay = dut.user_project.u_core.u_delay
    settled = {}
    for scale in (1.0, 1.3, 0.8):
        delay.scale.value = scale
        await c.load(FOREVER)
        await c.cmd(MODE, SPEC | AUTO | 2 << 4)
        await c.cmd(CODE, 31)
        await c.cmd(START)
        seen = []
        for _ in range(45):
            await ClockCycles(dut.clk, 300)
            seen.append(int(dut.user_project.code.value))
        await c.stop()
        settled[scale] = seen[-8:]
        regs = await c.regs()
        assert regs[0] == 1 and regs[1] == 255, regs
    dut._log.info(f"settled codes by chip slowness {settled}")
    for s in settled.values():
        assert max(s) - min(s) <= 2
    mean = {k: sum(v) / len(v) for k, v in settled.items()}
    assert mean[0.8] + 1 < mean[1.0] < mean[1.3] - 1, mean
