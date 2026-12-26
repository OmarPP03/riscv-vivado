library ieee;
use ieee.std_logic_1164.all;    
use ieee.numeric_std.all;  

entity nexys_wrap is

    generic (
        MEM_FILE     : string  := "tb/program.mem";
        CLKS_PER_BIT : integer := 868;
        CNT_BITS     : integer := 20
    );

    -- Digilent master XDC names
    port(
        CLK100MHZ    : in  std_logic;
        CPU_RESETN   : in  std_logic;                      -- red button, active-LOW
        SW           : in  std_logic_vector(15 downto 0);
        BTNC, BTNU, BTNL, BTNR, BTND : in std_logic;
        LED          : out std_logic_vector(15 downto 0);
        CA, CB, CC, CD, CE, CF, CG, DP : out std_logic;     -- separate ports in the XDC
        AN           : out std_logic_vector(7 downto 0);
        UART_RXD_OUT : out std_logic 
    );

end entity nexys_wrap;


architecture behavioural of nexys_wrap is

    -- CPU starts in reset. Synchronizer is async and active low
    signal rst_meta, rst   : std_logic := '1';
    signal sw_meta, sw_s   : std_logic_vector(15 downto 0);
    signal btn_meta, btn_s : std_logic_vector(4 downto 0);

    signal start_tx, busy_tx : std_logic;
    signal data_tx : std_logic_vector(7 downto 0);

    signal value_seg    : std_logic_vector(31 downto 0);
    signal internal_seg : std_logic_vector(6 downto 0);

begin

    cpu : entity work.cpu_pipeline(behavioural) generic map (MEM_FILE => MEM_FILE)
        port map(
            clk          => CLK100MHZ,
            reset        => rst,
            dbg_pc       => open,
            dbg_instr    => open,
            dbg_finish   => open,
            dbg_halt     => open,
            dbg_rd_we    => open,
            dbg_rd_addr  => open,
            dbg_rd_value => open,
            dbg_rd_fp    => open,
            dbg_fpu_wb   => open,
            leds         => LED,
		    seg_value    => value_seg,
		    sw           => sw_s,
		    btn          => btn_s,
		    tx_start     => start_tx,
            tx_data      => data_tx,
            tx_busy      => busy_tx
        );

    uart : entity work.uart_tx(behavioural) generic map (CLKS_PER_BIT => CLKS_PER_BIT)
        port map(
            clk   => CLK100MHZ,
            reset => rst,
            start => start_tx,
            data  => data_tx,
            tx    => UART_RXD_OUT,
            busy  => busy_tx
        );

    segment_unit : entity work.seg7(behavioural) generic map (CNT_BITS => CNT_BITS)
        port map(
            clk          => CLK100MHZ,
            reset        => rst,
            value        => value_seg,
            enable_digit => AN,
            dp           => DP,
            seg          => internal_seg
        );

    process(CLK100MHZ) begin
        if rising_edge(CLK100MHZ) then
            rst_meta <= not CPU_RESETN;
            rst      <= rst_meta;
            sw_meta  <= SW;
            sw_s     <= sw_meta;
            btn_meta <= BTND & BTNR & BTNL & BTNU & BTNC;   -- btn(0) = BTNC ... btn(4) = BTND
            btn_s    <= btn_meta;
        end if;
    end process;

    CA <= internal_seg(0);
    CB <= internal_seg(1);
    CC <= internal_seg(2);
    CD <= internal_seg(3);
    CE <= internal_seg(4);
    CF <= internal_seg(5);
    CG <= internal_seg(6);

end architecture;