library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_uart_tx is
end entity tb_uart_tx;

architecture sim of tb_uart_tx is

    -- Periodo para 115200 bps: 1 / 115200 = 8.68 us
    constant CLK_PERIOD : time := 8680 ns; 
    constant TEST_DATA  : std_logic_vector(7 downto 0) := "10100101"; -- 0xA5

    signal clk  : std_logic := '0';
    signal rst  : std_logic := '1';
    signal data : std_logic_vector(7 downto 0) := (others => '0');
    signal send : std_logic := '0';
    signal tx   : std_logic;
    signal busy : std_logic;

    signal rx_data : std_logic_vector(7 downto 0) := (others => '0');
    signal sim_done : boolean := false;

begin

    clk <= not clk after CLK_PERIOD/2 when not sim_done else '0';

    DUT: entity work.uart_tx
        port map (
            clk => clk, rst => rst, data => data, send => send, tx => tx, busy => busy
        );

    -- Proceso de prueba
    process
    begin
        wait for 100 ns;
        rst <= '0';
        wait for CLK_PERIOD;
        
        -- Iniciar transmisión
        data <= TEST_DATA;
        send <= '1';
        wait for CLK_PERIOD;
        send <= '0';
        
        -- Esperar a que la transmisión termine
        wait until busy = '0' and tx = '1';
        wait for CLK_PERIOD * 2;
        
        -- Verificar resultado
        if rx_data = TEST_DATA then
            report "PASS: Byte recibido correctamente: " & integer'image(to_integer(unsigned(rx_data))) severity note;
        else
            report "FAIL: Se esperaba " & integer'image(to_integer(unsigned(TEST_DATA))) & " y se obtuvo " & integer'image(to_integer(unsigned(rx_data))) severity error;
        end if;
        
        sim_done <= true;
        wait;
    end process;

    -- Receptor UART Virtual (Escucha el cable 'tx')
    process
    begin
        wait until falling_edge(tx); -- Detecta el bit de inicio (start)
        
        -- Saltar al centro del primer bit de datos (1.5 periodos de reloj)
        wait for CLK_PERIOD + (CLK_PERIOD/2); 
        
        -- Muestrear los 8 bits
        for i in 0 to 7 loop
            rx_data(i) <= tx;
            if i < 7 then
                wait for CLK_PERIOD;
            end if;
        end loop;
        
        -- Verificar bit de parada (stop)
        wait for CLK_PERIOD;
        if tx /= '1' then
            report "FAIL: Bit de parada incorrecto" severity error;
        end if;
    end process;

end architecture sim;