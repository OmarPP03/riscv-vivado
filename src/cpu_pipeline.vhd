library ieee;
use ieee.std_logic_1164.all;    
use ieee.numeric_std.all; 
use work.rv_pkg.all;

entity cpu_pipeline is
	
	generic (MEM_FILE : string := "program.mem");
	
	port(
	
		clk   : in std_logic;
		reset : in std_logic;
		
		dbg_pc    : out std_logic_vector(31 downto 0);
		dbg_instr : out std_logic_vector(31 downto 0);
		
        -- State machine not needed anymore
        dbg_finish : out std_logic;  -- finished instruction => mem_to_wb.valid = 1
        dbg_halt   : out std_logic;  -- instruction is jal x0, 0

		dbg_rd_we    : out std_logic;
		dbg_rd_addr  : out std_logic_vector(4 downto 0);
		dbg_rd_value : out std_logic_vector(31 downto 0);
		dbg_rd_fp    : out std_logic
	
	);

end entity cpu_pipeline;

architecture behavioural of cpu_pipeline is

    -- Pipeline registers (initialized to zero with reset)
    signal if_id  : if_to_id;
    signal id_ex  : id_to_ex;
    signal ex_mem : ex_to_mem;
    signal mem_wb : mem_to_wb;

    -- Latched outputs are replaced by pipeline register fields
    -- State machine enables now come from pip registers

    -- PIPELINE STATE wires

    signal pc_plus_4   	 : std_logic_vector(31 downto 0);  -- IF : PC + 4 
    signal halt_is     	 : std_logic;                      -- ID : instruction is jal x0, x0
    signal branch_true 	 : std_logic;                      -- EX : branch needs to be taken 
    signal target      	 : std_logic_vector(31 downto 0);  -- EX : branch target
    signal dmem_en     	 : std_logic;                      -- MEM: data memory enable
    signal rg_file_en  	 : std_logic;                      -- WB : reg_file enable
	signal fp_rg_file_en : std_logic;					   -- fp_reg_file enable

	-- FETCH STATE wires
	-- Keep PC lenght 32 bits to avoid zero extension when its used as ALU operand (auipc, jal)
	
	signal pc      : std_logic_vector(31 downto 0) := (others => '0');  -- PC register, current PC 
	signal imem_en : std_logic;											-- Pipeline store register enable 
	signal instr   : std_logic_vector(31 downto 0);                     -- Instruction memory output
	
	
	-- DECODE STATE wires
	
	-- RV32I instruction fields
	signal funct3 : std_logic_vector(2 downto 0);
	signal funct7 : std_logic_vector(6 downto 0);
	signal opcode : std_logic_vector(6 downto 0);
	signal rs1    : std_logic_vector(4 downto 0);
	signal rs2    : std_logic_vector(4 downto 0);
	signal rd     : std_logic_vector(4 downto 0);
	
	-- Control unit outputs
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
	-- FP control outputs
	signal rs1_fp 	 	 : std_logic;  
	signal rs2_fp	 	 : std_logic;
	signal rd_fp	  	 : std_logic;
	signal op_fp 	  	 : alu_fp_op;  
	signal fp_arithmetic : std_logic;  

	-- imm_gen and reg_file outputs
	signal immediate	: std_logic_vector(31 downto 0);
	signal rs1_value	: std_logic_vector(31 downto 0);
	signal rs2_value 	: std_logic_vector(31 downto 0);
	signal fp_rs1_value : std_logic_vector(31 downto 0);
	signal fp_rs2_value : std_logic_vector(31 downto 0);
	
	-- Select between integer and float values
	signal rs1_sel_value : std_logic_vector(31 downto 0);
	signal rs2_sel_value : std_logic_vector(31 downto 0);

    -- Stall if we have lw x4, ... before add x5, x4, x4 example
    signal stall : std_logic;
	
	
	-- EXECUTE STATE wires
	
	-- Output of mux for operand selection before ALU
	signal alu_a : std_logic_vector(31 downto 0);
	signal alu_b : std_logic_vector(31 downto 0);
	
	-- ALU outputs and comparator output for branch condition
	signal alu_result : std_logic_vector(31 downto 0);
	signal branch_cond   : std_logic;

    -- Data forwarding signals
    signal mem_fwd_value : std_logic_vector(31 downto 0);
    signal rs1_fwd       : std_logic_vector(31 downto 0);
	signal rs2_fwd       : std_logic_vector(31 downto 0);

	-- FP execute unit inputs 
	signal fp_res    : std_logic_vector(31 downto 0);
	signal ex_result : std_logic_vector(31 downto 0);


	-- MEM/WRITE STATE wires
	
	-- d_mem output and rd_value to write in reg_file, plus pipeline store enable
	signal mem_out      : std_logic_vector(31 downto 0);
	signal rd_value     : std_logic_vector(31 downto 0);
    signal dmem_we      : std_logic;
    signal wb_fwd_value : std_logic_vector(31 downto 0);
	
begin 



	-- Initiate instances of every component
	
	ime : entity work.instruction_memory(behavioural) generic map (MEM_FILE => MEM_FILE)
		port map (
			addr  => pc(11 downto 2),
			instr => instr,
			clk   => clk,
			p_en  => imem_en 
		);
		
	rg_file : entity work.register_file(behavioural)
		generic map (ZERO_REG => true)
		port map(
			data_wr  => rd_value,               
			rd_addr  => mem_wb.rd,    -- from WB
			rs1_addr => rs1,          -- from ID
			rs2_addr => rs2,  
			clk 	 => clk, 
			w_enable => rg_file_en,         
			data1    => rs1_value, 
			data2	 => rs2_value	
		);
		
	fp_rg_file : entity work.register_file(behavioural)
		generic map (ZERO_REG => false)
		port map(
			data_wr  => rd_value,               
			rd_addr  => mem_wb.rd,    -- from WB
			rs1_addr => rs1,          -- from ID
			rs2_addr => rs2,  
			clk 	 => clk, 
			w_enable => fp_rg_file_en,         
			data1    => fp_rs1_value, 
			data2	 => fp_rs2_value	
		);
		
	ctr_unit : entity work.control_unit(behavioural)
		port map(
			op_code   	  => opcode,
			funct3     	  => funct3,
			funct7     	  => funct7,
			rs2_field  	  => rs2,
			reg_write  	  => reg_write,
			op1_sel    	  => op1_sel,
			op2_sel    	  => op2_sel,
			mem_read  	  => mem_read,
			mem_write 	  => mem_write,
			mem_to_reg 	  => mem_to_reg,
			op_alu   	  => op_alu,
			imm_sel   	  => imm_sel,
			branch	 	  => branch,
			jal		  	  => jal,
			jalr	  	  => jalr,
			rs1_fp 	 	  => rs1_fp,
			rs2_fp	 	  => rs2_fp,
			rd_fp	  	  => rd_fp,
			op_fp 	  	  => op_fp, 
			fp_arithmetic => fp_arithmetic
		);
		
	im_gen : entity work.immediate_generator(behavioural)
		port map(
			instr     => instr,
			immediate => immediate,
			imm_sel   => imm_sel
		);
		
	comprtr : entity work.comparator(behavioural)
		port map(
            -- Forwarded operators
			rs1         => rs1_fwd,
			rs2         => rs2_fwd,
			funct3      => id_ex.funct3,
			branch_cond => branch_cond
		);
		
	alu_comp : entity work.alu(behavioural)
		port map(
			a  	   => alu_a,
			b      => alu_b,
			op_alu => id_ex.op_alu,
			res    => alu_result
		);
	
	fp_alu_unit : entity work.fp_unit(behavioural)
		port map(
			-- Use forwarded operands 
			a 	  => rs1_fwd,
			b	  => rs2_fwd,
			op_fp => id_ex.op_fp,
			res   => fp_res
		);
		
	dme : entity work.data_memory(behavioural)
		port map(
			clk      => clk,
			p_en     => dmem_en,
			addr     => ex_mem.alu_res(13 downto 0),
			din      => ex_mem.rs2_value,
			w_enable => dmem_we,
			funct3   => ex_mem.funct3,
			dout     => mem_out
		);
		
	
		
	-- Connect wires to port
	dbg_pc       <= pc;
	dbg_instr    <= instr;
	dbg_rd_we    <= rg_file_en or fp_rg_file_en;
	dbg_rd_addr  <= mem_wb.rd;
	dbg_rd_value <= rd_value; 
	dbg_rd_fp    <= mem_wb.rd_fp;
    dbg_finish   <= mem_wb.valid;
    dbg_halt     <= mem_wb.valid and mem_wb.halt;   
	
	-- Instruction fields
	opcode <= instr(6 downto 0);
	rd     <= instr(11 downto 7);
	funct3 <= instr(14 downto 12);
	rs1    <= instr(19 downto 15);
	rs2    <= instr(24 downto 20);
	funct7 <= instr(31 downto 25);


    -- IF
    pc_plus_4 <= std_logic_vector(unsigned(pc) + 4);

    -- ID 
    halt_is <= '1' when instr = x"0000006F" else '0';

    -- Stalling in case we load a register and the next instruction uses it as a source operand
    -- Extended to two cycles to avoid using loaded data during EX in the same cycle it comes out of WB 
    stall <= '1' when if_id.valid = '1' and
          ((id_ex.valid  = '1' and id_ex.mem_read  = '1' and (reg_match(id_ex.rd,  id_ex.rd_fp,  rs1, rs1_fp) or reg_match(id_ex.rd,  id_ex.rd_fp,  rs2, rs2_fp)))
        or (ex_mem.valid = '1' and ex_mem.mem_read = '1' and (reg_match(ex_mem.rd, ex_mem.rd_fp, rs1, rs1_fp) or reg_match(ex_mem.rd, ex_mem.rd_fp, rs2, rs2_fp))))
         else '0';

    imem_en   <= not stall;
	--Select integer or fp operation
	rs1_sel_value <= fp_rs1_value when rs1_fp = '1' else rs1_value;
	rs2_sel_value <= fp_rs2_value when rs2_fp = '1' else rs2_value;

    -- EX

    -- Forwarded result for ALU multiplexer
    with id_ex.op1_sel select alu_a <= (others => '0') when OP1_ZERO,
                                       id_ex.pc when OP1_PC,
                                       rs1_fwd when OP1_RS1;            
    alu_b        <= rs2_fwd when id_ex.op2_sel = '0' else id_ex.imm_value;
    branch_true  <= id_ex.valid and (id_ex.jal or id_ex.jalr or (id_ex.branch and branch_cond));
    target       <= alu_result(31 downto 1) & '0' when id_ex.jalr = '1' else alu_result; -- jalr lsb is always 0
    -- (Enable read or/and write for data memory)
    dmem_en <= ex_mem.valid and (ex_mem.mem_read or ex_mem.mem_write);
    dmem_we <= ex_mem.valid and ex_mem.mem_write;

	-- Choose between ALU result or FP result
	ex_result <= fp_res when id_ex.op_fp /= FP_NONE else alu_result;
	

    -- Data forwarding: 

    -- Physically remove mem_out -> ALU path in case of a stall in MEM, to avoid using the critical path
    wb_fwd_value <= mem_wb.pc_plus_4 when mem_wb.mem_to_reg = WB_PC else mem_wb.alu_res;   

    mem_fwd_value <= ex_mem.pc_plus_4 when ex_mem.mem_to_reg = WB_PC else ex_mem.alu_res;

    rs1_fwd <= mem_fwd_value when ex_mem.valid = '1' and ex_mem.reg_write = '1' and reg_match(ex_mem.rd, ex_mem.rd_fp, id_ex.rs1, id_ex.rs1_fp) else
			   wb_fwd_value  when mem_wb.valid = '1' and mem_wb.reg_write = '1' and reg_match(mem_wb.rd, mem_wb.rd_fp, id_ex.rs1, id_ex.rs1_fp) else
               id_ex.rs1_value;

    rs2_fwd <= mem_fwd_value when ex_mem.valid = '1' and ex_mem.reg_write = '1' and reg_match(ex_mem.rd, ex_mem.rd_fp, id_ex.rs2, id_ex.rs2_fp) else
               wb_fwd_value  when mem_wb.valid = '1' and mem_wb.reg_write = '1' and reg_match(mem_wb.rd, mem_wb.rd_fp, id_ex.rs2, id_ex.rs2_fp) else
               id_ex.rs2_value;

    -- WB
    rg_file_en	  <= mem_wb.valid and mem_wb.reg_write and not mem_wb.rd_fp;
	fp_rg_file_en <= mem_wb.valid and mem_wb.reg_write and mem_wb.rd_fp;
    with mem_wb.mem_to_reg select rd_value <= mem_wb.alu_res when WB_ALU,
                                              mem_wb.pc_plus_4 when WB_PC,
                                              mem_out when WB_MEM;
    

    process(clk) begin
        if rising_edge(clk) then
            if reset = '1' then
                pc <= (others => '0');
                if_id.valid  <= '0';
                id_ex.valid  <= '0';
                ex_mem.valid <= '0';
                mem_wb.valid <= '0';
            else    
                
                -- IF to ID

                -- Keep on the same instruction if a stall is detected
                if branch_true = '1' then
                    pc          <= target;
                    if_id.valid <= '0';
                elsif stall = '0' then
                    pc          <= pc_plus_4;
                    if_id.valid <= '1';
                end if;

                -- Not relevant when valid = 0
                if stall = '0' then
                    if_id.pc <= pc;
                end if;

                -- ID to EX

                -- Let the load instruction get to WB and make the next instruction wait. 
                -- Let the flush happen in case of a branch/jump.
                -- Both cost 2 cycles
                if stall = '1' or branch_true = '1' then 
                    id_ex.valid <= '0';
                else
                    id_ex.valid <= if_id.valid;
                end if;

                id_ex.pc    <= if_id.pc;
                id_ex.rs1_value <= rs1_sel_value;
                id_ex.rs2_value <= rs2_sel_value;
                id_ex.imm_value <= immediate;
                id_ex.rs1 <= rs1;
                id_ex.rs2 <= rs2;
                id_ex.rd <= rd;
                id_ex.op1_sel <= op1_sel;
                id_ex.op2_sel <= op2_sel;
                id_ex.op_alu <= op_alu;
                id_ex.funct3 <= funct3;
                id_ex.reg_write <= reg_write;
                id_ex.mem_read <= mem_read;
                id_ex.mem_write <= mem_write;
                id_ex.mem_to_reg <= mem_to_reg;
                id_ex.branch <= branch;
                id_ex.jal <= jal;
                id_ex.jalr <= jalr;
				id_ex.rs1_fp <= rs1_fp;  
				id_ex.rs2_fp <= rs2_fp;  
				id_ex.rd_fp <= rd_fp;
				id_ex.op_fp  <= op_fp;   
				id_ex.fp_arithmetic <= fp_arithmetic;
                id_ex.halt <= halt_is;
                

                -- EX to MEM 
                ex_mem.valid <= id_ex.valid;
                ex_mem.pc_plus_4 <= std_logic_vector(unsigned(id_ex.pc) + 4);
                ex_mem.rd <= id_ex.rd;
				ex_mem.rd_fp <= id_ex.rd_fp;
                ex_mem.alu_res <= ex_result;
                ex_mem.funct3 <= id_ex.funct3;
                ex_mem.reg_write <= id_ex.reg_write;
                ex_mem.mem_read <= id_ex.mem_read;
                ex_mem.mem_write <= id_ex.mem_write;
                ex_mem.mem_to_reg <= id_ex.mem_to_reg;
                ex_mem.rs2_value <= rs2_fwd;            -- for addi x11, ... followed by sw x11, ...
                ex_mem.halt <= id_ex.halt;

                -- MEM to WB
                mem_wb.valid <= ex_mem.valid;
                mem_wb.pc_plus_4 <= ex_mem.pc_plus_4;
                mem_wb.rd <= ex_mem.rd;
				mem_wb.rd_fp <= ex_mem.rd_fp;
                mem_wb.alu_res <= ex_mem.alu_res;
                mem_wb.reg_write <= ex_mem.reg_write;
                mem_wb.mem_to_reg <= ex_mem.mem_to_reg;
                mem_wb.halt <= ex_mem.halt;
            end if;
        end if;
    end process;



end architecture;