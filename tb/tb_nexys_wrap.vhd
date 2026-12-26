-- tb_nexys_wrap: runs io_test.mem through the complete board design.
-- The testbench only touches the real board pins (CLK100MHZ, CPU_RESETN, SW,
-- BTNx, LED, AN, CA..CG, DP, UART_RXD_OUT), the same way the Nexys4 DDR and
-- PuTTY see them.  CLKS_PER_BIT = 4 and CNT_BITS = 5 keep the run short.
--   * UART receiver on UART_RXD_OUT: decodes 8N1 frames, expects "OK"
--   * LED pins: expects 0x0055
--   * display: reads AN + CA..CG over a full scan, rebuilds the 32-bit
--     number from the segment patterns, expects DEADBEEF
-- Inputs: SW = x"00A5", buttons C/U/D pressed (btn = "10011"), as in tb_cpu_pipeline.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_nexys_wrap is
end entity tb_nexys_wrap;

architecture behavioural of tb_nexys_wrap is

    constant CPB      : integer := 4;
    constant CNT_BITS : integer := 5;
    constant T        : time    := 10 ns;
    constant TIMEOUT  : integer := 20000;     -- cycles

    signal CLK100MHZ    : std_logic := '0';
    signal CPU_RESETN   : std_logic := '0';   -- button pressed at start
    signal SW           : std_logic_vector(15 downto 0) := x"00A5";
    signal BTNC         : std_logic := '1';
    signal BTNU         : std_logic := '1';
    signal BTNL         : std_logic := '0';
    signal BTNR         : std_logic := '0';
    signal BTND         : std_logic := '1';
    signal LED          : std_logic_vector(15 downto 0);
    signal CA, CB, CC, CD, CE, CF, CG, DP : std_logic;
    signal AN           : std_logic_vector(7 downto 0);
    signal UART_RXD_OUT : std_logic;
    signal done         : boolean := false;

    type byte_array is array (0 to 15) of std_logic_vector(7 downto 0);
    signal rx_bytes : byte_array := (others => (others => '0'));
    signal rx_count : integer := 0;

    -- lit segments "abcdefg" per hex digit ('1' = lit), independent of seg7's table
    type seg_table is array (0 to 15) of std_logic_vector(0 to 6);
    constant LIT : seg_table := (
        "1111110", "0110000", "1101101", "1111001", "0110011", "1011011", "1011111", "1110000",
        "1111111", "1111011", "1110111", "0011111", "1001110", "0111101", "1001111", "1000111");

begin

    uut : entity work.nexys_wrap(behavioural)
        generic map (MEM_FILE => "tb/io_test.mem", CLKS_PER_BIT => CPB, CNT_BITS => CNT_BITS)
        port map (CLK100MHZ => CLK100MHZ, CPU_RESETN => CPU_RESETN, SW => SW,
                  BTNC => BTNC, BTNU => BTNU, BTNL => BTNL, BTNR => BTNR, BTND => BTND,
                  LED => LED, CA => CA, CB => CB, CC => CC, CD => CD, CE => CE, CF => CF, CG => CG,
                  DP => DP, AN => AN, UART_RXD_OUT => UART_RXD_OUT);

    CLK100MHZ <= not CLK100MHZ after T / 2 when not done;

    -- ---------------------------------------------------- UART receiver (PuTTY)
    receiver : process
        variable b : std_logic_vector(7 downto 0);
        variable k : integer := 0;
    begin
        wait until CPU_RESETN = '1';
        loop
            wait until falling_edge(UART_RXD_OUT) or done;
            exit when done;
            for c in 1 to CPB / 2 loop wait until rising_edge(CLK100MHZ); end loop;
            assert UART_RXD_OUT = '0' report "UART: start bit not low in its middle" severity error;
            for i in 0 to 7 loop
                for c in 1 to CPB loop wait until rising_edge(CLK100MHZ); end loop;
                b(i) := UART_RXD_OUT;
            end loop;
            for c in 1 to CPB loop wait until rising_edge(CLK100MHZ); end loop;
            assert UART_RXD_OUT = '1' report "UART: framing error (stop bit low)" severity error;
            report "UART RX: " & to_hstring(b) & " ('" & character'val(to_integer(unsigned(b))) & "')";
            if k <= rx_bytes'high then
                rx_bytes(k) <= b;
            end if;
            k := k + 1;
            rx_count <= k;
        end loop;
        wait;
    end process;

    -- ------------------------------------------------------------------ main
    main : process
        variable errors : integer := 0;
        variable cycles : integer := 0;
        variable shown  : std_logic_vector(31 downto 0);
        variable seen   : std_logic_vector(7 downto 0);
        variable lit_now : std_logic_vector(0 to 6);
        variable d, n_on : integer;
        variable found  : boolean;
    begin
        -- hold the reset button for 5 cycles, then release
        for i in 1 to 5 loop wait until rising_edge(CLK100MHZ); end loop;
        wait for 1 ns;
        assert UART_RXD_OUT = '1' report "UART line not idle high during reset" severity error;
        assert AN = x"FF" report "display not blank during reset" severity error;
        CPU_RESETN <= '1';

        -- wait for 2 UART bytes (real busy handshake: the polling loops now spin)
        while rx_count < 2 and cycles < TIMEOUT loop
            wait until rising_edge(CLK100MHZ);
            cycles := cycles + 1;
        end loop;
        -- a few more frames' worth of time: nothing else may be sent
        for i in 1 to 30 * CPB loop wait until rising_edge(CLK100MHZ); end loop;
        report "tb_nexys_wrap: UART done after " & integer'image(cycles) & " cycles";

        if rx_count /= 2 then
            report "UART: received " & integer'image(rx_count) & " bytes, expected 2" severity error;
            errors := errors + 1;
        elsif rx_bytes(0) /= x"4F" or rx_bytes(1) /= x"4B" then
            report "UART: received " & to_hstring(rx_bytes(0)) & " " & to_hstring(rx_bytes(1)) &
                   ", expected 4F 4B ('OK')" severity error;
            errors := errors + 1;
        end if;

        -- LED pins
        if LED /= x"0055" then
            report "LED = " & to_hstring(LED) & ", expected 0055" severity error;
            errors := errors + 1;
        end if;

        -- display: watch two full scans and rebuild the number from the pins
        shown := (others => 'X');
        seen  := (others => '0');
        for i in 1 to 2 * 2 ** CNT_BITS loop
            wait until rising_edge(CLK100MHZ);
            wait for 1 ns;
            n_on := 0;
            d  := -1;
            for k in 0 to 7 loop
                if AN(k) = '0' then n_on := n_on + 1; d := k; end if;
            end loop;
            if n_on /= 1 then
                report "display: " & integer'image(n_on) & " digits on at once (AN = " & to_hstring(AN) & ")" severity error;
                errors := errors + 1;
            else
                lit_now := (not CA, not CB, not CC, not CD, not CE, not CF, not CG);
                found := false;
                for h in 0 to 15 loop
                    if lit_now = LIT(h) then
                        shown(4 * d + 3 downto 4 * d) := std_logic_vector(to_unsigned(h, 4));
                        found := true;
                    end if;
                end loop;
                if not found then
                    report "display: digit " & integer'image(d) & " shows an invalid pattern" severity error;
                    errors := errors + 1;
                end if;
                seen(d) := '1';
            end if;
            if DP /= '1' then
                report "display: decimal point on" severity error;
                errors := errors + 1;
            end if;
        end loop;
        if seen /= x"FF" or shown /= x"DEADBEEF" then
            report "display shows " & to_hstring(shown) & ", expected DEADBEEF" severity error;
            errors := errors + 1;
        else
            report "display shows " & to_hstring(shown);
        end if;

        if errors = 0 then
            report "tb_nexys_wrap: board-level io_test PASSED";
        else
            report "tb_nexys_wrap: " & integer'image(errors) & " errors" severity error;
        end if;
        done <= true;
        wait;
    end process;

end architecture;