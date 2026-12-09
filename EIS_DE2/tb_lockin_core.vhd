--------------------------------------------------------------------------------
-- tb_lockin_core.vhd
-- Verifica:
--   1) Muestra centrada (512) -> I=0, Q=0
--   2) Muestra positiva (1023) -> I, Q proporcionales
--   3) Muestra negativa (0)    -> I, Q negativos
--------------------------------------------------------------------------------
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_lockin_core is
end entity tb_lockin_core;

architecture sim of tb_lockin_core is

    constant CLK_PERIOD : time := 20 ns;

    signal clk       : std_logic := '0';
    signal rst       : std_logic := '1';
    signal start     : std_logic := '0';
    signal N         : unsigned(15 downto 0) := to_unsigned(10, 16); -- N = 10 muestras
    signal sample_in : std_logic_vector(9 downto 0) := (others => '0');
    signal sin_in    : std_logic_vector(7 downto 0) := (others => '0');
    signal cos_in    : std_logic_vector(7 downto 0) := (others => '0');
    signal I_out     : std_logic_vector(31 downto 0);
    signal Q_out     : std_logic_vector(31 downto 0);
    signal done      : std_logic;
    
    signal sim_done  : boolean := false;

begin

    clk <= not clk after CLK_PERIOD/2 when not sim_done else '0';

    DUT: entity work.lockin_core
        port map (
            clk => clk, rst => rst, start => start, N => N,
            sample_in => sample_in, sin_in => sin_in, cos_in => cos_in,
            I_out => I_out, Q_out => Q_out, done => done
        );

    process
    begin
        wait for 100 ns;
        rst <= '0';
        wait for 100 ns;
        
        -- ==========================================
        -- TEST 1: Muestra centrada (512 -> Offset 0)
        -- ==========================================
        sample_in <= std_logic_vector(to_unsigned(512, 10)); 
        sin_in    <= std_logic_vector(to_signed(10, 8));
        cos_in    <= std_logic_vector(to_signed(20, 8));
        
        for i in 1 to 10 loop
            wait until rising_edge(clk); start <= '1';
            wait until rising_edge(clk); start <= '0';
            wait until rising_edge(clk);
        end loop;
        wait for CLK_PERIOD * 2; -- Esperar a que se estabilice la salida
        
        if signed(I_out) = 0 and signed(Q_out) = 0 then
            report "Test 1 (Centrada) PASS: I=0, Q=0" severity note;
        else
            report "Test 1 FAIL" severity error;
        end if;
        
        -- ==========================================
        -- TEST 2: Muestra Positiva (1023 -> +511)
        -- ==========================================
        sample_in <= std_logic_vector(to_unsigned(1023, 10));
        
        for i in 1 to 10 loop
            wait until rising_edge(clk); start <= '1';
            wait until rising_edge(clk); start <= '0';
            wait until rising_edge(clk);
        end loop;
        wait for CLK_PERIOD * 2;
        
        if signed(I_out) = 102200 and signed(Q_out) = 51100 then
            report "Test 2 (Positiva) PASS: I=102200, Q=51100" severity note;
        else
            report "Test 2 FAIL: I=" & integer'image(to_integer(signed(I_out))) & ", Q=" & integer'image(to_integer(signed(Q_out))) severity error;
        end if;

        -- ==========================================
        -- TEST 3: Muestra Negativa (0 -> -512)
        -- ==========================================
        sample_in <= std_logic_vector(to_unsigned(0, 10));
        
        for i in 1 to 10 loop
            wait until rising_edge(clk); start <= '1';
            wait until rising_edge(clk); start <= '0';
            wait until rising_edge(clk);
        end loop;
        wait for CLK_PERIOD * 2;
        
        if signed(I_out) = -102400 and signed(Q_out) = -51200 then
            report "Test 3 (Negativa) PASS: I=-102400, Q=-51200" severity note;
        else
            report "Test 3 FAIL: I=" & integer'image(to_integer(signed(I_out))) & ", Q=" & integer'image(to_integer(signed(Q_out))) severity error;
        end if;

        report "==========================================" severity note;
        sim_done <= true;
        wait;
    end process;

end architecture sim;