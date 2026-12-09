library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_spi_master is
end entity tb_spi_master;

architecture sim of tb_spi_master is

    constant CLK_PERIOD : time := 20 ns;
    constant ADC_VALUE  : std_logic_vector(9 downto 0) := "0101010101"; -- 0x155 (341)

    signal clk     : std_logic := '0';
    signal rst     : std_logic := '1';
    signal start   : std_logic := '0';
    signal channel : std_logic_vector(2 downto 0) := "000";
    signal sclk    : std_logic;
    signal mosi    : std_logic;
    signal cs      : std_logic;
    signal do_out  : std_logic_vector(9 downto 0);
    signal drdy    : std_logic;
    signal miso    : std_logic := '0'; 

    signal sim_done : boolean := false;

begin

    clk <= not clk after CLK_PERIOD/2 when not sim_done else '0';

    DUT: entity work.spi_master
        generic map ( CLK_DIV => 32 )
        port map (
            clk     => clk,
            rst     => rst,
            start   => start,
            channel => channel,
            miso    => miso, -- Conectado
            sclk    => sclk,
            mosi    => mosi,
            cs      => cs,
            do_out  => do_out,
            drdy    => drdy
        );

    -- Modelo del MCP3008 corregido
    process (sclk, cs)
        variable bit_idx : integer := 0;
    begin
        -- Al bajar CS, preparamos el primer bit (el bit nulo = '0')
        if falling_edge(cs) then
            bit_idx := 0;
            miso <= '0'; 
        end if;

        -- El MCP3008 cambia su salida en el flanco de bajada de SCLK
        if falling_edge(sclk) then
            if bit_idx < 5 then
                -- Los primeros 5 flancos corresponden a la configuración enviada por MOSI
                bit_idx := bit_idx + 1;
            elsif bit_idx >= 5 and bit_idx <= 14 then
                -- Enviamos los 10 bits del ADC (del bit 9 al bit 0)
                miso <= ADC_VALUE(14 - bit_idx); 
                bit_idx := bit_idx + 1;
            else
                miso <= '0';
                bit_idx := bit_idx + 1;
            end if;
        end if;
    end process;

    -- Secuencia de prueba
    process
    begin
        wait for 100 ns;
        rst <= '0';
        wait for 100 ns;

        report "Iniciando conversion SPI..." severity note;
        start <= '1';
        wait for 20 ns;
        start <= '0';

        -- Esperar a que drdy se ponga en 1
        wait until drdy = '1' for 50 us;

        if do_out = ADC_VALUE then
            report "PASS: Dato leido coincide (" & integer'image(to_integer(unsigned(do_out))) & ")" severity note;
        else
            report "FAIL: Dato incorrecto. Se esperaba " & integer'image(to_integer(unsigned(ADC_VALUE))) & " y se obtuvo " & integer'image(to_integer(unsigned(do_out))) severity error;
        end if;

        sim_done <= true;
        wait;
    end process;

end architecture sim;