library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity spi_master is
    generic (
        CLK_DIV : integer := 32  -- 50 MHz / 32 = 1.5625 MHz SCLK
    );
    port (
        clk     : in  std_logic;
        rst     : in  std_logic;
        start   : in  std_logic;
        channel : in  std_logic_vector(2 downto 0);
        miso    : in  std_logic;                     
        sclk    : out std_logic;
        mosi    : out std_logic;
        cs      : out std_logic;
        do_out  : out std_logic_vector(9 downto 0);
        drdy    : out std_logic
    );
end entity spi_master;

architecture rtl of spi_master is

    type state_t is (IDLE, ASSERT_CS, TRANSFER, DEASSERT_CS, DONE);
    signal state : state_t := IDLE;

    signal clk_cnt  : integer range 0 to CLK_DIV-1 := 0;
    signal bit_cnt  : integer range 0 to 16 := 0;
    signal tx_reg   : std_logic_vector(15 downto 0);
    signal rx_reg   : std_logic_vector(15 downto 0);
    
    signal sclk_reg : std_logic := '0';
    signal cs_reg   : std_logic := '1';
    signal mosi_reg : std_logic := '0';
    signal do_reg   : std_logic_vector(9 downto 0) := (others => '0');
    signal drdy_reg : std_logic := '0';

begin

    sclk <= sclk_reg;
    cs   <= cs_reg;
    mosi <= mosi_reg;
    do_out <= do_reg;
    drdy <= drdy_reg;

    process (clk, rst)
    begin
        if rst = '1' then
            state    <= IDLE;
            clk_cnt  <= 0;
            bit_cnt  <= 0;
            sclk_reg <= '0';
            cs_reg   <= '1';
            mosi_reg <= '0';
            drdy_reg <= '0';
            tx_reg   <= (others => '0');
            rx_reg   <= (others => '0');
        elsif rising_edge(clk) then
            
            if clk_cnt = CLK_DIV-1 then
                clk_cnt <= 0;
            else
                clk_cnt <= clk_cnt + 1;
            end if;

            case state is
                when IDLE =>
                    sclk_reg <= '0';
                    cs_reg   <= '1';
                    drdy_reg <= '0';
                    if start = '1' then
                        tx_reg <= "11" & channel & "00000000000";
                        bit_cnt <= 0;
                        state   <= ASSERT_CS;
                    end if;

                when ASSERT_CS =>
                    cs_reg <= '0';
                    if clk_cnt = CLK_DIV/2 - 1 then
                        state <= TRANSFER;
                        mosi_reg <= tx_reg(15);
                        tx_reg   <= tx_reg(14 downto 0) & '0';
                    end if;

                when TRANSFER =>
                    if clk_cnt = CLK_DIV-1 then
                        sclk_reg <= not sclk_reg;
                        
                        if sclk_reg = '0' then
                            -- Flanco de subida (0 a 1): Leemos MISO
                            rx_reg <= rx_reg(14 downto 0) & miso; 
                        else
                            -- Flanco de bajada (1 a 0): Preparamos siguiente MOSI
                            if bit_cnt < 15 then
                                mosi_reg <= tx_reg(15);
                                tx_reg <= tx_reg(14 downto 0) & '0';
                                bit_cnt <= bit_cnt + 1;
                            else
                                state <= DEASSERT_CS;
                            end if;
                        end if;
                    end if;

                when DEASSERT_CS =>
                    sclk_reg <= '0';
                    cs_reg   <= '1';
                    -- El MCP3008 envía 1 bit nulo + 10 de dato en los últimos 11 bits.
                    -- Tomamos los 10 LSB.
                    do_reg   <= rx_reg(9 downto 0); 
                    drdy_reg <= '1';
                    state    <= DONE;

                when DONE =>
                    drdy_reg <= '0';
                    if start = '0' then
                        state <= IDLE;
                    end if;
            end case;
        end if;
    end process;

end architecture rtl;