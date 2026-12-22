-- tb_uart_tx: self-checking testbench for uart_tx (115200 8N1 transmitter)
-- Uses CLKS_PER_BIT = 4 so a frame is 40 cycles instead of 8680.
--   * driver  : sends a list of bytes the way mmio does (1-cycle start pulse,
--               waits for busy = '0' before the next one)
--   * receiver: independent model of a UART receiver, samples every bit in
--               its middle and checks start bit, data, stop bit
--   * checks  : busy is high in the same cycle as start, the frame is exactly
--               10 * CLKS_PER_BIT cycles long, a start pulse during a frame is
--               ignored, the line idles high after reset
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_uart_tx is
end entity tb_uart_tx;

architecture behavioural of tb_uart_tx is

    constant CPB    : integer := 4;     -- clocks per bit for simulation
    constant T      : time    := 10 ns; -- 100 MHz

    type byte_array is array (natural range <>) of std_logic_vector(7 downto 0);
    constant BYTES : byte_array := (x"4F", x"4B", x"00", x"FF", x"A5", x"5A", x"0D", x"0A");

    signal clk     : std_logic := '0';
    signal reset   : std_logic := '1';
    signal start   : std_logic := '0';
    signal data    : std_logic_vector(7 downto 0) := (others => '0');
    signal tx      : std_logic;
    signal busy    : std_logic;
    signal done    : boolean := false;

    signal rx_count : integer := 0;     -- frames decoded by the receiver
    signal errors   : integer := 0;     -- driver-side errors

begin

    uut : entity work.uart_tx(behavioural)
        generic map (CLKS_PER_BIT => CPB)
        port map (clk => clk, reset => reset, start => start, data => data, tx => tx, busy => busy);

    clk <= not clk after T / 2 when not done;

    -- ---------------------------------------------------------------- driver
    driver : process
        variable n : integer := 0;
    begin
        -- reset for a few cycles, line must be idle high
        for i in 1 to 3 loop
            wait until rising_edge(clk);
        end loop;
        wait for 1 ns;
        assert tx = '1'   report "tx not idle high during reset" severity error;
        assert busy = '0' report "busy high during reset" severity error;
        reset <= '0';
        wait until rising_edge(clk);

        for i in BYTES'range loop
            -- wait until free, exactly like the polling loop in software
            while busy = '1' loop
                wait until rising_edge(clk);
            end loop;
            -- 1-cycle start pulse
            wait until falling_edge(clk);
            data  <= BYTES(i);
            start <= '1';
            wait for 1 ns;
            if busy /= '1' then
                report "busy not high in the start cycle (byte " & integer'image(i) & ")" severity error;
                errors <= errors + 1;
            end if;
            wait until falling_edge(clk);
            start <= '0';
            data  <= x"EE";                -- data changes after start: must not matter

            -- halfway through the first frame: a start pulse that must be ignored
            if i = 0 then
                for k in 1 to 5 * CPB loop
                    wait until falling_edge(clk);
                end loop;
                data  <= x"33";
                start <= '1';
                wait until falling_edge(clk);
                start <= '0';
            end if;

            -- busy must stay high for the whole frame
            n := 1;                        -- start cycle already counted
            while busy = '1' loop
                wait until falling_edge(clk);
                n := n + 1;
            end loop;
            if i > 0 and n /= 10 * CPB + 1 then
                report "busy lasted " & integer'image(n) & " cycles, expected " & integer'image(10 * CPB + 1) severity error;
                errors <= errors + 1;
            end if;
        end loop;

        -- let the receiver finish the last stop bit
        for i in 1 to 3 * CPB loop
            wait until rising_edge(clk);
        end loop;
        wait for 1 ns;

        assert rx_count = BYTES'length
            report "receiver decoded " & integer'image(rx_count) & " frames, expected " & integer'image(BYTES'length) severity error;
        assert tx = '1' report "tx not idle high at the end" severity error;

        if errors = 0 and rx_count = BYTES'length then
            report "tb_uart_tx: all " & integer'image(BYTES'length) & " frames OK";
        else
            report "tb_uart_tx: FAILED" severity error;
        end if;
        done <= true;
        wait;
    end process;

    -- -------------------------------------------------------------- receiver
    receiver : process
        variable b : std_logic_vector(7 downto 0);
        variable k : integer := 0;
    begin
        wait until reset = '0';
        loop
            wait until falling_edge(tx) or done;        -- start bit begins
            exit when done;
            -- go to the middle of the start bit
            for c in 1 to CPB / 2 loop
                wait until rising_edge(clk);
            end loop;
            assert tx = '0' report "start bit not low in its middle" severity error;
            -- 8 data bits, LSB first
            for bit_i in 0 to 7 loop
                for c in 1 to CPB loop
                    wait until rising_edge(clk);
                end loop;
                b(bit_i) := tx;
            end loop;
            -- stop bit
            for c in 1 to CPB loop
                wait until rising_edge(clk);
            end loop;
            assert tx = '1' report "stop bit not high (framing error)" severity error;

            if k <= BYTES'high then
                assert b = BYTES(k)
                    report "frame " & integer'image(k) & ": received " & to_hstring(b) & ", expected " & to_hstring(BYTES(k)) severity error;
                report "RX frame " & integer'image(k) & ": " & to_hstring(b);
            else
                report "unexpected extra frame " & to_hstring(b) severity error;
            end if;
            k := k + 1;
            rx_count <= k;
        end loop;
        wait;
    end process;

end architecture;