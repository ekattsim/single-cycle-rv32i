import struct
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import Timer


class SimpleMemory:
    def __init__(self, size: int):
        self.memory = bytearray(size)
        self.clock = 0

    def load_data(self, addr: str, data: list(str)) -> None:
        """Enable backdoor access to memory."""
        addr = int(addr, 16)
        # store in little endian representation
        data = [bytes.fromhex(inst)[::-1] for inst in data]

        blob = bytearray().join(data)
        self.memory[addr:(addr+len(blob))] = blob

    def _drive_inst(self, dut):
        instAddr = int(dut.instAddr.value)
        data_bytes = self.memory[instAddr:instAddr+4]
        dut.inst.value = struct.unpack("<I", data_bytes)[0]

    async def start(self, dut):
        """Enable frontdoor access to memory"""
        self._drive_inst()
        while True:
            await dut.instAddr.value_change
            self._drive_inst()


@cocotb.test()
async def Core_tb(dut):
    """Core Testbench"""

    # initialize clock
    Clock(dut.clock, 5, unit="ns")

    # instantiate ROM
    rom = SimpleMemory(1024)

    # load program
    exe_start_address = "00000000"
    program = ("19002503",
               "19402583")
    rom.load_data(exe_start_address, program)  # big endian

    # initialize ROM
    cocotb.start_soon(rom.start(dut))

    dut.reset.value = 1
    await Timer(7.5, unit="ns")

    first_inst = struct.unpack(">I", bytes.fromhex("19002503"))
    assert dut.inst.value == first_inst
