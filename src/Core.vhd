library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity Core is
    port (
        reset : in std_logic;
        clock : in std_logic;

        instAddr : out std_logic_vector(31 downto 0);
        inst     : in  std_logic_vector(31 downto 0);

        memEn     : out std_logic;
        writeEn   : out std_logic_vector(3 downto 0);
        dataAddr  : out std_logic_vector(31 downto 0);
        dataWrite : out std_logic_vector(31 downto 0);
        dataRead  : in  std_logic_vector(31 downto 0));
end entity Core;

architecture Core_ARCH of Core is

    -- general
    constant XLEN : integer := 32;

    subtype word is std_logic_vector(31 downto 0);

    -- fetch (IF)
    signal seqNextAddr    : word;
    signal nextInstAddr   : word;
    signal currInstAddr_s : word;

    -- decode (ID)
    type opcode_t is record
        r_type  : std_logic_vector(6 downto 0);
        i_type  : std_logic_vector(6 downto 0);
        s_type  : std_logic_vector(6 downto 0);
        sb_type : std_logic_vector(6 downto 0);
    end record;
    constant opcodes : opcode_t := (r_type => "0110011",
                                   i_type  => "0000011",
                                   s_type  => "0100011",
                                   sb_type => "1100111");

    signal opcode      : std_logic_vector(6 downto 0);
    signal functFields : std_logic_vector(9 downto 0);

    signal immediate : word;

    signal regWrite   : std_logic;
    signal ALUOp      : std_logic_vector(1 downto 0);
    signal memRead    : std_logic;
    signal ALUSrc     : std_logic;
    signal memToReg   : std_logic;
    signal branch     : std_logic;
    signal memWrite_s : std_logic_vector(3 downto 0);

    signal rs1       : std_logic_vector(4 downto 0);
    signal rs2       : std_logic_vector(4 downto 0);
    signal rd        : std_logic_vector(4 downto 0);
    signal operand1  : word;
    signal operand2  : word;
    signal ALUOpCode : std_logic_vector(1 downto 0);

    -- execute (EX)
    signal ALUResult_s : word;
    signal rs2Data_s   : word;
    signal zero        : std_logic;
    signal branchTaken : std_logic;
    signal branchAddr  : word;

    -- memory (MEM)

    -- writeback (WB)
    signal regWriteData : word;

begin

    writeEn   <= memWrite_s;
    dataAddr  <= ALUResult_s;
    dataWrite <= rs2Data_s;

    NEXT_INST_MUX : with branchTaken select
        nextInstAddr <=
        branchAddr  when '1',
        seqNextAddr when others;

    PC_32 : entity work.PC
        generic map (
            XLEN => XLEN)
        port map (
            reset    => reset,
            clock    => clock,
            nextInst => nextInstAddr,
            currInst => currInstAddr_s);

    instAddr <= currInstAddr_s;

    -- calculate next sequential instruction address
    seqNextAddr <= std_logic_vector(unsigned(currInstAddr_s) + to_unsigned(4, XLEN));

    -- decode the register addresses from the instruction
    rs1 <= inst(19 downto 15);
    rs2 <= inst(24 downto 20);
    rd  <= inst(11 downto 7);

    RegFile_1 : entity work.RegFile
        port map (
            reset     => reset,
            clock     => clock,
            rs1       => rs1,
            rs2       => rs2,
            rd        => rd,
            writeData => regWriteData,
            writeEn   => regWrite,
            rs1Data   => operand1,
            rs2Data   => rs2Data_s);

    -- purpose: extract and sign extend the immediate value from the instruction
    -- type   : combinational
    -- inputs : inst
    -- outputs: immediate
    IMM_GEN : process (inst) is
        variable opcode : std_logic_vector(6 downto 0);

    begin
        opcode := inst(6 downto 0);

        case opcode is
            when opcodes.i_type =>
                immediate <= std_logic_vector(resize(signed(inst(31 downto 20)), 32));

            when opcodes.s_type =>
                immediate <= std_logic_vector(resize(signed(inst(31 downto 25) & inst(11 downto 7)), 32));

            -- word aligned b/c there are no halfword instructions in rv32i
            when opcodes.sb_type =>
                immediate <= std_logic_vector(resize(signed(inst(31) & inst(7) & inst(30 downto 25) & inst(11 downto 9) & "00"), 32));

            when others => immediate <= (others => '-');
        end case;
    end process IMM_GEN;

    -- calculate branch instruction address
    branchAddr <= std_logic_vector(signed(currInstAddr_s) + signed(immediate));

    -- decode instruction
    opcode      <= inst(6 downto 0);
    functFields <= inst(31 downto 25) & inst(14 downto 12);

    -- purpose: generate control signals for the datapath
    -- type   : combinational
    -- inputs : opcode
    -- outputs: regWrite, ALUOp, memWrite_s, memRead, ALUSrc, memToReg, branch
    CONTROL : process (opcode) is
    begin
        -- set defaults to avoid latches
        regWrite   <= '0';
        ALUOp      <= (others => '0');  -- "00" means add
        memWrite_s <= (others => '0');
        memRead    <= '0';
        ALUSrc     <= '0';
        memToReg   <= '0';
        branch     <= '0';

        case opcode is
            when opcodes.r_type =>
                regWrite <= '1';
                ALUOp    <= "10";       -- use functFields to determine ALUOp

            when opcodes.i_type =>
                regWrite <= '1';
                memRead  <= '1';
                ALUSrc   <= '1';
                memToReg <= '1';

            when opcodes.s_type =>
                memWrite_s <= (others => '1');
                ALUSrc     <= '1';

            when opcodes.sb_type =>
                ALUOp  <= "01";         -- "01" means subtract
                branch <= '1';

            when others => null;
        end case;
    end process CONTROL;

    -- purpose: generates the ALU opcode
    -- type   : combinational
    -- inputs : functFields, ALUOp
    -- outputs: ALUOpCode
    ALU_CONTROL : process (functFields, ALUOp) is
    begin
        -- default value
        ALUOpCode <= (others => '0');

        case ALUOp is
            when "00" => ALUOpCode <= "10";
            when "01" => ALUOpCode <= "11";
            when others =>
                case functFields is
                    when "0000000000" => ALUOpCode <= "10";
                    when "0100000000" => ALUOpCode <= "11";
                    when "0000000111" => ALUOpCode <= "00";
                    when "0000000110" => ALUOpCode <= "01";
                    when others       => null;
                end case;
        end case;
    end process ALU_CONTROL;

    ALU_OP2_MUX : with ALUSrc select
        operand2 <=
        immediate when '1',
        rs2Data_s when others;

    ALU_1 : entity work.ALU
        generic map (
            XLEN => XLEN)
        port map (
            operand1 => operand1,
            operand2 => operand2,
            opcode   => ALUOpCode,
            zero     => zero,
            result   => ALUResult_s);

    -- misc dataflow statements
    memEn       <= memRead or (or memWrite_s);
    branchTaken <= zero and branch;

    ALU_MEM_MUX : with memToReg select
        regWriteData <=
        dataRead    when '1',
        ALUResult_s when others;

end Core_ARCH;
