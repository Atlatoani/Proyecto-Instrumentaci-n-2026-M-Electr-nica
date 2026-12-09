library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity fsm_sweep is
    port (
        clk             : in  std_logic;
        rst             : in  std_logic;
        start           : in  std_logic;
        ce_sample       : in  std_logic;                     -- Pulso 100 kSPS desde clk_gen
        spi_drdy        : in  std_logic;
        lockin_done     : in  std_logic;
        formatter_done  : in  std_logic;
        phase_inc       : out unsigned(31 downto 0);
        spi_start       : out std_logic;
        lockin_start    : out std_logic;
        lockin_N        : out unsigned(15 downto 0);
        formatter_start : out std_logic;
        f_idx           : out unsigned(15 downto 0);
        range_sel       : out std_logic;
        busy            : out std_logic
    );
end entity fsm_sweep;

architecture rtl of fsm_sweep is

    type state_t is (IDLE, SET_FREQ, WAIT_SETTLE, ACQUIRE, SEND_DATA, WAIT_FMT_CLEAR, NEXT_FREQ, DONE_STATE);
    signal state : state_t := IDLE;

    type sweep_array_t is array (0 to 6) of unsigned(31 downto 0);
    type freq_array_t is array (0 to 6) of unsigned(15 downto 0);
    type n_array_t is array (0 to 6) of unsigned(15 downto 0);

    constant FREQ_HZ : freq_array_t := (
        to_unsigned(500, 16), to_unsigned(1000, 16), to_unsigned(2000, 16), 
        to_unsigned(4000, 16), to_unsigned(5000, 16), to_unsigned(8000, 16), 
        to_unsigned(10000, 16)
    );

    constant N_VALS : n_array_t := (
        to_unsigned(3200, 16), to_unsigned(1600, 16), to_unsigned(800, 16), 
        to_unsigned(400, 16), to_unsigned(320, 16), to_unsigned(200, 16), 
        to_unsigned(160, 16)
    );

    constant PHASE_INCS : sweep_array_t := (
        to_unsigned(42950, 32), to_unsigned(85899, 32), to_unsigned(171799, 32),
        to_unsigned(343597, 32), to_unsigned(429497, 32), to_unsigned(687195, 32),
        to_unsigned(858993, 32)
    );

    signal current_idx : integer range 0 to 6 := 0;
    signal settle_cnt  : integer range 0 to 50000 := 0;
    
    -- Sincronizador para formatter_done (de 115.2 kHz a 50 MHz)
    signal fmt_done_sync1, fmt_done_sync2 : std_logic := '0';
    
    signal busy_reg            : std_logic := '0';
    signal spi_start_reg       : std_logic := '0';
    signal lockin_start_reg    : std_logic := '0';
    signal formatter_start_reg : std_logic := '0';

begin

    busy            <= busy_reg;
    spi_start       <= spi_start_reg;
    lockin_start    <= lockin_start_reg;
    formatter_start <= formatter_start_reg;
    range_sel       <= '0'; -- Fijo en 0 para Rs de 10k

    process (clk, rst)
    begin
        if rst = '1' then
            state               <= IDLE;
            current_idx         <= 0;
            phase_inc           <= (others => '0');
            lockin_N            <= (others => '0');
            f_idx               <= (others => '0');
            settle_cnt          <= 0;
            fmt_done_sync1      <= '0';
            fmt_done_sync2      <= '0';
            busy_reg            <= '0';
            spi_start_reg       <= '0';
            lockin_start_reg    <= '0';
            formatter_start_reg <= '0';
            
        elsif rising_edge(clk) then
            -- Sincronización de dos etapas para la señal lenta formatter_done
            fmt_done_sync1 <= formatter_done;
            fmt_done_sync2 <= fmt_done_sync1;

            -- Pulso de 1 ciclo para iniciar cada conversión SPI
            spi_start_reg    <= '0';
            lockin_start_reg <= '0';

            case state is
                when IDLE =>
                    busy_reg            <= '0';
                    formatter_start_reg <= '0';
                    if start = '1' then
                        current_idx <= 0;
                        busy_reg    <= '1';
                        state       <= SET_FREQ;
                    end if;

                when SET_FREQ =>
                    phase_inc  <= PHASE_INCS(current_idx);
                    lockin_N   <= N_VALS(current_idx);
                    f_idx      <= FREQ_HZ(current_idx);
                    settle_cnt <= 0;
                    state      <= WAIT_SETTLE;

                when WAIT_SETTLE =>
                    -- Esperar 1 ms (50,000 ciclos a 50 MHz) a que el filtro analógico se estabilice
                    if settle_cnt = 50000 then
                        state <= ACQUIRE;
                    else
                        settle_cnt <= settle_cnt + 1;
                    end if;

                when ACQUIRE =>
                    -- Disparar el SPI cada vez que llega un pulso de muestreo (100 kSPS)
                    if ce_sample = '1' then
                        spi_start_reg <= '1';
                    end if;
                    
                    if spi_drdy = '1' then
                        lockin_start_reg <= '1';
                    end if;
                    
                    -- Avanzar solo cuando el Lock-In completa las N muestras
                    if lockin_done = '1' then
                        state <= SEND_DATA;
                    end if;

                when SEND_DATA =>
                    -- Mantener start en alto hasta que el dominio UART confirme que terminó
                    formatter_start_reg <= '1';
                    if fmt_done_sync2 = '1' then
                        formatter_start_reg <= '0';
                        state               <= WAIT_FMT_CLEAR;
                    end if;

                when WAIT_FMT_CLEAR =>
                    -- Esperar a que formatter_done baje antes de pasar a la siguiente frecuencia
                    if fmt_done_sync2 = '0' then
                        state <= NEXT_FREQ;
                    end if;

                when NEXT_FREQ =>
                    if current_idx = 6 then
                        state <= DONE_STATE;
                    else
                        current_idx <= current_idx + 1;
                        state       <= SET_FREQ;
                    end if;

                when DONE_STATE =>
                    busy_reg <= '0';
                    -- Esperar a que sueltes el botón KEY(1) antes de volver a IDLE
                    if start = '0' then
                        state <= IDLE;
                    end if;
            end case;
        end if;
    end process;

end architecture rtl;