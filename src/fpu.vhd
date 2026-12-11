library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rv_pkg.all;

entity fpu is

    port(
        clk, reset : in std_logic;
        start      : in std_logic; -- 1 cycle for long FP operation
        op         : in alu_fp_op; -- is arithmetic 
        a, b       : in std_logic_vector(31 downto 0);
        ack        : in std_logic; -- pipeline wrote res, back to idle
		
		-- Rounding Mode field, used for converting operations
		-- 001 			   => Round towards zero (C compiles (int)x casts like this)
		-- Everything else => default Round to Nearest, ties to Even (default)
		rm 		   : in std_logic_vector(2 downto 0); 

        busy       : out std_logic; -- operation in progress
        done       : out std_logic; -- res held until ack
        res        : out std_logic_vector(31 downto 0)    
    );

end entity fpu;

architecture behavioural of fpu is

    -- Priority encoder: used to normalize the leading zero count of the sum
    function prioenc(v : unsigned(26 downto 0)) return natural is
    begin
        for i in 26 downto 0 loop
            if v(i) = '1' then return 26 - i; end if;
        end loop;
        return 27;
    end function;
	
	-- Priority encoder for MUL: pre-normalizes subnormal operands 
	function prioencmul(v : unsigned(23 downto 0)) return natural is
	begin
		for i in 23 downto 0 loop
			if v(i) = '1' then return 23 - i; end if;
		end loop;
		return 24;
	end function;
	
	-- Priority encoder for CVT operations: normalize 32 bit integers
	function prioenccnv(v : unsigned(31 downto 0)) return natural is
	begin
		for i in 31 downto 0 loop
			if v(i) = '1' then return 31 - i; end if;
		end loop;
		return 32;
	end function;


    -- Operation state
    type fpu_state is (F_IDLE, F_SWAP, F_ALIGN, F_ADD, F_NORM, F_ROUND, F_DONE,  -- Default states for all operations + ADD/SUB
					   F_MUL1, F_MUL2,									 -- MUL states
					   F_ITOF, F_FTOI1, F_FTOI2);						 -- Conversion states
    signal state : fpu_state;


    -- operands latched on start
    signal a_q, b_q : std_logic_vector(31 downto 0);    
    signal sub_q    : std_logic; 						-- 1 if op = FP_SUB
	signal op_q    : alu_fp_op;							-- Needed for conversion: F_ITOF serves both .S.W and .S.WU, F_FTOI2 serves .W.S and .WU.S
	signal rtz_q   : std_logic;							-- Conversion mode


    -- cycle 1 combinational
    signal a_ge_b          : std_logic;
    signal big, small      : std_logic_vector(31 downto 0);
    signal sgn_big, sgn_sm : std_logic;
    signal e_big, e_sm     : unsigned(7 downto 0);       -- exponent, 0 treated as 1 (subnormal)
    signal m_big, m_sm     : unsigned(26 downto 0);      -- 1.mantissa & G R S  (24 + 3 bits)
    signal diff            : unsigned(7 downto 0);       -- exponent difference
    signal h_big, h_small  : std_logic;                  -- '1' if exp /= 0 (hidden bit)
    signal m_sm_sh         : unsigned(26 downto 0);
    signal sticky          : std_logic;
	

    -- Infra-state registers

	-- VIVADO UPDATE: split align in two phases -> SWAP does comparison, swap and diff, and save to register. ALIGN uses those values to shift and check sticky bit. 
	-- Cycle 1 (swap)
	signal m_big_s, m_sm_s : unsigned(26 downto 0);
	signal e_big_s, diff_s : unsigned(7 downto 0);
	signal sgn_big_s, sgn_sm_s : std_logic;
    -- Cycle 2 (align)
    signal m_big_q, m_sm_q  : unsigned(26 downto 0);
    -- signal e_big_q          : unsigned(7 downto 0) := x"01"; -- avoid bound check failure. Removed after the addition of e_q for F_MUL
	signal e_q 	   : signed(9 downto 0) := to_signed(1, 10);
    signal sgn_q, eff_sub_q : std_logic;
    -- special cases (cycle 2)
    signal a_nan, b_nan, a_inf, b_inf : std_logic;
    signal special_q                  : std_logic;
    signal special_res_q              : std_logic_vector(31 downto 0);
    -- Cycle 3 (add, sub)
    signal sum_q            : unsigned(27 downto 0);   -- one extra bit for the carry
    -- cycle 4 (normalize)
    signal prio, sh   : natural range 0 to 27;
    signal norm_m   : unsigned(26 downto 0);
    signal norm_e   : unsigned(8 downto 0);
    signal zero_q   : std_logic;
    -- cycle 5 (round)
    signal round_up : std_logic;
    signal mant     : unsigned(24 downto 0);
    signal exp_fin  : unsigned(8 downto 0);
    signal frac_fin : unsigned(22 downto 0);
    signal res_q    : std_logic_vector(31 downto 0);
	
	
	-- Multiplication
	-- Shared exponent for FADD and FMUL (replaces e_big_q): FMUL can go below 1 or above 255
	signal mul_sgn : std_logic;

	-- FMUL cycle 1 (combinational)
	signal a_zero, b_zero : std_logic;
	signal ha, hb         : std_logic;                -- hidden bits
	signal ma, mb         : unsigned(23 downto 0);    -- hidden & fraction
	signal lza, lzb       : natural range 0 to 24;
	signal mul_e          : signed(9 downto 0);
	-- FMUL registers and product
	signal ma_q, mb_q     : unsigned(23 downto 0);
	signal prod           : unsigned(47 downto 0);
	-- Denormalization (result exponent < 1)
	signal dn_full        : unsigned(27 downto 0);
	signal dn_sticky      : std_logic;
	-- VIVADO UPDATE: latch shift amount to compute it 1 cycle early
	signal dn_amt_q       : natural range 0 to 31 := 0;
	
	-- Conversion
	-- int to float
	signal i_sgn   : std_logic;
	signal i_mag   : unsigned(31 downto 0);
	signal i_lz    : natural range 0 to 32;
	signal i_m32   : unsigned(31 downto 0);
	-- float to int
	signal f_sa     : natural range 0 to 63;
	signal f_w      : unsigned(57 downto 0);
	signal f_sticky : std_logic;
	signal w_q      : unsigned(34 downto 0);    -- integer (33 bits) & G & R
	signal st_q, big_q, nan_q : std_logic;
	signal rup      : std_logic;
	signal mag      : unsigned(33 downto 0);
	

begin

    -- Find if operands NaN or +-inf
    a_nan <= '1' when a_q(30 downto 23) = x"FF" and unsigned(a_q(22 downto 0)) /= 0 else '0';
    b_nan <= '1' when b_q(30 downto 23) = x"FF" and unsigned(b_q(22 downto 0)) /= 0 else '0';
    a_inf <= '1' when a_q(30 downto 23) = x"FF" and unsigned(a_q(22 downto 0)) = 0 else '0';
    b_inf <= '1' when b_q(30 downto 23) = x"FF" and unsigned(b_q(22 downto 0)) = 0 else '0';

    -- Compare operands magnitude
    a_ge_b <= '1' when unsigned(a_q(30 downto 0)) >= unsigned(b_q(30 downto 0)) else '0';
    big    <= a_q when a_ge_b = '1' else b_q;
    small  <= b_q when a_ge_b = '1' else a_q;

    -- a - b = a + (-b)
    sgn_big <= a_q(31)              when a_ge_b = '1' else b_q(31) xor sub_q;
    sgn_sm  <= b_q(31) xor sub_q    when a_ge_b = '1' else a_q(31);

    h_big   <= '0' when big(30 downto 23) = x"00" else '1';
    h_small <= '0' when small(30 downto 23) = x"00" else '1';
    -- Exponents: a subnormal (exponent 0) behaves like exponent 1 with hidden bit 0
    e_big <= x"01" when big(30 downto 23)   = x"00" else unsigned(big(30 downto 23));
    e_sm  <= x"01" when small(30 downto 23) = x"00" else unsigned(small(30 downto 23));

    -- Mantissas: hidden bit & 23 bits & "000" (guard, round, sticky)
    m_big <= unsigned(h_big & big(22 downto 0) & "000");
    m_sm  <= unsigned(h_small & small(22 downto 0) & "000");

    -- Alignment: only the small operand is shifted
    diff       <= e_big - e_sm;
    m_sm_sh <= shift_right(m_sm_s, to_integer(diff_s));
    -- sticky bit (OR of all discarded bits)
    sticky  <= '1' when shift_left(m_sm_sh, to_integer(diff_s)) /= m_sm_s else '0';

    -- Normalize: limit left shift so that exponent does not go below 1 after addition/subtraction 
    prio <= prioenc(sum_q(26 downto 0));
    sh <= 0 when e_q < 1 else minimum(prio, to_integer(e_q) - 1);
	
	-- Denormalization: if the exponent is < 1, shift right by (1 - e) and set the exponent to 1
	dn_full   <= shift_right(sum_q, dn_amt_q);
	dn_sticky <= '1' when shift_left(dn_full, dn_amt_q) /= sum_q else '0';

    -- Round: round to nearest, ties to even
    round_up <= norm_m(2) and (norm_m(1) or norm_m(0) or norm_m(3));
    mant     <= ('0' & norm_m(26 downto 3)) + 1 when round_up = '1' else ('0' & norm_m(26 downto 3));
    exp_fin  <= norm_e + 1 when mant(24) = '1' else
                norm_e     when mant(23) = '1' else
                (others => '0');   -- subnormal
    frac_fin <= mant(23 downto 1) when mant(24) = '1' else mant(22 downto 0);
	
	
	-- FMUL1: unpacking
	mul_sgn <= a_q(31) xor b_q(31);
	a_zero <= '1' when unsigned(a_q(30 downto 0)) = 0 else '0';
	b_zero <= '1' when unsigned(b_q(30 downto 0)) = 0 else '0';
	ha     <= '0' when a_q(30 downto 23) = x"00" else '1';
	hb     <= '0' when b_q(30 downto 23) = x"00" else '1';
	ma     <= unsigned(ha & a_q(22 downto 0));
	mb     <= unsigned(hb & b_q(22 downto 0));
	lza    <= prioencmul(ma);
	lzb    <= prioencmul(mb);
	
	-- FMUL2: multiply
	-- exponent of the product: (ea - lza) + (eb - lzb) - bias, subnormal exponent counts as 1
	mul_e  <= to_signed(maximum(to_integer(unsigned(a_q(30 downto 23))), 1) - lza
					  + maximum(to_integer(unsigned(b_q(30 downto 23))), 1) - lzb - 127, 10);

	prod   <= ma_q * mb_q;                            -- 24 x 24 = 48 bits
	
	
	-- FP_CVT_SW, FP_CVT_SWU (int to float signed/unsigned)
	i_sgn <= a_q(31) when op_q = FP_CVT_SW else '0';
	i_mag <= unsigned(-signed(a_q)) when i_sgn = '1' else unsigned(a_q);   -- -(-2^31) wraps to 0x80000000: correct as unsigned
	i_lz  <= prioenccnv(i_mag);
	i_m32 <= shift_left(i_mag, i_lz);
	
	-- FP_CVT_WS, FP_CVT_WUS (float to int signed/unsigned)
	f_sa     <= minimum(182 - minimum(maximum(to_integer(unsigned(a_q(30 downto 23))), 1), 159), 63);
	f_w      <= shift_right(ma & (33 downto 0 => '0'), f_sa);
	f_sticky <= '1' when shift_left(f_w, f_sa) /= (ma & (33 downto 0 => '0')) else '0';
	rup <= w_q(1) and (w_q(0) or st_q or w_q(2)) and not rtz_q;    -- G and (R or S or LSB), never in RTZ
	mag <= ('0' & w_q(34 downto 2)) + 1 when rup = '1' else ('0' & w_q(34 downto 2));


    -- Assign state signals concurrently 
    busy <= '0' when state = F_IDLE else '1';
    done <= '1' when state = F_DONE else '0';

    process(clk) begin
        if rising_edge(clk) then
            if reset = '1' then 
                state <= F_IDLE;
            else
                case state is

                    when F_IDLE => 
                        if start = '1' then
                            a_q   <= a;
                            b_q   <= b;
							op_q  <= op;
                            sub_q <= '1' when op = FP_SUB else '0';
							rtz_q <= '1' when rm = "001" else '0';
                            case op is
								when FP_MUL                  => state <= F_MUL1;
								when FP_CVT_SW | FP_CVT_SWU  => state <= F_ITOF;
								when FP_CVT_WS | FP_CVT_WUS  => state <= F_FTOI1;
								when others                  => state <= F_SWAP;
							end case;
                        end if;

					when F_SWAP =>
						m_big_s   <= m_big;    m_sm_s   <= m_sm;
						e_big_s   <= e_big;    diff_s   <= diff;
						sgn_big_s <= sgn_big;  sgn_sm_s <= sgn_sm;
						special_q <= a_nan or b_nan or a_inf or b_inf;
						if a_nan = '1' or b_nan = '1' or (a_inf = '1' and b_inf = '1' and (sgn_big xor sgn_sm) = '1') then
							special_res_q <= x"7FC00000";                                  -- NaN, or inf - inf
						else
							special_res_q <= sgn_big & x"FF" & (22 downto 0 => '0');       -- inf is always "big"
						end if;
						state <= F_ALIGN;
                        
                    when F_ALIGN => 
                        m_big_q   <= m_big_s;
						m_sm_q    <= m_sm_sh(26 downto 1) & (m_sm_sh(0) or sticky);
						e_q       <= signed(resize(e_big_s, 10));
						sgn_q     <= sgn_big_s;
						eff_sub_q <= sgn_big_s xor sgn_sm_s;
						state     <= F_ADD;

                    when F_ADD =>
                        if eff_sub_q = '1' then
                            sum_q <= ('0' & m_big_q) - ('0' & m_sm_q); -- Extend to 28 bits to save carry
                        else
                            sum_q <= ('0' & m_big_q) + ('0' & m_sm_q);
                        end if;
                        state <= F_NORM;

                    when F_NORM =>
                        if e_q < 1 then                                    -- FMUL underflow: subnormal result
							norm_m <= dn_full(26 downto 1) & (dn_full(0) or dn_sticky);
							norm_e <= to_unsigned(1, 9);
						elsif sum_q(27) = '1' then                         -- carry: shift right
							norm_m <= sum_q(27 downto 2) & (sum_q(1) or sum_q(0));
							norm_e <= unsigned(e_q(8 downto 0)) + 1;
						else                                               -- shift left by sh
							norm_m <= shift_left(sum_q(26 downto 0), sh);
							norm_e <= unsigned(e_q(8 downto 0)) - sh;
						end if;
						zero_q <= '1' when sum_q = 0 else '0';
						state  <= F_ROUND;

                    when F_ROUND =>
                        if special_q = '1' then
                            res_q <= special_res_q;
                        elsif zero_q = '1' then
                            res_q <= (sgn_q and not eff_sub_q) & (30 downto 0 => '0');   -- x - x = +0
                        elsif exp_fin >= 255 then
                            res_q <= sgn_q & x"FF" & (22 downto 0 => '0');               -- overflow: inf
                        else
                            res_q <= sgn_q & std_logic_vector(exp_fin(7 downto 0)) & std_logic_vector(frac_fin);
                        end if;
                        state <= F_DONE;
						
						
					when F_MUL1 =>
						ma_q      <= shift_left(ma, lza);                  -- leading 1 back to bit 23
						mb_q      <= shift_left(mb, lzb);
						e_q       <= mul_e;
						sgn_q     <= mul_sgn;
						eff_sub_q <= '0';
						special_q <= a_nan or b_nan or a_inf or b_inf or a_zero or b_zero;
						if a_nan = '1' or b_nan = '1' or (a_inf = '1' and b_zero = '1') or (b_inf = '1' and a_zero = '1') then
							special_res_q <= x"7FC00000";                              -- NaN, or inf * 0
						elsif a_inf = '1' or b_inf = '1' then
							special_res_q <= mul_sgn & x"FF" & (22 downto 0 => '0');   -- inf
						else
							special_res_q <= mul_sgn & (30 downto 0 => '0');           -- a zero operand: signed zero
						end if;
						state <= F_MUL2;

					when F_MUL2 =>
						-- product has 46 fractional bits: bit 47 = carry, bit 46 = hidden, the rest of the low bits become sticky
						sum_q <= prod(47 downto 21) & (or prod(20 downto 0));
						dn_amt_q <= minimum(1 - to_integer(e_q), 31) when e_q < 1 else 0;
						state <= F_NORM;
						
						
					when F_ITOF =>
						sum_q     <= '0' & i_m32(31 downto 6) & (or i_m32(5 downto 0));
						e_q       <= to_signed(158 - i_lz, 10);
						sgn_q     <= i_sgn;
						eff_sub_q <= '0';
						special_q <= '0';
						state     <= F_NORM;

					when F_FTOI1 =>
						w_q   <= f_w(34 downto 0);
						st_q  <= f_sticky;
						big_q <= '1' when unsigned(a_q(30 downto 23)) >= 159 else '0';   -- |x| >= 2^32 (also inf)
						nan_q <= a_nan;
						sgn_q <= a_q(31);
						state <= F_FTOI2;

					when F_FTOI2 =>
						-- unsigned
						if op_q = FP_CVT_WUS then                                       
							if nan_q = '1' then                                  
								res_q <= x"FFFFFFFF";
							elsif sgn_q = '1' then                               
								res_q <= x"00000000";
							elsif big_q = '1' or mag(33 downto 32) /= 0 then     
								res_q <= x"FFFFFFFF";
							else                                                 
								res_q <= std_logic_vector(mag(31 downto 0));
							end if;
						-- signed
						else                                                            
							if nan_q = '1' then                                  
								res_q <= x"7FFFFFFF";
							elsif sgn_q = '1' then
								if big_q = '1' or mag(33 downto 32) /= 0 or (mag(31) = '1' and mag(30 downto 0) /= 0) then
									res_q <= x"80000000";   -- below -2^31
								else                                             
									res_q <= std_logic_vector(-signed(mag(31 downto 0)));
								end if;
							elsif big_q = '1' or mag(33 downto 31) /= 0 then     
								res_q <= x"7FFFFFFF";   -- above 2^31 - 1
							else                                                 
								res_q <= std_logic_vector(mag(31 downto 0));
							end if;
						end if;
						state <= F_DONE;

                    when F_DONE =>
                        if ack = '1' then
                            state <= F_IDLE;
                        end if;

                    when others => null;
                end case;
            end if;
        end if;
    end process;

    res <= res_q;

end architecture;