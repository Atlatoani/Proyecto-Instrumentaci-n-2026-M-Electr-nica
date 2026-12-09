library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_clk_gen is
end entity tb_clk_gen;

architecture sim of tb_clk_gen is

    constant CLK_PERIOD : time := 20 ns;     -- 50 MHz
    constant SIM_TIME   : time := 1 ms;      -- ventana de observación

    signal clk_in    : std_logic := '0';
    signal rst       : std_logic := '1';
    signal clk_sys   : std_logic;
    signal ce_sample : std_logic;
    signal clk_uart  : std_logic;

    signal ce_count   : integer := 0;
    signal uart_edges : integer := 0;
    signal uart_prev  : std_logic := '0';
    signal sim_done   : boolean := false;

begin

    -- Reloj de entrada: 50 MHz, se detiene al terminar la simulación
    clk_in <= not clk_in after CLK_PERIOD/2 when not sim_done else '0';

    -- DUT
    DUT: entity work.clk_gen
        port map (
            clk_in    => clk_in,
            rst       => rst,
            clk_sys   => clk_sys,
            ce_sample => ce_sample,
            clk_uart  => clk_uart
        );

    -- Secuencia de reset: 100 ns en alto, luego se libera
    process
    begin
        rst <= '1';
        wait for 100 ns;
        rst <= '0';
        wait;
    end process;

    -- Contador de pulsos de ce_sample
    process (clk_in)
    begin
        if rising_edge(clk_in) then
            if ce_sample = '1' then
                ce_count <= ce_count + 1;
            end if;
        end if;
    end process;

    -- Contador de flancos de subida de clk_uart
    process (clk_in)
    begin
        if rising_edge(clk_in) then
            if clk_uart = '1' and uart_prev = '0' then
                uart_edges <= uart_edges + 1;
            end if;
            uart_prev <= clk_uart;
        end if;
    end process;

    -- Fin de simulación y reporte de resultados
    process
    begin
        wait for SIM_TIME;
        sim_done <= true;

        report "==========================================" severity note;
        report "RESULTADOS DE SIMULACION - clk_gen"     severity note;
        report "==========================================" severity note;
        report "ce_sample pulsos en 1 ms: " & integer'image(ce_count)
             & "  (esperado ~100)" severity note;
        report "clk_uart flancos en 1 ms: " & integer'image(uart_edges)
             & "  (esperado ~115)" severity note;

        if ce_count >= 99 and ce_count <= 101 then
            report "PASS: ce_sample a 100 kSPS" severity note;
        else
            report "FAIL: ce_sample fuera de rango" severity error;
        end if;

        if uart_edges >= 114 and uart_edges <= 116 then
            report "PASS: clk_uart a ~115,200 bps" severity note;
        else
            report "FAIL: clk_uart fuera de rango" severity error;
        end if;

        report "==========================================" severity note;
        wait;
    end process;

end architecture sim;