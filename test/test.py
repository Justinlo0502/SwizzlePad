# SPDX-License-Identifier: Apache-2.0
import os
import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge

import model

IDLE, RELOAD, WRITE, RUN, READ = 0, 1, 2, 4, 5
PASSES = [1, 4, 16, 64]
IMAGES = [
    [0x10 + a for a in range(16)],
    [(0xA7 + 0x3D * a) & 0xFF for a in range(16)],
    [0x88] * 16,  # -8 * -8 in both lanes: largest product
]


class Pad:
    """Drives on the falling edge, so the chip samples stable pins on the rising edge."""

    def __init__(self, dut):
        self.dut = dut

    async def start(self):
        cocotb.start_soon(Clock(self.dut.clk, 20, unit="ns").start())
        self.dut.ena.value = 1
        await self.reset()

    async def reset(self):
        self.dut.ui_in.value = 0
        self.dut.uio_in.value = 0
        self.dut.rst_n.value = 0
        for _ in range(3):
            await FallingEdge(self.dut.clk)
        self.dut.rst_n.value = 1
        await FallingEdge(self.dut.clk)

    def flags(self):
        v = int(self.dut.uio_out.value)
        return {"ready": v >> 4 & 1, "full": v >> 5 & 1, "err": v >> 7 & 1}

    async def cmd(self, op, payload=0):
        self.dut.ui_in.value = payload
        self.dut.uio_in.value = op
        await FallingEdge(self.dut.clk)
        self.dut.uio_in.value = IDLE

    async def read(self, page):
        self.dut.ui_in.value = page
        self.dut.uio_in.value = READ
        await FallingEdge(self.dut.clk)
        v = int(self.dut.uo_out.value)
        self.dut.uio_in.value = IDLE
        return v

    async def load(self, image, xor_map):
        await self.cmd(RELOAD, xor_map)
        for byte in image:
            await self.cmd(WRITE, byte)

    async def run(self, mask, serial=0, keep=0, reps=0):
        """Returns busy clocks seen on the READY pin."""
        await self.cmd(RUN, reps << 6 | keep << 5 | serial << 4 | mask)
        clocks = 0
        while not self.flags()["ready"]:
            clocks += 1
            assert clocks < 2000, "run never finished"
            await FallingEdge(self.dut.clk)
        return clocks

    async def result(self):
        acc = await self.read(1) | await self.read(2) << 8
        steps = await self.read(3) | await self.read(4) << 8
        return acc, steps


@cocotb.test()
async def every_mask_map_and_mode(dut):
    pad = Pad(dut)
    await pad.start()
    rng = random.Random(1)
    images = IMAGES + [[rng.randrange(256) for _ in range(16)] for _ in range(5)]
    for image in images:
        for xor_map in (0, 1):
            await pad.load(image, xor_map)
            assert pad.flags() == {"ready": 1, "full": 1, "err": 0}
            for a in range(16):
                assert await pad.read(0x10 | a) == image[a]
            for mask in range(16):
                for serial in (0, 1):
                    clocks = await pad.run(mask, serial)
                    acc, steps = await pad.result()
                    want = model.steps(mask, xor_map, serial)
                    assert acc == model.total(image, mask) & 0xFFFF, (mask, xor_map, serial)
                    assert steps == clocks == want, (mask, xor_map, serial, steps, clocks)


@cocotb.test()
async def rows_then_columns(dut):
    """Same image, no reload: 8 row pairs (mask 1), then 8 neighbour-row pairs (mask 2)."""
    pad = Pad(dut)
    await pad.start()
    image = IMAGES[1]
    want = (model.total(image, 1) + model.total(image, 2)) & 0xFFFF
    for name, xor_map, serial, expect in [("serial", 0, 1, 32), ("parity", 0, 0, 24), ("xor", 1, 0, 16)]:
        await pad.load(image, xor_map)
        await pad.run(1, serial)
        await pad.run(2, serial, keep=1)
        acc, steps = await pad.result()
        dut._log.info(f"{name}: {steps} steps, result {acc:#06x}")
        assert (acc, steps) == (want, expect)


@cocotb.test()
async def repeated_passes(dut):
    pad = Pad(dut)
    await pad.start()
    image = IMAGES[2]
    await pad.load(image, 1)
    for reps, passes in enumerate(PASSES):
        for mask in (1, 3):
            assert await pad.run(mask, reps=reps) == passes * model.steps(mask, 1, 0)
            acc, steps = await pad.result()
            assert acc == passes * model.total(image, mask) & 0xFFFF
            assert steps == passes * model.steps(mask, 1, 0)


@cocotb.test()
async def illegal_commands_and_reload(dut):
    pad = Pad(dut)
    await pad.start()
    assert pad.flags() == {"ready": 1, "full": 0, "err": 0}
    await pad.cmd(WRITE, 0xEE)
    assert pad.flags()["err"] == 1
    await pad.cmd(RELOAD, 0)
    assert pad.flags()["err"] == 0
    await pad.cmd(RUN, 1)
    assert pad.flags() == {"ready": 1, "full": 0, "err": 1}
    # Abandon a partial load, then load a different image under the other map
    for byte in range(5):
        await pad.cmd(WRITE, byte)
    assert await pad.read(6) == 5
    await pad.load(IMAGES[1], 1)
    await pad.cmd(WRITE, 0xEE)  # already full
    await pad.cmd(RELOAD, 3)  # bad payload
    await pad.cmd(3)  # unused opcode
    assert pad.flags() == {"ready": 1, "full": 1, "err": 1}
    assert await pad.read(6) == 16
    for a in range(16):
        assert await pad.read(0x10 | a) == IMAGES[1][a]
    # Commands sent while busy are ignored
    await pad.cmd(RUN, 0x01)
    await pad.cmd(RELOAD, 0)
    while not pad.flags()["ready"]:
        await FallingEdge(dut.clk)
    assert pad.flags()["full"] == 1
    assert (await pad.result())[0] == model.total(IMAGES[1], 1) & 0xFFFF
    # Reset in the middle of a run drops the image
    await pad.cmd(RUN, 0xC2)
    await FallingEdge(dut.clk)
    await pad.reset()
    assert pad.flags() == {"ready": 1, "full": 0, "err": 0}


@cocotb.test(skip=os.environ.get("GATES") == "yes")
async def bytes_land_in_the_mapped_bank(dut):
    """Checks physical placement, which logical readback cannot see."""
    pad = Pad(dut)
    await pad.start()
    core = dut.user_project.core
    banks = [core.g_bank.bank0.mem, core.g_bank.bank1.mem]
    for xor_map in (0, 1):
        await pad.load(IMAGES[1], xor_map)
        for a in range(16):
            assert int(banks[model.bank(a, xor_map)][a >> 1].value) == IMAGES[1][a]
