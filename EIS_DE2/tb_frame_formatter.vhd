library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_frame_formatter is
end entity tb_frame_formatter;

architecture sim of tb_frame_formatter is

    constant CLK_PERIOD : time := 8680 ns; -- 115.2 kHz

    signal clk       : std_logic := '0';
    signal rst       : std_logic := '1';
    signal start     : std_logic := '0';
    signal f_idx     : unsigned(15 downto 0) := to_unsigned(1000, 16); -- 1000 Hz
    signal range_sel : std_logic := '0';
    signal N         : unsigned(15 downto 0) := to_unsigned(160, 16);
    signal I_in      : std_logic_vector(31 downto 0) := std_logic_vector(to_signed(12345, 32));
    signal Q_in      : std_logic_vector(31 downto 0) := std_logic_vector(to_signed(-5678, 32));
    
    signal tx_data   : std_logic_vector(7 downto 0);
    signal tx_send   : std_logic;
    signal uart_busy : std_logic := '0';
    signal busy      : std_logic;
    signal done      : std_logic;
    
    signal sim_done  : boolean := false;

begin

    clk <= not clk after CLK_PERIOD/2 when not sim_done else '0';

    DUT: entity work.frame_formatter
        port map (
            clk => clk, rst => rst, start => start,
            f_idx => f_idx, range_sel => range_sel, N => N, I_in => I_in, Q_in => Q_in,
            tx_data => tx_data, tx_send => tx_send, uart_busy => uart_busy, busy => busy, done => done
        );

    -- Simulador del UART: cuando recibe tx_send, se ocupa 10 ciclos
    process (clk)
        variable cnt : integer := 0;
    begin
        if rising_edge(clk) then
            if tx_send = '1' then
                uart_busy <= '1';
                cnt := 10;
            elsif cnt > 0 then
                cnt := cnt - 1;
                if cnt = 0 then
                    uart_busy <= '0';
                end if;
            end if;
        end if;
    end process;

    -- Monitor para imprimir los caracteres en consola
    process (clk)
    begin
        if rising_edge(clk) then
            if tx_send = '1' then
                -- Si es LF, imprimir salto de línea, sino el caracter
                if tx_data = std_logic_vector(to_unsigned(10, 8)) then
                    report "" severity note;
                else
                    report "[" & character'val(to_integer(unsigned(tx_data))) & "]" severity note;
                end if;
            end if;
        end if;
    end process;

    -- Secuencia de prueba
    process
    begin
        wait for 100 ns;
        rst <= '0';
        wait for CLK_PERIOD;
        
        start <= '1';
        wait for CLK_PERIOD;
        start <= '0';
        
        wait until done = '1';
        wait for CLK_PERIOD * 2;
        
        sim_done <= true;
        wait;
    end process;

end architecture sim;