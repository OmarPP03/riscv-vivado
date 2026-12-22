-- tb_seg7: self-checking testbench for the 8-digit 7-segment driver
-- Uses CNT_BITS = 5, so each digit is lit for 4 cycles and a full scan takes 32.
-- The checker reads enable_digit/seg exactly like the display does and decodes
-- the pattern back into a hex digit with its OWN segment table (written from
-- the a..g drawing, independently of the case statement in seg7).
-- Checks: exactly one digit on at a time, every digit shows the right nibble,
-- all 8 digits are visited in a scan, dp is off, outputs are off during reset.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_seg7 is
end entity tb_seg7;

architecture behavioural of tb_seg7 is

    constant CNT_BITS : integer := 5;
    constant T        : time    := 10 ns;

    type word_array is array (natural range <>) of std_logic_vector(31 downto 0);
    -- 0123456789ABCDEF covered across the first two values
    constant VALUES : word_array := (x"76543210", x"FEDCBA98", x"DEADBEEF", x"00000000", x"8888FFFF");

    signal clk          : std_logic := '0';
    signal reset        : std_logic := '1';
    signal value        : std_logic_vector(31 downto 0) := (others => '0');
    signal enable_digit : std_logic_vector(7 downto 0);
    signal seg          : std_logic_vector(6 downto 0);
    signal dp           : std_logic;
    signal done         : boolean := false;

    -- lit segments per hex digit, written as a string "abcdefg" ('1' = lit)
    type seg_table is array (0 to 15) of std_logic_vector(0 to 6);
    constant LIT : seg_table := (
        "1111110", -- 0  a b c d e f
        "0110000", -- 1  b c
        "1101101", -- 2  a b d e g
        "1111001", -- 3  a b c d g
        "0110011", -- 4  b c f g
        "1011011", -- 5  a c d f g
        "1011111", -- 6  a c d e f g
        "1110000", -- 7  a b c
        "1111111", -- 8
        "1111011", -- 9  a b c d f g
        "1110111", -- A  a b c e f g
        "0011111", -- b  c d e f g
        "1001110", -- C  a d e f
        "0111101", -- d  b c d e g
        "1001111", -- E  a d e f g
        "1000111"  -- F  a e f g
    );

    -- seg(0) = CA = a ... seg(6) = CG = g, active low  ->  "abcdefg" lit string
    function to_lit(s : std_logic_vector(6 downto 0)) return std_logic_vector is
        variable r : std_logic_vector(0 to 6);
    begin
        for i in 0 to 6 loop
            r(i) := not s(i);
        end loop;
        return r;
    end function;

    -- decode a pattern back to a digit, -1 if it is not a valid hex pattern
    function decode(s : std_logic_vector(6 downto 0)) return integer is
    begin
        for d in 0 to 15 loop
            if to_lit(s) = LIT(d) then
                return d;
            end if;
        end loop;
        return -1;
    end function;

begin

    uut : entity work.seg7(behavioural)
        generic map (CNT_BITS => CNT_BITS)
        port map (clk => clk, reset => reset, value => value,
                  enable_digit => enable_digit, seg => seg, dp => dp);

    clk <= not clk after T / 2 when not done;

    process
        variable errors  : integer := 0;
        variable on_cnt  : integer;
        variable digit   : integer;
        variable got     : integer;
        variable exp     : integer;
        variable seen    : std_logic_vector(7 downto 0);
    begin
        -- during reset: everything off
        for i in 1 to 3 loop
            wait until rising_edge(clk);
        end loop;
        wait for 1 ns;
        if enable_digit /= x"FF" or seg /= "1111111" then
            report "outputs not off during reset" severity error;
            errors := errors + 1;
        end if;
        reset <= '0';

        for v in VALUES'range loop
            value <= VALUES(v);
            -- one scan for the new value to propagate, then check two full scans
            for i in 1 to 2 ** CNT_BITS loop
                wait until rising_edge(clk);
            end loop;
            seen := (others => '0');
            for i in 1 to 2 * 2 ** CNT_BITS loop
                wait until rising_edge(clk);
                wait for 1 ns;
                -- exactly one digit enabled
                on_cnt := 0;
                digit  := -1;
                for k in 0 to 7 loop
                    if enable_digit(k) = '0' then
                        on_cnt := on_cnt + 1;
                        digit  := k;
                    end if;
                end loop;
                if on_cnt /= 1 then
                    report "value " & to_hstring(VALUES(v)) & ": " & integer'image(on_cnt) &
                           " digits on (enable_digit = " & to_hstring(enable_digit) & ")" severity error;
                    errors := errors + 1;
                else
                    seen(digit) := '1';
                    exp := to_integer(unsigned(VALUES(v)(4 * digit + 3 downto 4 * digit)));
                    got := decode(seg);
                    if got /= exp then
                        report "value " & to_hstring(VALUES(v)) & ", digit " & integer'image(digit) &
                               ": shows " & integer'image(got) & " (seg = " & to_string(seg) &
                               "), expected " & integer'image(exp) severity error;
                        errors := errors + 1;
                    end if;
                end if;
                if dp /= '1' then
                    report "decimal point is on" severity error;
                    errors := errors + 1;
                end if;
            end loop;
            if seen /= x"FF" then
                report "value " & to_hstring(VALUES(v)) & ": not all digits visited (" & to_string(seen) & ")" severity error;
                errors := errors + 1;
            end if;
        end loop;

        if errors = 0 then
            report "tb_seg7: all digits OK for " & integer'image(VALUES'length) & " values";
        else
            report "tb_seg7: " & integer'image(errors) & " errors" severity error;
        end if;
        done <= true;
        wait;
    end process;

end architecture;