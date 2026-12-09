library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity uart_tx is
    port (
        clk   : in  std_logic;                    -- Reloj de 115.2 kHz (clk_uart)
        rst   : in  std_logic;
        data  : in  std_logic_vector(7 downto 0); -- Byte a transmitir
        send  : in  std_logic;                    -- Pulso para iniciar transmisión
        tx    : out std_logic;                    -- Línea serie de salida
        busy  : out std_logic                     -- '1' mientras transmite
    );
end entity uart_tx;

architecture rtl of uart_tx is

    -- Cambiamos DATA por S_DATA para no chocar con el puerto 'data'
    type state_t is (IDLE, START, S_DATA, STOP);
    signal state : state_t := IDLE;

    signal shift_reg : std_logic_vector(7 downto 0);
    signal bit_cnt   : integer range 0 to 7 := 0;
    signal tx_reg    : std_logic := '1';
    signal busy_reg  : std_logic := '0';

begin

    tx   <= tx_reg;
    busy <= busy_reg;

    process (clk, rst)
    begin
        if rst = '1' then
            state     <= IDLE;
            tx_reg    <= '1';
            busy_reg  <= '0';
            bit_cnt   <= 0;
            shift_reg <= (others => '0');
        elsif rising_edge(clk) then
            case state is
                when IDLE =>
                    tx_reg   <= '1';
                    busy_reg <= '0';
                    if send = '1' then
                        shift_reg <= data;
                        busy_reg  <= '1';
                        state     <= START;
                    end if;

                when START =>
                    tx_reg <= '0'; -- Bit de inicio
                    bit_cnt <= 0;
                    state   <= S_DATA;

                when S_DATA =>
                    tx_reg <= shift_reg(0); -- Transmitir LSB
                    shift_reg <= '0' & shift_reg(7 downto 1); -- Desplazar a la derecha
                    
                    if bit_cnt = 7 then
                        state <= STOP;
                    else
                        bit_cnt <= bit_cnt + 1;
                    end if;

                when STOP =>
                    tx_reg   <= '1'; -- Bit de parada
                    busy_reg <= '0';
                    state    <= IDLE;
            end case;
        end if;
    end process;

end architecture rtl;