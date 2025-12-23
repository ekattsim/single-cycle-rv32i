import cocotb
from cocotb.triggers import Timer, RisingEdge, ClockCycles
from cocotb.types import LogicArray


class SimpleMemory:
    def __init__(self, size: int):
        self.memory = bytearray(size)

    def load_data(self, addr: int, data: list[int]) -> None:
        """Enable backdoor access to memory."""
        # store in little endian representation
        data = [inst.to_bytes(4, byteorder="little") for inst in data]

        blob = bytearray().join(data)
        self.memory[addr:(addr+len(blob))] = blob


class ROM(SimpleMemory):
    def _handle_read(self, addr, dataRead):
        instAddr = int(addr.value)
        dataBytes = self.memory[instAddr:instAddr+4]
        dataRead.value = LogicArray.from_bytes(dataBytes, byteorder="little")
        cocotb.log.info("Read from address: %s", instAddr)

    async def start(self, dut):
        """Enable frontdoor access to ROM."""
        while True:
            await dut.instAddr.value_change
            self._handle_read(dut.instAddr, dut.inst)


class RAM(ROM):
    def _handle_write(self, addr, dataWrite):
        dataAddr = int(addr.value)
        dataBytes = dataWrite.value.to_bytes(byteorder="little")
        self.memory[dataAddr:dataAddr+4] = dataBytes
        cocotb.log.info("Written to address: %s", dataAddr)

    async def start(self, dut):
        """Enable frontdoor access to RAM."""
        while True:
            await RisingEdge(dut.clock)
            await Timer(1, unit="step")
            if (dut.memEn.value == 1):
                if (dut.writeEn.value == 0b1111):
                    self._handle_write(dut.dataAddr, dut.dataWrite)
                else:
                    self._handle_read(dut.dataAddr, dut.dataRead)


async def generate_clock(dut):
    """Generate clock pulses."""
    for _ in range(10):
        dut.clock.value = 1
        await Timer(2.5, unit="ns")
        dut.clock.value = 0
        await Timer(2.5, unit="ns")


@cocotb.test()
async def Core_tb(dut):
    """Core Testbench"""

    # initialize clock
    cocotb.start_soon(generate_clock(dut))

    # instantiate memory
    instMem = ROM(1024)
    dataMem = RAM(1024)

    # load program
    exe_start_address = 0
    program = [0x19002503,
               0x19402583,
               0x00b57633,
               0x18c02c23,
               0x00b566b3,
               0x18D02E23,
               0x00b50733,
               0x1ae02023,
               0x40b507b3,
               0x1af02223,
               0xFEB506E7,
               0x18002c23,
               0x18002e23,
               0x1a002023,
               0x1a002223,
               0x00000067,]
    instMem.load_data(exe_start_address, program)  # big endian

    # load data
    data_start_address = 400
    data_initialization = [0x000000FF,
                           0x000000FF]
    dataMem.load_data(data_start_address, data_initialization)

    # schedule memory coroutines
    cocotb.start_soon(instMem.start(dut))
    cocotb.start_soon(dataMem.start(dut))

    # assert reset for the first cycle
    dut.reset.value = 1
    await Timer(7.5, unit="ns")
    dut.reset.value = 0

    # check memory for results
    dataLogicArray = [LogicArray.from_signed(
        data, 32) for data in data_initialization]
    andTrueResult = dataLogicArray[0] & dataLogicArray[1]
    await ClockCycles(dut.clock, 4, RisingEdge)
    andMemResult = LogicArray.from_bytes(
        dataMem.memory[408:412], byteorder="little")
    assert andTrueResult == andMemResult
