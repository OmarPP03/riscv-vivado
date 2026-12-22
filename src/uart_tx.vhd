library ieee;
use ieee.std_logic_1164.all;    
use ieee.numeric_std.all;       

entity uart_tx is

    -- Baud rate = 115200
    -- Clock is 100MHz
    -- Every bit lasts 100 MHz / 115200 = 868 clk cycles
    generic (CLKS_PER_BIT : integer := 868);
    port(
        clk, reset : in std_logic;
        start      : in std_logic;
        data       : in std_logic_vector(7 downto 0);
        tx         : out std_logic;  -- transmission?
        busy       : out std_logic
    );
end entity uart_tx;

architecture behavioural of uart_tx is

    -- UART frame: start bit & 8 data bits & stop bit
    signal shreg    : std_logic_vector(9 downto 0) := (others => '1');
    signal baud_cnt : integer range 0 to CLKS_PER_BIT -1 := 0;
    signal bit_cnt  : integer range 0 to 9 := 0;
    signal active   : std_logic := '0';

begin

    process(clk) begin
        if rising_edge(clk) then
            if reset = '1' then
                active <= '0';
                shreg <= (others => '1');
            else 
                if active = '0' and start = '1' then
                    shreg    <= '1' & data & '0';
                    bit_cnt  <= 0;
                    baud_cnt <= 0;
                    active <= '1';
                elsif active = '1' then
                    if baud_cnt = CLKS_PER_BIT - 1 then
                        baud_cnt <= 0;
                        shreg <= '1' & shreg (9 downto 1);
                        if bit_cnt = 9 then 
                            active <= '0';
                        else
                            bit_cnt <= bit_cnt + 1;
                        end if;
                    else
                        baud_cnt <= baud_cnt + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

    tx   <= shreg(0);
    busy <= active or start;

end architecture;