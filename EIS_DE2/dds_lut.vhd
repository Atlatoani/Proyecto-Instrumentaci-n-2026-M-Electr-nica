library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;
use IEEE.MATH_REAL.ALL;

entity dds_lut is
    generic (
        PHASE_WIDTH : integer := 32;
        ADDR_WIDTH  : integer := 8;
        DATA_WIDTH  : integer := 8
    );
    port (
        clk       : in  std_logic;
        rst       : in  std_logic;
        phase_inc : in  unsigned(PHASE_WIDTH-1 downto 0);
        sin_out   : out std_logic_vector(DATA_WIDTH-1 downto 0);
        cos_out   : out std_logic_vector(DATA_WIDTH-1 downto 0)
    );
end entity dds_lut;

architecture rtl of dds_lut is

    constant LUT_DEPTH      : integer := 2**ADDR_WIDTH;  -- 256
    constant QUARTER_PERIOD : integer := LUT_DEPTH / 4;  -- 64 = 90 deg

    -- Tipo de la LUT: enteros con signo de -127 a +127
    type lut_t is array (0 to LUT_DEPTH-1) of integer range -127 to 127;

    -- Función de elaboración: llena la LUT con 127*sin(2*pi*i/N)
    function build_sine_lut return lut_t is
        variable lut_v : lut_t;
    begin
        for i in 0 to LUT_DEPTH-1 loop
            lut_v(i) := integer(round(127.0 * sin(2.0 * MATH_PI * real(i) / real(LUT_DEPTH))));
        end loop;
        return lut_v;
    end function;

    constant SIN_LUT : lut_t := build_sine_lut;

    -- Acumulador de fase
    signal phase_acc : unsigned(PHASE_WIDTH-1 downto 0) := (others => '0');

    -- Direcciones a la LUT
    signal sin_addr : unsigned(ADDR_WIDTH-1 downto 0);
    signal cos_addr : unsigned(ADDR_WIDTH-1 downto 0);

    -- Salidas registradas
    signal sin_d : std_logic_vector(DATA_WIDTH-1 downto 0);
    signal cos_d : std_logic_vector(DATA_WIDTH-1 downto 0);

begin

    -- Acumulador de fase: avanza phase_inc en cada flanco de subida
    process (clk, rst)
    begin
        if rst = '1' then
            phase_acc <= (others => '0');
        elsif rising_edge(clk) then
            phase_acc <= phase_acc + phase_inc;
        end if;
    end process;

    sin_addr <= phase_acc(PHASE_WIDTH-1 downto PHASE_WIDTH-ADDR_WIDTH);
    cos_addr <= sin_addr + to_unsigned(QUARTER_PERIOD, ADDR_WIDTH);

    process (clk, rst)
    begin
        if rst = '1' then
            sin_d <= (others => '0');
            cos_d <= (others => '0');
        elsif rising_edge(clk) then
            sin_d <= std_logic_vector(to_signed(SIN_LUT(to_integer(sin_addr)), DATA_WIDTH));
            cos_d <= std_logic_vector(to_signed(SIN_LUT(to_integer(cos_addr)), DATA_WIDTH));
        end if;
    end process;

    sin_out <= sin_d;
    cos_out <= cos_d;

end architecture rtl;