library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_dds_lut is
end entity tb_dds_lut;

architecture sim of tb_dds_lut is

    constant CLK_PERIOD : time := 20 ns;    -- 50 MHz
    constant SIM_TIME   : time := 5 ms;     -- ventana de observación

    -- phase_inc para 1 kHz: 1000 * 2^32 / 50e6 = 85,899
    constant PHASE_INC_1KHZ : unsigned(31 downto 0) := to_unsigned(85899, 32);

    signal clk       : std_logic := '0';
    signal rst       : std_logic := '1';
    signal phase_inc : unsigned(31 downto 0) := PHASE_INC_1KHZ;
    signal sin_out   : std_logic_vector(7 downto 0);
    signal cos_out   : std_logic_vector(7 downto 0);

    -- Interpretación como enteros con signo
    signal sin_s : signed(7 downto 0);
    signal cos_s : signed(7 downto 0);

    -- Métricas
    signal sin_max, sin_min : integer := -128;
    signal cos_max, cos_min : integer := -128;
    signal pos_crossings   : integer := 0;
    signal prev_sin        : signed(7 downto 0) := (others => '0');
    signal cos_at_zc       : integer := -128;
    signal captured        : boolean := false;
    signal sim_done        : boolean := false;

begin

    clk <= not clk after CLK_PERIOD/2 when not sim_done else '0';

    DUT: entity work.dds_lut
        port map (
            clk       => clk,
            rst       => rst,
            phase_inc => phase_inc,
            sin_out   => sin_out,
            cos_out   => cos_out
        );

    sin_s <= signed(sin_out);
    cos_s <= signed(cos_out);

    -- Secuencia de reset
    process
    begin
        rst <= '1';
        wait for 100 ns;
        rst <= '0';
        wait;
    end process;

    -- Tracking de métricas
    process (clk)
        variable sin_v, cos_v : integer;
    begin
        if rising_edge(clk) then
            sin_v := to_integer(sin_s);
            cos_v := to_integer(cos_s);

            if sin_v > sin_max then sin_max <= sin_v; end if;
            if sin_v < sin_min then sin_min <= sin_v; end if;
            if cos_v > cos_max then cos_max <= cos_v; end if;
            if cos_v < cos_min then cos_min <= cos_v; end if;

            -- Cruce por cero positivo del seno
            if to_integer(prev_sin) < 0 and sin_v >= 0 then
                pos_crossings <= pos_crossings + 1;
                if not captured then
                    cos_at_zc <= cos_v;
                    captured  <= true;
                end if;
            end if;

            prev_sin <= sin_s;
        end if;
    end process;

    -- Reporte final
    process
    begin
        wait for SIM_TIME;
        sim_done <= true;

        report "==========================================" severity note;
        report "RESULTADOS - dds_lut (1 kHz, 5 ms)"       severity note;
        report "==========================================" severity note;
        report "sin max: " & integer'image(sin_max) & "  (esperado  127)" severity note;
        report "sin min: " & integer'image(sin_min) & "  (esperado -127)" severity note;
        report "cos max: " & integer'image(cos_max) & "  (esperado  127)" severity note;
        report "cos min: " & integer'image(cos_min) & "  (esperado -127)" severity note;
        report "Cruces cero positivos: " & integer'image(pos_crossings)
             & "  (esperado 5)" severity note;
        report "cos en cruce cero de sin: " & integer'image(cos_at_zc)
             & "  (esperado ~127)" severity note;

        if sin_max >= 125 and sin_max <= 127 then
            report "PASS: amplitud positiva de sin" severity note;
        else
            report "FAIL: amplitud positiva de sin" severity error;
        end if;

        if sin_min <= -125 and sin_min >= -127 then
            report "PASS: amplitud negativa de sin" severity note;
        else
            report "FAIL: amplitud negativa de sin" severity error;
        end if;

        if pos_crossings >= 4 and pos_crossings <= 6 then
            report "PASS: frecuencia ~1 kHz" severity note;
        else
            report "FAIL: frecuencia incorrecta" severity error;
        end if;

        if cos_at_zc >= 120 then
            report "PASS: cuadratura sin/cos" severity note;
        else
            report "FAIL: cuadratura incorrecta" severity error;
        end if;

        report "==========================================" severity note;
        wait;
    end process;

end architecture sim;