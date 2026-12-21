library ieee;
use ieee.std_logic_1164.all;

package rv_pkg is

    type alu_op is(
        ALU_ADD, ALU_SUB,
        ALU_SLT,   -- Set Less Than 
        ALU_SLTU,  -- Set Less Than Unsigned
        ALU_SLL,   -- Shift Left Logical
        ALU_SRL,   -- Shift Right Logical
        ALU_SRA,   -- Shift Right Arithemetic (keeps sign bit)
        ALU_AND, ALU_XOR, ALU_OR
    );
	
	type alu_fp_op is (
		FP_NONE, -- FP unit not needed      
		FP_ADD, FP_SUB, FP_MUL,
		FP_SGNJ, FP_SGNJN, FP_SGNJX, 				  -- Sign injection: exponent and significand from rs1 and sgnb/inverted sgnb/xor from rs2
		FP_MIN, FP_MAX, FP_EQ, FP_LT, FP_LE,		  -- min(a,b), max(a,b), a = b (boolean), a < b, a <= b  
		FP_CVT_WS, FP_CVT_WUS, FP_CVT_SW, FP_CVT_SWU  -- float to signed int, float to unsigned int, viceversa
	);
	
	type imm_selector is(
		IMM_I,     -- One source, one immediate
		IMM_S,     -- Store operations
		IMM_B,     -- Branch operations
		IMM_U,     -- LUI instructions: lui, auipc
		IMM_J      -- Jump operations: jal
	);

    type wb_sel is(
        WB_ALU,    -- data sent to reg_file comes from ALU output
        WB_PC,     -- data sent to reg_file comes from rd (pc + 4)
        WB_MEM     -- data sent to reg_file comes from memory
    );

    type op1_selector is(
        OP1_ZERO,  -- used by lui rd, imm (0 + imm)
        OP1_PC,    -- used by auipc rd, imm (PC + imm)
        OP1_RS1    -- every other operand
    );
	
	type sm_state is (
		S_FETCH,   -- Fetch instruction stage
		S_DECODE,  -- Decoding instruction state
		S_EXECUTE, -- Execute instruction stage
		S_MEMW     -- Memory/write stage
	);
	
	-- Function for stall detection / forwarding to keep code more readable 
	function reg_match(rd : std_logic_vector(4 downto 0); rd_fp : std_logic; rs : std_logic_vector(4 downto 0); rs_fp : std_logic) return boolean;

    -- Pipeline registers
    type if_to_id is record

        valid : std_logic;
        
        -- PC of fetched instruction 
        pc     : std_logic_vector(31 downto 0);

    end record;

    type id_to_ex is record

        valid     : std_logic;
        pc        : std_logic_vector(31 downto 0);
        
        -- Latched from reg_file and imm_gen
        rs1_value, rs2_value, imm_value : std_logic_vector(31 downto 0);

        -- Forwarding
        rs1, rs2, rd : std_logic_vector(4 downto 0);
        
        -- Latched from control unit
        op1_sel   : op1_selector;
        op2_sel   : std_logic;
        op_alu    : alu_op;
        funct3    : std_logic_vector(2 downto 0);

        -- Non-latched from control unit. imm_sel already present in imm_value
        reg_write, mem_read, mem_write : std_logic;
        mem_to_reg                     : wb_sel;
        branch, jal, jalr	           : std_logic;
		
		-- FP from control unit
		rs1_fp, rs2_fp, rd_fp : std_logic; 
		op_fp 				  : alu_fp_op; 
		fp_arithmetic		  : std_logic;   

        -- Debug for testbench (instruction is jal x0, 0)
        halt : std_logic;

    end record;

    type ex_to_mem is record

        valid     : std_logic;
        pc_plus_4 : std_logic_vector(31 downto 0);

        -- Carried until WB
        rd    : std_logic_vector(4 downto 0);
		rd_fp : std_logic;

        -- ALU latched output
        alu_res     : std_logic_vector(31 downto 0);

        -- For d_mem
        funct3                         : std_logic_vector(2 downto 0);
        mem_to_reg                     : wb_sel;
        reg_write, mem_read, mem_write : std_logic;

        -- Store data
        rs2_value : std_logic_vector(31 downto 0);

        halt : std_logic;

    end record;

    type mem_to_wb is record

        valid     : std_logic;

        -- pc_plus_4 written in rd by jal/jalr during WB
        pc_plus_4 : std_logic_vector(31 downto 0);
        rd        : std_logic_vector(4 downto 0);
		rd_fp 	  : std_logic;

        alu_res    : std_logic_vector(31 downto 0);
        reg_write  : std_logic;
        mem_to_reg : wb_sel;

        -- Select I/O operation 
        io_sel : std_logic;

        halt : std_logic;
        
    end record;

end package rv_pkg;

package body rv_pkg is 

	function reg_match(rd : std_logic_vector(4 downto 0); rd_fp : std_logic; rs : std_logic_vector(4 downto 0); rs_fp : std_logic) return boolean is
	begin
        return rd = rs and rd_fp = rs_fp and (rd /= "00000" or rd_fp = '1');
    end function;

end package body rv_pkg;
