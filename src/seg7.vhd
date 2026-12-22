library ieee;
use ieee.std_logic_1164.all;    
use ieee.numeric_std.all;  

entity seg7 is

    generic (CNT_BITS : integer := 20);
    port(
        clk, reset   : in std_logic;
        value        : in std_logic_vector(31 downto 0);  -- from mmio seg_value
        enable_digit : out std_logic_vector(7 downto 0);  -- active-low
        seg          : out std_logic_vector(6 downto 0);  -- active-low, from CA to CG
        dp           : out std_logic                      -- decimal point
    );

end entity seg7;

-- 8 digits, one shared set of segment lines (CA to CG) + DP decimal point. Each has its own enable (AN0 to AN7)
-- Only one digit can be lit at a time (fast switching between them). Ex. 3 digits enabled, each is on for about 1ms, then turned off.

-- Decoder schema:

--  aaa 
-- f   b
-- f   b
--  ggg
-- e   c
-- e   c
--  ddd

architecture behavioural of seg7 is

    signal count  : unsigned(CNT_BITS-1 downto 0) := (others => '0');
    signal nibble : std_logic_vector(3 downto 0) := (others => '0');
    signal sel    : std_logic_vector(2 downto 0) := (others => '0');

begin

    sel <= std_logic_vector(count(CNT_BITS-1 downto CNT_BITS-3));

    with sel select nibble <= value(3 downto 0)   when "000",
                              value(7 downto 4)   when "001",
                              value(11 downto 8)  when "010",
                              value(15 downto 12) when "011",
                              value(19 downto 16) when "100",
                              value(23 downto 20) when "101",
                              value(27 downto 24) when "110",
                              value(31 downto 28) when others;

    dp <= '1'; -- always off

    process(clk) begin
        if rising_edge(clk) then
            if reset = '1' then 
                count        <= (others => '0');
                enable_digit <= (others => '1');
                seg          <= (others => '1');
            else
                count <= count + 1;
                -- one-hot active-low enable
                enable_digit <= (others => '1');
                enable_digit(to_integer(unsigned(sel))) <= '0';

                -- nibble is  g f e d c b a
                case nibble is
                    when x"0" => seg <= "1000000";
                    when x"1" => seg <= "1111001";
                    when x"2" => seg <= "0100100";
                    when x"3" => seg <= "0110000";
                    when x"4" => seg <= "0011001";
                    when x"5" => seg <= "0010010";
                    when x"6" => seg <= "0000010";
                    when x"7" => seg <= "1111000";
                    when x"8" => seg <= "0000000";
                    when x"9" => seg <= "0010000";
                    when x"A" => seg <= "0001000";
                    when x"B" => seg <= "0000011";
                    when x"C" => seg <= "1000110";
                    when x"D" => seg <= "0100001";
                    when x"E" => seg <= "0000110";
                    when others => seg <= "0001110";
                end case;
            end if;
        end if;

    end process;

end architecture;