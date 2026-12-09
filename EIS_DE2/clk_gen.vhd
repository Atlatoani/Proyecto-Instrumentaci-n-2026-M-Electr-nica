library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity clk_gen is
    generic (
        SAMPLE_DIV  : integer := 500;   -- 50 MHz / 500 = 100 kSPS
        UART_TOGGLE : integer := 217    -- toggle cada 217 ciclos -> 115,207 Hz
    );
    port (
        clk_in    : in  std_logic;
        rst       : in  std_logic;      -- activo alto
        clk_sys   : out std_logic;
        ce_sample : out std_logic;
        clk_uart  : out std_logic
    );
end entity clk_gen;

architecture rtl of clk_gen is

    signal sample_cnt  : integer range 0 to SAMPLE_DIV - 1 := 0;
    signal uart_cnt    : integer range 0 to UART_TOGGLE - 1 := 0;
    signal clk_uart_i  : std_logic := '0';
    signal ce_sample_i : std_logic := '0';

begin

    clk_sys <= clk_in;

    -- Generador de ce_sample: pulso de 1 ciclo cada SAMPLE_DIV ciclos
    process (clk_in, rst)
    begin
        if rst = '1' then
            sample_cnt  <= 0;
            ce_sample_i <= '0';
        elsif rising_edge(clk_in) then
            if sample_cnt = SAMPLE_DIV - 1 then
                sample_cnt  <= 0;
                ce_sample_i <= '1';
            else
                sample_cnt  <= sample_cnt + 1;
                ce_sample_i <= '0';
            end if;
        end if;
    end process;

    ce_sample <= ce_sample_i;

    -- Generador de clk_uart: división por 2*UART_TOGGLE con 50% duty cycle
    -- 50 MHz / (2*217) = 115,207.37 Hz  (~115,200 bps, error 0.0064%)
    process (clk_in, rst)
    begin
        if rst = '1' then
            uart_cnt   <= 0;
            clk_uart_i <= '0';
        elsif rising_edge(clk_in) then
            if uart_cnt = UART_TOGGLE - 1 then
                uart_cnt   <= 0;
                clk_uart_i <= not clk_uart_i;
            else
                uart_cnt   <= uart_cnt + 1;
            end if;
        end if;
    end process;

    clk_uart <= clk_uart_i;

end architecture rtl;