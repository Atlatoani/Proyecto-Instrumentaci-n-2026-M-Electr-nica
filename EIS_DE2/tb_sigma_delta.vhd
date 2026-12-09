library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_sigma_delta is
end entity tb_sigma_delta;

architecture sim of tb_sigma_delta is

    constant CLK_PERIOD : time := 20 ns; -- 50 MHz

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal dac_in  : std_logic_vector(7 downto 0) := (others => '0');
    signal bit_out : std_logic;

    signal bit_count : integer := 0;
    signal sim_done  : boolean := false;

begin

    clk <= not clk after CLK_PERIOD/2 when not sim_done else '0';

    DUT: entity work.sigma_delta
        port map (
            clk     => clk,
            rst     => rst,
            dac_in  => dac_in,
            bit_out => bit_out
        );

    -- Proceso de prueba
    process
        procedure run_test(val : integer; name : string; expected_count : integer) is
        begin
            dac_in <= std_logic_vector(to_signed(val, 8));
            
            -- Ponemos reset en alto para que el contador se limpie internamente
            rst <= '1';
            wait for 200 ns;
            
            -- Quitamos el reset y medimos exactamente 256 ciclos de reloj
            rst <= '0';
            wait for CLK_PERIOD * 256; 
            
            report "Test " & name & ": Unos = " & integer'image(bit_count) & 
                   " (esperado ~" & integer'image(expected_count) & ")" severity note;
            
            rst <= '1';
            wait for 100 ns;
        end procedure;
    begin
        wait for 100 ns;
        
        -- Test 1: 0 (mitad de escala) -> 50% (128)
        run_test(0, "dac_in = 0  ", 128);
        
        -- Test 2: +64 (positivo) -> 75% (192)
        run_test(64, "dac_in = 64 ", 192);
        
        -- Test 3: -64 (negativo) -> 25% (64)
        run_test(-64, "dac_in = -64", 64);

        report "==========================================" severity note;
        report "RESULTADOS - sigma_delta"               severity note;
        report "Si las densidades se acercan a lo esperado, el modulador funciona." severity note;
        report "==========================================" severity note;
        
        sim_done <= true;
        wait;
    end process;

    -- Contador de unos en la salida (ÚNICO proceso que escribe en bit_count)
    process (clk)
    begin
        if rising_edge(clk) then
            if rst = '1' then
                bit_count <= 0; -- Se reinicia automáticamente aquí
            elsif bit_out = '1' then
                bit_count <= bit_count + 1;
            end if;
        end if;
    end process;

end architecture sim;