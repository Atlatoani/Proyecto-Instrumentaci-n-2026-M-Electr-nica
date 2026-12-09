library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity frame_formatter is
    port (
        clk       : in  std_logic;                      -- clk_uart (115.2 kHz)
        rst       : in  std_logic;
        start     : in  std_logic;                      -- Pulso para iniciar
        f_idx     : in  unsigned(15 downto 0);          -- Frecuencia (Hz)
        range_sel : in  std_logic;
        N         : in  unsigned(15 downto 0);
        I_in      : in  std_logic_vector(31 downto 0);
        Q_in      : in  std_logic_vector(31 downto 0);
        
        tx_data   : out std_logic_vector(7 downto 0);   -- Byte a enviar al UART
        tx_send   : out std_logic;                      -- Pulso para uart_tx
        uart_busy : in  std_logic;                      -- Estado del uart_tx
        busy      : out std_logic;                      -- Formateo en proceso
        done      : out std_logic                       -- Fin del envío
    );
end entity frame_formatter;

architecture rtl of frame_formatter is

    -- Algoritmo Double Dabble para binario -> BCD
    function to_bcd (bin : unsigned(31 downto 0)) return unsigned is
        variable bcd  : unsigned(39 downto 0) := (others => '0');
        variable bint : unsigned(31 downto 0) := bin;
    begin
        for i in 0 to 31 loop
            bcd(39 downto 1) := bcd(38 downto 0);
            bcd(0) := bint(31);
            bint(31 downto 1) := bint(30 downto 0);
            bint(0) := '0';
            if i < 31 then
                if bcd(3 downto 0) > 4 then bcd(3 downto 0) := bcd(3 downto 0) + 3; end if;
                if bcd(7 downto 4) > 4 then bcd(7 downto 4) := bcd(7 downto 4) + 3; end if;
                if bcd(11 downto 8) > 4 then bcd(11 downto 8) := bcd(11 downto 8) + 3; end if;
                if bcd(15 downto 12) > 4 then bcd(15 downto 12) := bcd(15 downto 12) + 3; end if;
                if bcd(19 downto 16) > 4 then bcd(19 downto 16) := bcd(19 downto 16) + 3; end if;
                if bcd(23 downto 20) > 4 then bcd(23 downto 20) := bcd(23 downto 20) + 3; end if;
                if bcd(27 downto 24) > 4 then bcd(27 downto 24) := bcd(27 downto 24) + 3; end if;
                if bcd(31 downto 28) > 4 then bcd(31 downto 28) := bcd(31 downto 28) + 3; end if;
                if bcd(35 downto 32) > 4 then bcd(35 downto 32) := bcd(35 downto 32) + 3; end if;
                if bcd(39 downto 36) > 4 then bcd(39 downto 36) := bcd(39 downto 36) + 3; end if;
            end if;
        end loop;
        return bcd;
    end function;

    type state_t is (IDLE, BUILD, SEND, WAIT_ACK, WAIT_FINISH, DONE_STATE);
    signal state : state_t := IDLE;

    type buf_t is array (0 to 63) of std_logic_vector(7 downto 0);
    signal tx_buf : buf_t;
    signal len, idx : integer range 0 to 63 := 0;
    
    signal busy_reg, done_reg : std_logic := '0';

begin

    busy <= busy_reg;
    done <= done_reg;

    process (clk, rst)
        variable ptr       : integer;
        variable bcd_val   : unsigned(39 downto 0);
        variable u_val     : unsigned(31 downto 0);
        variable started   : boolean;
        variable digit     : integer;
    begin
        if rst = '1' then
            state    <= IDLE;
            busy_reg <= '0';
            done_reg <= '0';
            tx_send  <= '0';
        elsif rising_edge(clk) then
            done_reg <= '0';
            tx_send  <= '0';
            
            case state is
                when IDLE =>
                    busy_reg <= '0';
                    if start = '1' then
                        busy_reg <= '1';
                        state    <= BUILD;
                    end if;

                when BUILD =>
                    ptr := 0;
                    
                    -- 1. Frecuencia (f_idx)
                    bcd_val := to_bcd(x"0000" & f_idx);
                    started := false;
                    for i in 9 downto 0 loop
                        digit := to_integer(bcd_val(i*4+3 downto i*4));
                        if digit /= 0 or started or i = 0 then
                            tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('0') + digit, 8));
                            ptr := ptr + 1; started := true;
                        end if;
                    end loop;
                    
                    -- 2. Coma
                    tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos(','), 8)); ptr := ptr + 1;
                    
                    -- 3. Range (0 o 1)
                    if range_sel = '0' then tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('0'), 8));
                    else tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('1'), 8)); end if;
                    ptr := ptr + 1;
                    
                    -- 4. Coma
                    tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos(','), 8)); ptr := ptr + 1;
                    
                    -- 5. N (muestras)
                    bcd_val := to_bcd(x"0000" & N);
                    started := false;
                    for i in 9 downto 0 loop
                        digit := to_integer(bcd_val(i*4+3 downto i*4));
                        if digit /= 0 or started or i = 0 then
                            tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('0') + digit, 8));
                            ptr := ptr + 1; started := true;
                        end if;
                    end loop;
                    
                    -- 6. Coma
                    tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos(','), 8)); ptr := ptr + 1;
                    
                    -- 7. I (Valor en fase)
                    if signed(I_in) < 0 then
                        tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('-'), 8)); ptr := ptr + 1;
                        u_val := unsigned(-signed(I_in));
                    else
                        u_val := unsigned(I_in);
                    end if;
                    bcd_val := to_bcd(u_val);
                    started := false;
                    for i in 9 downto 0 loop
                        digit := to_integer(bcd_val(i*4+3 downto i*4));
                        if digit /= 0 or started or i = 0 then
                            tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('0') + digit, 8));
                            ptr := ptr + 1; started := true;
                        end if;
                    end loop;
                    
                    -- 8. Coma
                    tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos(','), 8)); ptr := ptr + 1;
                    
                    -- 9. Q (Valor en cuadratura)
                    if signed(Q_in) < 0 then
                        tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('-'), 8)); ptr := ptr + 1;
                        u_val := unsigned(-signed(Q_in));
                    else
                        u_val := unsigned(Q_in);
                    end if;
                    bcd_val := to_bcd(u_val);
                    started := false;
                    for i in 9 downto 0 loop
                        digit := to_integer(bcd_val(i*4+3 downto i*4));
                        if digit /= 0 or started or i = 0 then
                            tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos('0') + digit, 8));
                            ptr := ptr + 1; started := true;
                        end if;
                    end loop;
                    
                    -- 10. Salto de línea
                    tx_buf(ptr) <= std_logic_vector(to_unsigned(character'pos(LF), 8)); ptr := ptr + 1;
                    
                    len   <= ptr;
                    idx   <= 0;
                    state <= SEND;

                when SEND =>
                    tx_data <= tx_buf(idx);
                    tx_send <= '1';
                    state   <= WAIT_ACK;

                when WAIT_ACK =>
                    if uart_busy = '1' then
                        state <= WAIT_FINISH;
                    end if;

                when WAIT_FINISH =>
                    if uart_busy = '0' then
                        if idx = len - 1 then
                            state <= DONE_STATE;
                        else
                            idx   <= idx + 1;
                            state <= SEND;
                        end if;
                    end if;

                when DONE_STATE =>
                    done_reg <= '1';
                    busy_reg <= '0';
                    state    <= IDLE;
            end case;
        end if;
    end process;

end architecture rtl;