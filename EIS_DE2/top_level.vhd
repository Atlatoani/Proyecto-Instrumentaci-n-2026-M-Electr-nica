library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity top_level is
    port (
        -- Pines de la DE2
        CLOCK_50  : in  std_logic;                       -- Reloj 50 MHz (PIN_N2)
        KEY       : in  std_logic_vector(3 downto 0);    -- Botones (activos en bajo)
        
        -- Pines de comunicación y control
        UART_TXD  : out std_logic;                       -- Puerto serie placa DE2
        GPIO_0    : inout std_logic_vector(35 downto 0); -- Conector de expansión JP1
        
        -- Pines de depuración visual
        LEDR      : out std_logic_vector(17 downto 0);   -- LEDs rojos
        HEX0      : out std_logic_vector(6 downto 0);    -- Displays 7-seg
        HEX1      : out std_logic_vector(6 downto 0)
    );
end entity top_level;

architecture structural of top_level is

    signal rst        : std_logic;
    signal start_btn  : std_logic;
    
    -- Relojes y habilitaciones
    signal clk_sys    : std_logic;
    signal clk_uart   : std_logic;
    signal ce_sample  : std_logic; 
    
    -- DDS y Sigma-Delta
    signal phase_inc  : unsigned(31 downto 0);
    signal sin_out    : std_logic_vector(7 downto 0);
    signal cos_out    : std_logic_vector(7 downto 0);
    signal sd_bit     : std_logic;
    
    -- SPI y ADC
    signal spi_start  : std_logic;
    signal spi_drdy   : std_logic;
    signal adc_data   : std_logic_vector(9 downto 0);
    
    -- Lock-In
    signal lockin_N     : unsigned(15 downto 0);
    signal lockin_done  : std_logic;
    signal I_out        : std_logic_vector(31 downto 0);
    signal Q_out        : std_logic_vector(31 downto 0);
    
    -- Formateador y UART
    signal f_idx        : unsigned(15 downto 0);
    signal range_sel    : std_logic;
    signal fmt_start    : std_logic;
    signal fmt_done     : std_logic;
    signal uart_data    : std_logic_vector(7 downto 0);
    signal uart_send    : std_logic;
    signal uart_busy    : std_logic;
    signal uart_tx_sig  : std_logic;
    
    -- FSM
    signal fsm_busy     : std_logic;

    function hex_to_7seg (hex : unsigned(3 downto 0)) return std_logic_vector is
        variable seg : std_logic_vector(6 downto 0);
    begin
        case hex is
            when "0000" => seg := "1000000"; -- 0
            when "0001" => seg := "1111001"; -- 1
            when "0010" => seg := "0100100"; -- 2
            when "0011" => seg := "0110000"; -- 3
            when "0100" => seg := "0011001"; -- 4
            when "0101" => seg := "0010010"; -- 5
            when "0110" => seg := "0000010"; -- 6
            when "0111" => seg := "1111000"; -- 7
            when "1000" => seg := "0000000"; -- 8
            when "1001" => seg := "0010000"; -- 9
            when others => seg := "1111111"; -- Apagado
        end case;
        return seg;
    end function;

begin

    -- 1. Acondicionamiento de botones (activos en bajo en la DE2)
    rst       <= not KEY(0);
    start_btn <= not KEY(1);

    -- 2. Conexión de salidas directas a GPIO_0 (JP1)
    GPIO_0(0) <= sd_bit;       -- Pin 2 JP1: Bitstream Sigma-Delta
    GPIO_0(4) <= uart_tx_sig;  -- Pin 7 JP1: Salida UART hacia CH340
    GPIO_0(6) <= fsm_busy;     -- Debug opcional
    UART_TXD  <= uart_tx_sig;
    
    -- 3. Instanciación de módulos
    U_CLK: entity work.clk_gen
        port map (
            clk_in => CLOCK_50, rst => rst,
            clk_sys => clk_sys, ce_sample => ce_sample, clk_uart => clk_uart
        );

    U_DDS: entity work.dds_lut
        port map (
            clk => clk_sys, rst => rst, phase_inc => phase_inc,
            sin_out => sin_out, cos_out => cos_out
        );

    U_SIGMA: entity work.sigma_delta
        port map (
            clk => clk_sys, rst => rst, dac_in => sin_out, bit_out => sd_bit
        );

    U_SPI: entity work.spi_master
        generic map ( CLK_DIV => 32 )
        port map (
            clk => clk_sys, rst => rst, start => spi_start, channel => "000",
            miso => GPIO_0(5),   -- Pin 8 JP1: DOUT del ADC
            sclk => GPIO_0(2),   -- Pin 4 JP1: CLK del ADC
            mosi => GPIO_0(3),   -- Pin 5 JP1: DIN del ADC
            cs   => GPIO_0(1),   -- Pin 3 JP1: CS del ADC
            do_out => adc_data, drdy => spi_drdy
        );

    U_LOCKIN: entity work.lockin_core
        port map (
            clk => clk_sys, rst => rst, 
            start => spi_drdy, 
            N => lockin_N, 
            sample_in => adc_data, 
            sin_in => sin_out, 
            cos_in => cos_out,
            I_out => I_out, Q_out => Q_out, done => lockin_done
        );

    U_FORMATTER: entity work.frame_formatter
        port map (
            clk => clk_uart, rst => rst, start => fmt_start,
            f_idx => f_idx, range_sel => range_sel, N => lockin_N,
            I_in => I_out, Q_in => Q_out,
            tx_data => uart_data, tx_send => uart_send,
            uart_busy => uart_busy, busy => open, done => fmt_done
        );

    U_UART: entity work.uart_tx
        port map (
            clk => clk_uart, rst => rst, data => uart_data, send => uart_send,
            tx => uart_tx_sig, busy => uart_busy
        );

    U_FSM: entity work.fsm_sweep
        port map (
            clk => clk_sys, rst => rst, start => start_btn,
            ce_sample => ce_sample,
            spi_drdy => spi_drdy, lockin_done => lockin_done, formatter_done => fmt_done,
            phase_inc => phase_inc, 
            spi_start => spi_start, 
            lockin_start => open,
            lockin_N => lockin_N, 
            formatter_start => fmt_start, 
            f_idx => f_idx,
            range_sel => range_sel, 
            busy => fsm_busy
        );

    -- 4. Depuración visual en LEDs y Displays
    LEDR(0) <= fsm_busy;
    LEDR(1) <= uart_busy;
    LEDR(2) <= spi_drdy;
    
    HEX1 <= hex_to_7seg(f_idx(15 downto 12));
    HEX0 <= hex_to_7seg(f_idx(11 downto 8));

end architecture structural;


