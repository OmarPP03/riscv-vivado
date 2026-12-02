library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rv_pkg.all;

entity tb_control_unit is
end entity tb_control_unit;

architecture behavioural of tb_control_unit is
    signal op_code   : std_logic_vector(6 downto 0);  -- instr[6:0]
    signal funct3    : std_logic_vector(2 downto 0);  -- instr[14:12]
    signal funct7    : std_logic_vector(6 downto 0);  -- instr[31:25]
    signal rs2_field : std_logic_vector(4 downto 0);  -- instr[24:20]

    signal reg_write  : std_logic;
    signal op1_sel    : op1_selector;
    signal op2_sel    : std_logic;
    signal mem_read   : std_logic;
    signal mem_write  : std_logic;
    signal mem_to_reg : wb_sel;
    signal op_alu     : alu_op;
    signal imm_sel    : imm_selector;
    signal branch	  : std_logic;
    signal jal		  : std_logic;
    signal jalr	      : std_logic;

    -- FP outputs
    signal rs1_fp, rs2_fp, rd_fp : std_logic;
    signal op_fp                 : alu_fp_op;
    signal fp_arithmetic         : std_logic;

    signal instr : std_logic_vector(31 downto 0); -- Instruction is the tb input

begin

    uut : entity work.control_unit(behavioural) port map (op_code => op_code, funct3 => funct3, funct7 => funct7, rs2_field => rs2_field,
                                                          reg_write => reg_write, op1_sel => op1_sel, op2_sel => op2_sel,
                                                          mem_read => mem_read, mem_write => mem_write, mem_to_reg => mem_to_reg,
                                                          op_alu => op_alu, imm_sel => imm_sel, branch => branch, jal => jal, jalr => jalr,
                                                          rs1_fp => rs1_fp, rs2_fp => rs2_fp, rd_fp => rd_fp,
                                                          op_fp => op_fp, fp_arithmetic => fp_arithmetic);

    op_code   <= instr(6 downto 0);
    funct3    <= instr(14 downto 12);
    funct7    <= instr(31 downto 25);
    rs2_field <= instr(24 downto 20);

    process begin

        ----------------------------------------------------------------------------
        -- Integer instructions
        ----------------------------------------------------------------------------

        instr <= x"002081B3";    -- add x3, x1, x2
        wait for 5 ns;
        assert reg_write = '1'     report "add: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert op1_sel = OP1_RS1   report "add: op1_sel = "    & op1_selector'image(op1_sel)   severity error;
        assert op2_sel = '0'       report "add: op2_sel = "    & std_logic'image(op2_sel)      severity error;
        assert op_alu = ALU_ADD    report "add: op_alu = "     & alu_op'image(op_alu)          severity error;
        assert mem_to_reg = WB_ALU report "add: mem_to_reg = " & wb_sel'image(mem_to_reg)      severity error;
        assert mem_write = '0'     report "add: mem_write = "  & std_logic'image(mem_write)    severity error;
        -- FP signals must stay at their defaults for integer instructions
        assert rs1_fp = '0' and rs2_fp = '0' and rd_fp = '0' report "add: an FP register file flag is active" severity error;
        assert op_fp = FP_NONE     report "add: op_fp = "      & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '0' report "add: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"402081B3";    -- sub x3, x1, x2
        wait for 5 ns;
        assert op_alu = ALU_SUB    report "sub: op_alu = "     & alu_op'image(op_alu)          severity error;

        instr <= x"FFF00093";    -- addi x1, x0, -1  (bit 30 = 1, but it must be ADD)
        wait for 5 ns;
        assert reg_write = '1'     report "addi: reg_write = " & std_logic'image(reg_write)    severity error;
        assert op2_sel = '1'       report "addi: op2_sel = "   & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_I     report "addi: imm_sel = "   & imm_selector'image(imm_sel)   severity error;
        assert op_alu = ALU_ADD    report "addi: op_alu = "    & alu_op'image(op_alu)          severity error;

        instr <= x"4040D093";    -- srai x1, x1, 4
        wait for 5 ns;
        assert op_alu = ALU_SRA    report "srai: op_alu = "    & alu_op'image(op_alu)          severity error;

        instr <= x"0040D093";    -- srli x1, x1, 4
        wait for 5 ns;
        assert op_alu = ALU_SRL    report "srli: op_alu = "    & alu_op'image(op_alu)          severity error;

        instr <= x"0050A113";    -- slti x2, x1, 5
        wait for 5 ns;
        assert op_alu = ALU_SLT    report "slti: op_alu = "    & alu_op'image(op_alu)          severity error;

        instr <= x"0FF0F113";    -- andi x2, x1, 0xFF
        wait for 5 ns;
        assert op_alu = ALU_AND    report "andi: op_alu = "    & alu_op'image(op_alu)          severity error;

        instr <= x"00812083";    -- lw x1, 8(x2)
        wait for 5 ns;
        assert reg_write = '1'     report "lw: reg_write = "   & std_logic'image(reg_write)    severity error;
        assert mem_read = '1'      report "lw: mem_read = "    & std_logic'image(mem_read)     severity error;
        assert mem_to_reg = WB_MEM report "lw: mem_to_reg = "  & wb_sel'image(mem_to_reg)      severity error;
        assert op2_sel = '1'       report "lw: op2_sel = "     & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_I     report "lw: imm_sel = "     & imm_selector'image(imm_sel)   severity error;
        assert op_alu = ALU_ADD    report "lw: op_alu = "      & alu_op'image(op_alu)          severity error;
        assert rd_fp = '0'         report "lw: rd_fp = "       & std_logic'image(rd_fp)        severity error;

        instr <= x"0020A423";    -- sw x2, 8(x1)
        wait for 5 ns;
        assert reg_write = '0'     report "sw: reg_write = "   & std_logic'image(reg_write)    severity error;
        assert mem_write = '1'     report "sw: mem_write = "   & std_logic'image(mem_write)    severity error;
        assert op2_sel = '1'       report "sw: op2_sel = "     & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_S     report "sw: imm_sel = "     & imm_selector'image(imm_sel)   severity error;
        assert op_alu = ALU_ADD    report "sw: op_alu = "      & alu_op'image(op_alu)          severity error;
        assert rs2_fp = '0'        report "sw: rs2_fp = "      & std_logic'image(rs2_fp)       severity error;

        instr <= x"00000463";    -- beq x0, x0, 8
        wait for 5 ns;
        assert reg_write = '0'     report "beq: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert branch = '1'        report "beq: branch = "     & std_logic'image(branch)       severity error;
        assert imm_sel = IMM_B     report "beq: imm_sel = "    & imm_selector'image(imm_sel)   severity error;
        assert mem_write = '0'     report "beq: mem_write = "  & std_logic'image(mem_write)    severity error;
        assert op1_sel = OP1_PC    report "beq: op1_sel = "    & op1_selector'image(op1_sel)   severity error;
        assert op2_sel = '1'       report "beq: op2_sel = "    & std_logic'image(op2_sel)      severity error;

        instr <= x"001000EF";    -- jal x1, 2048
        wait for 5 ns;
        assert reg_write = '1'     report "jal: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert jal = '1'           report "jal: jal = "        & std_logic'image(jal)          severity error;
        assert branch = '0'        report "jal: branch = "     & std_logic'image(branch)       severity error;
        assert imm_sel = IMM_J     report "jal: imm_sel = "    & imm_selector'image(imm_sel)   severity error;
        assert mem_to_reg = WB_PC  report "jal: mem_to_reg = " & wb_sel'image(mem_to_reg)      severity error;
        assert op1_sel = OP1_PC    report "jal: op1_sel = "    & op1_selector'image(op1_sel)   severity error;
        assert op2_sel = '1'       report "jal: op2_sel = "    & std_logic'image(op2_sel)      severity error;

        instr <= x"00008067";    -- jalr x0, 0(x1)
        wait for 5 ns;
        assert jalr = '1'          report "jalr: jalr = "      & std_logic'image(jalr)         severity error;
        assert jal = '0'           report "jalr: jal = "       & std_logic'image(jal)          severity error;
        assert op1_sel = OP1_RS1   report "jalr: op1_sel = "   & op1_selector'image(op1_sel)   severity error;
        assert op2_sel = '1'       report "jalr: op2_sel = "   & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_I     report "jalr: imm_sel = "   & imm_selector'image(imm_sel)   severity error;
        assert mem_to_reg = WB_PC  report "jalr: mem_to_reg = "& wb_sel'image(mem_to_reg)      severity error;

        instr <= x"123452B7";    -- lui x5, 0x12345
        wait for 5 ns;
        assert reg_write = '1'     report "lui: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert op1_sel = OP1_ZERO  report "lui: op1_sel = "    & op1_selector'image(op1_sel)   severity error;
        assert op2_sel = '1'       report "lui: op2_sel = "    & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_U     report "lui: imm_sel = "    & imm_selector'image(imm_sel)   severity error;
        assert op_alu = ALU_ADD    report "lui: op_alu = "     & alu_op'image(op_alu)          severity error;

        instr <= x"12345297";    -- auipc x5, 0x12345
        wait for 5 ns;
        assert op1_sel = OP1_PC    report "auipc: op1_sel = "  & op1_selector'image(op1_sel)   severity error;
        assert imm_sel = IMM_U     report "auipc: imm_sel = "  & imm_selector'image(imm_sel)   severity error;

        instr <= x"00000073";    -- ecall
        wait for 5 ns;
        assert reg_write = '0'     report "ecall: reg_write = "& std_logic'image(reg_write)    severity error;
        assert mem_write = '0'     report "ecall: mem_write = "& std_logic'image(mem_write)    severity error;
        assert branch = '0' and jal = '0' and jalr = '0' report "ecall: a jump signal is active" severity error;

        ----------------------------------------------------------------------------
        -- Floating point: loads and stores (integer address, FP data)
        ----------------------------------------------------------------------------

        instr <= x"00812087";    -- flw f1, 8(x2)
        wait for 5 ns;
        assert reg_write = '1'     report "flw: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert mem_read = '1'      report "flw: mem_read = "   & std_logic'image(mem_read)     severity error;
        assert mem_to_reg = WB_MEM report "flw: mem_to_reg = " & wb_sel'image(mem_to_reg)      severity error;
        assert op2_sel = '1'       report "flw: op2_sel = "    & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_I     report "flw: imm_sel = "    & imm_selector'image(imm_sel)   severity error;
        assert op_alu = ALU_ADD    report "flw: op_alu = "     & alu_op'image(op_alu)          severity error;
        assert rs1_fp = '0'        report "flw: rs1_fp = "     & std_logic'image(rs1_fp)       severity error;  -- address from x2
        assert rd_fp = '1'         report "flw: rd_fp = "      & std_logic'image(rd_fp)        severity error;
        assert op_fp = FP_NONE     report "flw: op_fp = "      & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '0' report "flw: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"0020A427";    -- fsw f2, 8(x1)
        wait for 5 ns;
        assert reg_write = '0'     report "fsw: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert mem_write = '1'     report "fsw: mem_write = "  & std_logic'image(mem_write)    severity error;
        assert op2_sel = '1'       report "fsw: op2_sel = "    & std_logic'image(op2_sel)      severity error;
        assert imm_sel = IMM_S     report "fsw: imm_sel = "    & imm_selector'image(imm_sel)   severity error;
        assert rs1_fp = '0'        report "fsw: rs1_fp = "     & std_logic'image(rs1_fp)       severity error;  -- address from x1
        assert rs2_fp = '1'        report "fsw: rs2_fp = "     & std_logic'image(rs2_fp)       severity error;  -- data from f2
        assert op_fp = FP_NONE     report "fsw: op_fp = "      & alu_fp_op'image(op_fp)        severity error;

        ----------------------------------------------------------------------------
        -- Floating point arithmetic: dispatched to the FPU (fp_arithmetic = 1)
        ----------------------------------------------------------------------------

        instr <= x"0020F1D3";    -- fadd.s f3, f1, f2 (rm = 111, dynamic: must be ignored)
        wait for 5 ns;
        assert reg_write = '1'     report "fadd: reg_write = " & std_logic'image(reg_write)    severity error;
        assert mem_to_reg = WB_ALU report "fadd: mem_to_reg = "& wb_sel'image(mem_to_reg)      severity error;
        assert rs1_fp = '1' and rs2_fp = '1' and rd_fp = '1' report "fadd: register file flags wrong" severity error;
        assert op_fp = FP_ADD      report "fadd: op_fp = "     & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '1' report "fadd: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;
        assert mem_read = '0' and mem_write = '0' report "fadd: memory access active" severity error;

        instr <= x"082081D3";    -- fsub.s f3, f1, f2
        wait for 5 ns;
        assert reg_write = '1'     report "fsub: reg_write = " & std_logic'image(reg_write)    severity error;
        assert rs1_fp = '1' and rs2_fp = '1' and rd_fp = '1' report "fsub: register file flags wrong" severity error;
        assert op_fp = FP_SUB      report "fsub: op_fp = "     & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '1' report "fsub: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"102081D3";    -- fmul.s f3, f1, f2
        wait for 5 ns;
        assert reg_write = '1'     report "fmul: reg_write = " & std_logic'image(reg_write)    severity error;
        assert rs1_fp = '1' and rs2_fp = '1' and rd_fp = '1' report "fmul: register file flags wrong" severity error;
        assert op_fp = FP_MUL      report "fmul: op_fp = "     & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '1' report "fmul: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        ----------------------------------------------------------------------------
        -- Floating point single-cycle operations (fp_arithmetic = 0)
        ----------------------------------------------------------------------------

        instr <= x"202081D3";    -- fsgnj.s f3, f1, f2
        wait for 5 ns;
        assert reg_write = '1'     report "fsgnj: reg_write = " & std_logic'image(reg_write)   severity error;
        assert rs1_fp = '1' and rs2_fp = '1' and rd_fp = '1' report "fsgnj: register file flags wrong" severity error;
        assert op_fp = FP_SGNJ     report "fsgnj: op_fp = "    & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '0' report "fsgnj: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"202091D3";    -- fsgnjn.s f3, f1, f2
        wait for 5 ns;
        assert op_fp = FP_SGNJN    report "fsgnjn: op_fp = "   & alu_fp_op'image(op_fp)        severity error;
        assert reg_write = '1'     report "fsgnjn: reg_write = " & std_logic'image(reg_write)  severity error;

        instr <= x"2020A1D3";    -- fsgnjx.s f3, f1, f2
        wait for 5 ns;
        assert op_fp = FP_SGNJX    report "fsgnjx: op_fp = "   & alu_fp_op'image(op_fp)        severity error;
        assert reg_write = '1'     report "fsgnjx: reg_write = " & std_logic'image(reg_write)  severity error;

        instr <= x"282081D3";    -- fmin.s f3, f1, f2
        wait for 5 ns;
        assert reg_write = '1'     report "fmin: reg_write = " & std_logic'image(reg_write)    severity error;
        assert rs1_fp = '1' and rs2_fp = '1' and rd_fp = '1' report "fmin: register file flags wrong" severity error;
        assert op_fp = FP_MIN      report "fmin: op_fp = "     & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '0' report "fmin: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"282091D3";    -- fmax.s f3, f1, f2
        wait for 5 ns;
        assert op_fp = FP_MAX      report "fmax: op_fp = "     & alu_fp_op'image(op_fp)        severity error;
        assert reg_write = '1'     report "fmax: reg_write = " & std_logic'image(reg_write)    severity error;

        -- Comparisons: FP sources, integer destination
        instr <= x"A02081D3";    -- fle.s x3, f1, f2
        wait for 5 ns;
        assert reg_write = '1'     report "fle: reg_write = "  & std_logic'image(reg_write)    severity error;
        assert rs1_fp = '1' and rs2_fp = '1' report "fle: source flags wrong" severity error;
        assert rd_fp = '0'         report "fle: rd_fp = "      & std_logic'image(rd_fp)        severity error;
        assert op_fp = FP_LE       report "fle: op_fp = "      & alu_fp_op'image(op_fp)        severity error;
        assert fp_arithmetic = '0' report "fle: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"A02091D3";    -- flt.s x3, f1, f2
        wait for 5 ns;
        assert op_fp = FP_LT       report "flt: op_fp = "      & alu_fp_op'image(op_fp)        severity error;
        assert rd_fp = '0'         report "flt: rd_fp = "      & std_logic'image(rd_fp)        severity error;

        instr <= x"A020A1D3";    -- feq.s x3, f1, f2
        wait for 5 ns;
        assert op_fp = FP_EQ       report "feq: op_fp = "      & alu_fp_op'image(op_fp)        severity error;
        assert rd_fp = '0'         report "feq: rd_fp = "      & std_logic'image(rd_fp)        severity error;

        ----------------------------------------------------------------------------
        -- Conversions: rs2 field selects signed / unsigned, it is not a register
        ----------------------------------------------------------------------------

        instr <= x"C000F1D3";    -- fcvt.w.s x3, f1
        wait for 5 ns;
        assert reg_write = '1'     report "fcvt.w.s: reg_write = " & std_logic'image(reg_write) severity error;
        assert rs1_fp = '1'        report "fcvt.w.s: rs1_fp = "    & std_logic'image(rs1_fp)    severity error;
        assert rs2_fp = '0'        report "fcvt.w.s: rs2_fp = "    & std_logic'image(rs2_fp)    severity error;
        assert rd_fp = '0'         report "fcvt.w.s: rd_fp = "     & std_logic'image(rd_fp)     severity error;
        assert op_fp = FP_CVT_WS   report "fcvt.w.s: op_fp = "     & alu_fp_op'image(op_fp)     severity error;
        assert fp_arithmetic = '1' report "fcvt.w.s: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"C010F1D3";    -- fcvt.wu.s x3, f1
        wait for 5 ns;
        assert op_fp = FP_CVT_WUS  report "fcvt.wu.s: op_fp = "    & alu_fp_op'image(op_fp)     severity error;
        assert rs2_fp = '0'        report "fcvt.wu.s: rs2_fp = "   & std_logic'image(rs2_fp)    severity error;
        assert fp_arithmetic = '1' report "fcvt.wu.s: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"D000F1D3";    -- fcvt.s.w f3, x1
        wait for 5 ns;
        assert reg_write = '1'     report "fcvt.s.w: reg_write = " & std_logic'image(reg_write) severity error;
        assert rs1_fp = '0'        report "fcvt.s.w: rs1_fp = "    & std_logic'image(rs1_fp)    severity error;
        assert rs2_fp = '0'        report "fcvt.s.w: rs2_fp = "    & std_logic'image(rs2_fp)    severity error;
        assert rd_fp = '1'         report "fcvt.s.w: rd_fp = "     & std_logic'image(rd_fp)     severity error;
        assert op_fp = FP_CVT_SW   report "fcvt.s.w: op_fp = "     & alu_fp_op'image(op_fp)     severity error;
        assert fp_arithmetic = '1' report "fcvt.s.w: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"D010F1D3";    -- fcvt.s.wu f3, x1
        wait for 5 ns;
        assert op_fp = FP_CVT_SWU  report "fcvt.s.wu: op_fp = "    & alu_fp_op'image(op_fp)     severity error;
        assert rd_fp = '1'         report "fcvt.s.wu: rd_fp = "    & std_logic'image(rd_fp)     severity error;
        assert fp_arithmetic = '1' report "fcvt.s.wu: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        ----------------------------------------------------------------------------
        -- Moves: executed as ALU ADD rs1 + x0, only the register files change
        ----------------------------------------------------------------------------

        instr <= x"E00081D3";    -- fmv.x.w x3, f1
        wait for 5 ns;
        assert reg_write = '1'     report "fmv.x.w: reg_write = "  & std_logic'image(reg_write) severity error;
        assert rs1_fp = '1'        report "fmv.x.w: rs1_fp = "     & std_logic'image(rs1_fp)    severity error;
        assert rs2_fp = '0'        report "fmv.x.w: rs2_fp = "     & std_logic'image(rs2_fp)    severity error;  -- reads x0 = 0
        assert rd_fp = '0'         report "fmv.x.w: rd_fp = "      & std_logic'image(rd_fp)     severity error;
        assert op_alu = ALU_ADD    report "fmv.x.w: op_alu = "     & alu_op'image(op_alu)       severity error;
        assert op1_sel = OP1_RS1   report "fmv.x.w: op1_sel = "    & op1_selector'image(op1_sel) severity error;
        assert op2_sel = '0'       report "fmv.x.w: op2_sel = "    & std_logic'image(op2_sel)   severity error;
        assert mem_to_reg = WB_ALU report "fmv.x.w: mem_to_reg = " & wb_sel'image(mem_to_reg)  severity error;
        assert op_fp = FP_NONE     report "fmv.x.w: op_fp = "      & alu_fp_op'image(op_fp)     severity error;
        assert fp_arithmetic = '0' report "fmv.x.w: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"F00081D3";    -- fmv.w.x f3, x1
        wait for 5 ns;
        assert reg_write = '1'     report "fmv.w.x: reg_write = "  & std_logic'image(reg_write) severity error;
        assert rs1_fp = '0'        report "fmv.w.x: rs1_fp = "     & std_logic'image(rs1_fp)    severity error;
        assert rs2_fp = '0'        report "fmv.w.x: rs2_fp = "     & std_logic'image(rs2_fp)    severity error;
        assert rd_fp = '1'         report "fmv.w.x: rd_fp = "      & std_logic'image(rd_fp)     severity error;
        assert op_alu = ALU_ADD    report "fmv.w.x: op_alu = "     & alu_op'image(op_alu)       severity error;
        assert op2_sel = '0'       report "fmv.w.x: op2_sel = "    & std_logic'image(op2_sel)   severity error;
        assert op_fp = FP_NONE     report "fmv.w.x: op_fp = "      & alu_fp_op'image(op_fp)     severity error;

        ----------------------------------------------------------------------------
        -- Unsupported / invalid encodings: nothing must be written
        ----------------------------------------------------------------------------

        instr <= x"E00091D3";    -- fclass.s x3, f1 (same funct7 as fmv.x.w, funct3 = 001)
        wait for 5 ns;
        assert reg_write = '0'     report "fclass: reg_write = "   & std_logic'image(reg_write) severity error;

        instr <= x"182081D3";    -- fdiv.s f3, f1, f2 (not in the subset)
        wait for 5 ns;
        assert reg_write = '0'     report "fdiv: reg_write = "     & std_logic'image(reg_write) severity error;
        assert op_fp = FP_NONE     report "fdiv: op_fp = "         & alu_fp_op'image(op_fp)     severity error;
        assert fp_arithmetic = '0' report "fdiv: fp_arithmetic = " & std_logic'image(fp_arithmetic) severity error;

        instr <= x"2020B1D3";    -- fsgnj family with funct3 = 011 (invalid)
        wait for 5 ns;
        assert reg_write = '0'     report "fsgnj 011: reg_write = " & std_logic'image(reg_write) severity error;

        report "tb_control_unit: tests finished.";
        wait;
    end process;
end architecture;