library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity lockin_core is
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;
        start     : in  std_logic;                      -- Pulso de muestra válida (drdy)
        N         : in  unsigned(15 downto 0);          -- Número de muestras a integrar
        sample_in : in  std_logic_vector(9 downto 0);   -- Datos del ADC
        sin_in    : in  std_logic_vector(7 downto 0);   -- Referencia de seno
        cos_in    : in  std_logic_vector(7 downto 0);   -- Referencia de coseno
        I_out     : out std_logic_vector(31 downto 0);  -- Acumulador en fase
        Q_out     : out std_logic_vector(31 downto 0);  -- Acumulador en cuadratura
        done      : out std_logic                       -- Pulso de fin de integración
    );
end entity lockin_core;

architecture rtl of lockin_core is

    -- Señales con signo para el cálculo
    signal sample_s : signed(10 downto 0);
    signal sin_s    : signed(7 downto 0);
    signal cos_s    : signed(7 downto 0);
    
    -- Resultados de las multiplicaciones (10+1 bits * 8 bits = 19 bits)
    signal mult_I : signed(18 downto 0);
    signal mult_Q : signed(18 downto 0);
    
    -- Acumuladores
    signal acc_I : signed(31 downto 0) := (others => '0');
    signal acc_Q : signed(31 downto 0) := (others => '0');
    
    signal count    : unsigned(15 downto 0) := (others => '0');
    signal done_reg : std_logic := '0';

begin

    -- 1. Eliminación de Offset y conversión a signo
    -- sample_in es 0..1023; lo pasamos a signed y restamos 512.
    sample_s <= signed('0' & sample_in) - 512;
    sin_s    <= signed(sin_in);
    cos_s    <= signed(cos_in);

    -- 2. Multiplicación
    mult_I <= sample_s * cos_s;
    mult_Q <= sample_s * sin_s;

    -- 3. Acumulación y control de N
    process (clk, rst)
    begin
        if rst = '1' then
            acc_I    <= (others => '0');
            acc_Q    <= (others => '0');
            count    <= (others => '0');
            done_reg <= '0';
            I_out    <= (others => '0');
            Q_out    <= (others => '0');
        elsif rising_edge(clk) then
            done_reg <= '0';
            
            if start = '1' then
                if count = N - 1 then
                    -- Última muestra: sumar y registrar salida final
                    I_out    <= std_logic_vector(acc_I + resize(mult_I, 32));
                    Q_out    <= std_logic_vector(acc_Q + resize(mult_Q, 32));
                    
                    -- Resetear acumuladores para la siguiente medición
                    acc_I    <= (others => '0');
                    acc_Q    <= (others => '0');
                    count    <= (others => '0');
                    done_reg <= '1';
                else
                    -- Acumulación normal
                    acc_I <= acc_I + resize(mult_I, 32);
                    acc_Q <= acc_Q + resize(mult_Q, 32);
                    count <= count + 1;
                end if;
            end if;
        end if;
    end process;

    done <= done_reg;

end architecture rtl;