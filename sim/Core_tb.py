import cocotb
from cocotb.clock import Clock
from cocotb.triggers import RisingEdge, Timer


class SimpleMemory:
    def __init__(self, size: int):
        self.memory = bytearray(size)
        self.clock = 0

    def load_data(self, addr: str, data: list(str)) -> None:
        """Enable backdoor access to memory."""
        addr = int(addr, 16)
        data = [bytes.fromhex(inst) for inst in data]

        blob = bytearray().join(data)
        self.memory[addr:(addr+len(blob))] = blob

    async def handleReset(self, dut):
        while True:
            await RisingEdge(dut.reset)
            dut.inst.value = 0

    async def start(self, dut):
        """Enable frontdoor access to memory"""
        cocotb.start_soon(self.handleReset(dut))
        while True:
            await dut.instAddr.value_change
            instAddr = int(dut.instAddr.value)
            dut.inst.value = self.memory[instAddr]



@cocotb.test()
async def Core_tb(dut):
    """Core Testbench"""

    ram = SimpleMemory(1024)
    rom = SimpleMemory(1024)

    # load program
    exe_start_address = "00000000"
    program = ("19002503",
               "19402583")

    rom.load_data(exe_start_address, program)  # big endian

    cocotb.start_soon(rom.start(dut))
