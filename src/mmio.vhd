library ieee;
use ieee.std_logic_1164.all;    
use ieee.numeric_std.all; 

entity mmio is

    port(
        clk, reset : in std_logic;
        we         : in std_logic;                      -- mem_write AND io_sel in MEM
        addr       : in std_logic_vector(2 downto 0);   -- xFFFFFF + addr
        wdata      : in  std_logic_vector(31 downto 0);
        rdata      : out std_logic_vector(31 downto 0);  
        leds       : out std_logic_vector(15 downto 0); -- 16 LEDs in 16 bits
        seg_value  : out std_logic_vector(31 downto 0); -- 32bit value as 8 hex digits
        sw         : in  std_logic_vector(15 downto 0); -- 16 switches in 16 bits
        btn        : in  std_logic_vector(4 downto 0);  -- 5 buttons in 5 bits
        tx_start   : out std_logic;
        tx_data    : out std_logic_vector(7 downto 0);
        tx_busy    : in  std_logic
    );

end entity mmio;


-- Starting address is xFFFFFF00, every address holds 32 bits (4 bytes)
-- xFFFFFF00 are LEDS
-- xFFFFFF04 are SEG7
-- xFFFFFF08 are SWITCHES
-- xFFFFFF0C are BUTTONS
-- xFFFFFF10 is UART_TX
-- xFFFFFF14 is UART_STATUS
-- xFFFFFF18 is CYCLES

architecture behavioural of mmio is

    signal cycles   : unsigned(31 downto 0)         := (others => '0');  -- show real hardware clk cycles
    signal reg_leds : std_logic_vector(15 downto 0) := (others => '0');
    signal reg_seg  : std_logic_vector(31 downto 0) := (others => '0');


begin

    process(clk) begin
        if rising_edge(clk) then 
            if reset = '1' then
                cycles   <= (others => '0');
                tx_start <= '0';
                reg_leds <= (others => '0');
                reg_seg  <= (others => '0');
                tx_data  <= (others => '0');
            else 
                tx_start <= '0';
                cycles   <= cycles + 1;

                if we then 
                    case addr is
                        when "000" => reg_leds <= wdata(15 downto 0);
                        when "001" => reg_seg  <= wdata;
                        when "100" => tx_data  <= wdata(7 downto 0); tx_start <= '1';
                        when others => null; 
                    end case;
                end if;

                case addr is
                    when "000"  => rdata <= x"0000" & reg_leds;
                    when "001"  => rdata <= reg_seg;
                    when "010"  => rdata <= x"0000" & sw;
                    when "011"  => rdata <= x"000000" & "000" & btn;
                    when "100"  => rdata <= (others => '0');
                    when "101"  => rdata <= x"0000000" & "000" & tx_busy;
                    when "110"  => rdata <= std_logic_vector(cycles);
                    when others => rdata <= (others => '0');
                end case;
            end if;
        end if;
    end process;

  

    leds      <= reg_leds;
    seg_value <= reg_seg;



end architecture;