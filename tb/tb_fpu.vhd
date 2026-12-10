library ieee;
use ieee.std_logic_1164.all;
use std.textio.all;
use work.rv_pkg.all;

-- One vector per line, "op a b expected", hex operand
-- Expected results computed with numpy float32 (IEEE 754, round to nearest even, canonical NaN)

entity tb_fpu is
	generic (VEC_FILE : string := "tb/fadd_vectors.txt");
end entity;

architecture behavioural of tb_fpu is
    signal clk, reset, start, ack, busy, done : std_logic := '0';
    signal op        : alu_fp_op := FP_NONE;
    signal a, b, res : std_logic_vector(31 downto 0) := (others => '0');
	signal rm        : std_logic_vector(2 downto 0)  := (others => '0');
    signal finished  : boolean := false;
begin
    uut : entity work.fpu(behavioural)
        port map (clk => clk, reset => reset, start => start, op => op, a => a, b => b,
                  ack => ack, busy => busy, done => done, res => res, rm => rm);

    clk <= not clk after 5 ns when not finished;

    process
        file     vf       : text open read_mode is VEC_FILE;
        variable l        : line;
        variable vop      : integer;
        variable va, vb, vexp : std_logic_vector(31 downto 0);
        variable n, errors : integer := 0;
    begin
        reset <= '1'; wait for 20 ns; reset <= '0';

        while not endfile(vf) loop
            readline(vf, l);
            read(l, vop); hread(l, va); hread(l, vb); hread(l, vexp);
            n := n + 1;

            -- dispatch: one-cycle start pulse
            wait until falling_edge(clk);
            a <= va; b <= vb; rm <= vb(2 downto 0); start <= '1';
            case vop is
                when 0      => op <= FP_ADD;
                when 1      => op <= FP_SUB;
                when 2      => op <= FP_MUL;
                when 3      => op <= FP_CVT_WS;
                when 4      => op <= FP_CVT_WUS;
                when 5      => op <= FP_CVT_SW;
                when others => op <= FP_CVT_SWU;
            end case;
            wait until falling_edge(clk);
            start <= '0';

            -- wait for the result, compare, acknowledge
            wait until done = '1';
            if res /= vexp then
                errors := errors + 1;
                if errors <= 20 then   -- print only the first 20 mismatches
                    report "vector " & integer'image(n) & ": op " & integer'image(vop) & " (0 add, 1 sub), "
                         & to_hstring(va) & ", " & to_hstring(vb)
                         & " = " & to_hstring(res) & ", expected " & to_hstring(vexp) severity error;
                end if;
            end if;
            wait until falling_edge(clk);
            ack <= '1';
            wait until falling_edge(clk);
            ack <= '0';
        end loop;

        report "tb_fpu: " & integer'image(n) & " vectors, " & integer'image(errors) & " errors.";
        finished <= true;
        wait;
    end process;
end architecture;