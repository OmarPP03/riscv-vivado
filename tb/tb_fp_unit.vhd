library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.rv_pkg.all;

entity tb_fp_unit is
end entity tb_fp_unit;

architecture behavioural of tb_fp_unit is
    signal a, b, res : std_logic_vector(31 downto 0) := (others => '0');
    signal op_fp     : alu_fp_op := FP_NONE;
begin

    uut : entity work.fp_unit(behavioural) port map (a => a, b => b, op_fp => op_fp, res => res);

    process
        -- Apply one vector, wait for the combinational logic, compare with the expected result
        procedure check(va, vb : std_logic_vector(31 downto 0); op : alu_fp_op;
                        expected : std_logic_vector(31 downto 0); name : string) is
        begin
            a <= va; b <= vb; op_fp <= op;
            wait for 5 ns;
            assert res = expected report name & ": got " & to_hstring(res) & ", expected " & to_hstring(expected) severity error;
        end procedure;
    begin
        -- Values: 1.0 = 3F800000, 2.0 = 40000000, 1.5 = 3FC00000, +0 = 00000000, -0 = 80000000,
        --         +inf = 7F800000, qNaN = 7FC00000, sNaN = 7F800001, smallest subnormal = 00000001

        check(x"3F800000", x"C0000000", FP_SGNJ  , x"BF800000", "fsgnj(1.0, -2.0): sign of b (negative)");
        check(x"BF800000", x"40000000", FP_SGNJ  , x"3F800000", "fsgnj(-1.0, 2.0): sign of b (positive)");
        check(x"3F800000", x"40000000", FP_SGNJN , x"BF800000", "fsgnjn(1.0, 2.0): fneg: opposite of b");
        check(x"BF800000", x"C0000000", FP_SGNJN , x"3F800000", "fsgnjn(-1.0, -2.0): opposite of b (positive)");
        check(x"BF800000", x"C0000000", FP_SGNJX , x"3F800000", "fsgnjx(-1.0, -2.0): fabs when a=b: xor of signs");
        check(x"3F800000", x"C0000000", FP_SGNJX , x"BF800000", "fsgnjx(1.0, -2.0): xor of signs");
        check(x"7FC00000", x"BF800000", FP_SGNJ  , x"FFC00000", "fsgnj(qNaN, -1.0): NaN payload kept, only sign changes");
        check(x"3F800000", x"3F800000", FP_EQ    , x"00000001", "feq(1.0, 1.0): equal");
        check(x"3F800000", x"40000000", FP_EQ    , x"00000000", "feq(1.0, 2.0): different");
        check(x"00000000", x"80000000", FP_EQ    , x"00000001", "feq(+0, -0): +0 = -0");
        check(x"7FC00000", x"7FC00000", FP_EQ    , x"00000000", "feq(qNaN, qNaN): NaN never equal, even to itself");
        check(x"3F800000", x"7F800001", FP_EQ    , x"00000000", "feq(1.0, sNaN): NaN operand");
        check(x"3F800000", x"40000000", FP_LT    , x"00000001", "flt(1.0, 2.0): positive, smaller magnitude");
        check(x"40000000", x"3F800000", FP_LT    , x"00000000", "flt(2.0, 1.0): positive, larger");
        check(x"C0000000", x"BF800000", FP_LT    , x"00000001", "flt(-2.0, -1.0): negative: larger magnitude is smaller");
        check(x"BF800000", x"C0000000", FP_LT    , x"00000000", "flt(-1.0, -2.0): negative, false");
        check(x"BF800000", x"3F800000", FP_LT    , x"00000001", "flt(-1.0, 1.0): different signs");
        check(x"3F800000", x"BF800000", FP_LT    , x"00000000", "flt(1.0, -1.0): different signs, false");
        check(x"80000000", x"00000000", FP_LT    , x"00000000", "flt(-0, +0): -0 < +0 is false in IEEE");
        check(x"FF800000", x"C0000000", FP_LT    , x"00000001", "flt(-inf, -2.0): -inf smallest");
        check(x"00000001", x"3F800000", FP_LT    , x"00000001", "flt(denorm, 1.0): subnormal < 1");
        check(x"7FC00000", x"3F800000", FP_LT    , x"00000000", "flt(qNaN, 1.0): NaN gives 0");
        check(x"3F800000", x"FFC00000", FP_LT    , x"00000000", "flt(1.0, -qNaN): NaN gives 0");
        check(x"3F800000", x"3F800000", FP_LE    , x"00000001", "fle(1.0, 1.0): equal");
        check(x"00000000", x"80000000", FP_LE    , x"00000001", "fle(+0, -0): +0 <= -0");
        check(x"40000000", x"3F800000", FP_LE    , x"00000000", "fle(2.0, 1.0): false");
        check(x"BFC00000", x"BFC00000", FP_LE    , x"00000001", "fle(-1.5, -1.5): equal negative");
        check(x"40000000", x"7F800000", FP_LE    , x"00000001", "fle(2.0, +inf): below +inf");
        check(x"7FC00000", x"7FC00000", FP_LE    , x"00000000", "fle(qNaN, qNaN): NaN gives 0");
        check(x"3F800000", x"40000000", FP_MIN   , x"3F800000", "fmin(1.0, 2.0): positive");
        check(x"BF800000", x"C0000000", FP_MIN   , x"C0000000", "fmin(-1.0, -2.0): negative: -2");
        check(x"BF800000", x"3F800000", FP_MIN   , x"BF800000", "fmin(-1.0, 1.0): different signs");
        check(x"80000000", x"00000000", FP_MIN   , x"80000000", "fmin(-0, +0): -0 is smaller");
        check(x"00000000", x"80000000", FP_MIN   , x"80000000", "fmin(+0, -0): -0 is smaller (swapped)");
        check(x"7FC00000", x"3FC00000", FP_MIN   , x"3FC00000", "fmin(qNaN, 1.5): one NaN: return the other");
        check(x"BFC00000", x"7F800001", FP_MIN   , x"BFC00000", "fmin(-1.5, sNaN): one NaN: return the other");
        check(x"7FC00000", x"FFC00000", FP_MIN   , x"7FC00000", "fmin(qNaN, -qNaN): both NaN: canonical NaN");
        check(x"FF800000", x"3F800000", FP_MIN   , x"FF800000", "fmin(-inf, 1.0): -inf");
        check(x"3F800000", x"40000000", FP_MAX   , x"40000000", "fmax(1.0, 2.0): positive");
        check(x"BF800000", x"C0000000", FP_MAX   , x"BF800000", "fmax(-1.0, -2.0): negative: -1");
        check(x"80000000", x"00000000", FP_MAX   , x"00000000", "fmax(-0, +0): +0 is larger");
        check(x"00000000", x"80000000", FP_MAX   , x"00000000", "fmax(+0, -0): +0 is larger (swapped)");
        check(x"3FC00000", x"7FC00000", FP_MAX   , x"3FC00000", "fmax(1.5, qNaN): one NaN");
        check(x"7F800001", x"7F800001", FP_MAX   , x"7FC00000", "fmax(sNaN, sNaN): both NaN: canonical");
        check(x"7F800000", x"40000000", FP_MAX   , x"7F800000", "fmax(+inf, 2.0): +inf");

        -- FP_NONE must give zero (default value, no latch)
        check(x"3F800000", x"40000000", FP_NONE, x"00000000", "FP_NONE: default output");

        report "tb_fp_unit: tests finished.";
        wait;
    end process;
end architecture;