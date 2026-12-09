library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity sigma_delta is
    port (
        clk     : in  std_logic;
        rst     : in  std_logic;
        dac_in  : in  std_logic_vector(7 downto 0); 
        bit_out : out std_logic                     
    );
end entity sigma_delta;

architecture rtl of sigma_delta is

    -- Integrador de 16 bits (rango seguro para sumas y restas)
    signal integrator : integer range -32768 to 32767 := 0;
    signal bit_reg    : std_logic := '0';
    
    -- Variables para la lógica
    signal dac_int    : integer range -128 to 127;
    signal feedback   : integer range -128 to 127;

begin

    -- Convertimos la entrada a entero con signo
    dac_int <= to_integer(signed(dac_in));

    -- Realimentación: si salió '1' se resta 127, si salió '0' se suma 128
    feedback <= 127 when bit_reg = '1' else -128;

    process (clk, rst)
        variable next_integrator : integer range -32768 to 32767;
    begin
        if rst = '1' then
            integrator <= 0;
            bit_reg    <= '0';
        elsif rising_edge(clk) then
            -- Cálculo del siguiente estado del integrador
            next_integrator := integrator + dac_int - feedback;
            
            -- Actualización del integrador
            integrator <= next_integrator;
            
            -- Cuantizador: si es positivo saca '1', si es negativo '0'
            if next_integrator >= 0 then
                bit_reg <= '1';
            else
                bit_reg <= '0';
            end if;
        end if;
    end process;

    bit_out <= bit_reg;

end architecture rtl;