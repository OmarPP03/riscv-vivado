library ieee;
use ieee.std_logic_1164.all;    
use ieee.numeric_std.all;       
use work.rv_pkg.all;

entity fp_unit is

    -- FP numeber in single precision: 31 bit = sgn, 30 to 23 = exp, 22 to 0 = mantissa
    port(
        a      : in std_logic_vector(31 downto 0);
        b      : in std_logic_vector(31 downto 0);
        op_fp  : in alu_fp_op;
        res    : out std_logic_vector(31 downto 0)
    );

end entity fp_unit;

architecture behavioural of fp_unit is 
    
    signal a_nan      : std_logic;
    signal b_nan      : std_logic;
    signal a_zero     : std_logic;
    signal b_zero     : std_logic;
    signal mag_gt     : std_logic;
    signal mag_lt     : std_logic;
    signal a_before_b : std_logic;  
    signal feq, flt   : std_logic;

begin

    a_nan  <= '1' when a(30 downto 23) = x"FF" and unsigned(a(22 downto 0)) /= 0 else '0';
    b_nan  <= '1' when b(30 downto 23) = x"FF" and unsigned(b(22 downto 0)) /= 0 else '0';
    a_zero <= '1' when unsigned(a(30 downto 0)) = 0 else '0';
    b_zero <= '1' when unsigned(b(30 downto 0)) = 0 else '0';

    -- unsigned comparison of the magnitudes (exponent + mantissa)
    mag_lt <= '1' when unsigned(a(30 downto 0)) < unsigned(b(30 downto 0)) else '0';
    mag_gt <= '1' when unsigned(a(30 downto 0)) > unsigned(b(30 downto 0)) else '0';

    -- a comes before b on the real line, with -0 before +0 
    a_before_b <= a(31)  when a(31) /= b(31) else   
                  mag_lt when a(31) = '0'    else   
                  mag_gt;  

    feq <= '1' when a_nan = '0' and b_nan = '0' and (a = b or (a_zero = '1' and b_zero = '1')) else '0';
    flt <= '1' when a_nan = '0' and b_nan = '0' and a_before_b = '1' and not (a_zero = '1' and b_zero = '1') else '0';

    process(all) begin

        res <= (others => '0'); -- default value 

        -- qNaN behaviour
        case op_fp is
            when FP_NONE  => null   ;
            when FP_SGNJ  => res <= b(31) & a(30 downto 0);
            when FP_SGNJN => res <= not b(31) & a(30 downto 0);
            when FP_SGNJX => res <= (a(31) xor b(31)) & a(30 downto 0);
            when FP_MAX =>
            if a_nan and b_nan then
                res <= x"7FC00000";
            elsif b_nan then
                res <= a;
            elsif a_nan then
                res <= b;
            elsif a_before_b = '1' then res <= b; else res <= a;
            end if;
            when FP_MIN =>
            if a_nan and b_nan then
                res <= x"7FC00000";
            elsif b_nan then
                res <= a;
            elsif a_nan then
                res <= b;
            elsif a_before_b = '1' then res <= a; else res <= b;
            end if;
            when FP_EQ => res(0) <= feq;
            when FP_LT => res(0) <= flt;
            when FP_LE => res(0) <= feq or flt;                
            when others => null;
        end case;
        
    end process;

end architecture;