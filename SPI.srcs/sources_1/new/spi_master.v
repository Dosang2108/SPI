module spi_master #(
    parameter CLK_DIV     = 4,    // SPI clock = sys_clk / (2 * CLK_DIV)
    parameter DATA_WIDTH  = 8
)(
    input  wire        sys_clk,
    input  wire        rst_n,

    // Control interface
    input  wire        start,        // Bắt đầu transaction
    input  wire [7:0]  cmd,          // SPI command
    input  wire [23:0] addr,         // 24-bit address
    input  wire        addr_en,      // Có gửi address không
    input  wire [7:0]  tx_data,      // Dữ liệu gửi (nếu cần)
    input  wire        tx_en,        // Có gửi data không
    input  wire        rx_en,        // Có nhận data không
    input  wire [9:0]  rx_len,       // Số byte cần nhận
    input  wire [1:0]  spi_mode,     // 0: Standard, 1: Dual, 2: Quad
    input  wire [3:0]  dummy_cycles, // Số dummy cycles
    input  wire [7:0]  mode_byte,    // Mode byte (for dual/quad commands)
    input  wire        mode_byte_en, // Enable mode byte after address

    output reg  [7:0]  rx_data,      // Dữ liệu nhận được
    output reg         rx_valid,     // Dữ liệu nhận hợp lệ
    output reg         busy,         // Đang truyền
    output reg         done,         // Hoàn thành transaction

    // SPI interface
    output reg         spi_csb,      // Chip select (active low)
    output reg         spi_clk,      // SPI clock
    inout  wire        spi_io0,      // MOSI / IO0
    inout  wire        spi_io1,      // MISO / IO1
    inout  wire        spi_io2,      // IO2
    inout  wire        spi_io3       // IO3
);

    // IO control
    reg io0_oe, io1_oe, io2_oe, io3_oe;
    reg io0_out, io1_out, io2_out, io3_out;

    assign spi_io0 = io0_oe ? io0_out : 1'bz;
    assign spi_io1 = io1_oe ? io1_out : 1'bz;
    assign spi_io2 = io2_oe ? io2_out : 1'bz;
    assign spi_io3 = io3_oe ? io3_out : 1'bz;

    // FSM States
    localparam [3:0]
        S_IDLE     = 4'd0,
        S_CMD      = 4'd1,
        S_ADDR     = 4'd2,
        S_DUMMY    = 4'd3,
        S_TX       = 4'd4,
        S_RX       = 4'd5,
        S_DONE     = 4'd6;

    reg [3:0]  state, next_state;
    reg [15:0] clk_cnt;
    reg        spi_clk_en;
    reg [3:0]  bit_cnt;
    reg [2:0]  byte_cnt;   // Cho address (3 bytes)
    reg [9:0]  data_cnt;   // Đếm số byte đã nhận/gửi
    reg [7:0]  shift_out;
    reg [7:0]  shift_in;

    // Latch inputs khi start
    reg [7:0]  cmd_reg;
    reg [23:0] addr_reg;
    reg        addr_en_reg;
    reg [7:0]  tx_data_reg;
    reg        tx_en_reg;
    reg        rx_en_reg;
    reg [9:0]  rx_len_reg;
    reg [1:0]  spi_mode_reg;
    reg [3:0]  dummy_reg;
    reg [7:0]  mode_byte_reg;
    reg        mode_byte_en_reg;

    // SPI Clock Generator
    reg spi_clk_rising, spi_clk_falling;

    always @(posedge sys_clk or negedge rst_n) begin
        if (!rst_n) begin
            clk_cnt         <= 0;
            spi_clk         <= 0;
            spi_clk_rising  <= 0;
            spi_clk_falling <= 0;
        end else if (spi_clk_en) begin
            spi_clk_rising  <= 0;
            spi_clk_falling <= 0;
            if (clk_cnt == CLK_DIV - 1) begin
                clk_cnt <= 0;
                spi_clk <= ~spi_clk;
                if (!spi_clk)
                    spi_clk_rising <= 1;
                else
                    spi_clk_falling <= 1;
            end else begin
                clk_cnt <= clk_cnt + 1;
            end
        end else begin
            clk_cnt         <= 0;
            spi_clk         <= 0;
            spi_clk_rising  <= 0;
            spi_clk_falling <= 0;
        end
    end

    // Bits per clock theo mode
    function [2:0] bits_per_clk;
        input [1:0] mode;
        case (mode)
            2'd0: bits_per_clk = 3'd1;  // Standard SPI
            2'd1: bits_per_clk = 3'd2;  // Dual SPI
            2'd2: bits_per_clk = 3'd4;  // Quad SPI
            default: bits_per_clk = 3'd1;
        endcase
    endfunction

    // Main FSM
    always @(posedge sys_clk or negedge rst_n) begin
        if (!rst_n) begin
            state        <= S_IDLE;
            spi_csb      <= 1;
            busy         <= 0;
            done         <= 0;
            rx_valid     <= 0;
            rx_data      <= 0;
            spi_clk_en   <= 0;
            bit_cnt      <= 0;
            byte_cnt     <= 0;
            data_cnt     <= 0;
            shift_out    <= 0;
            shift_in     <= 0;
            io0_oe       <= 0;
            io1_oe       <= 0;
            io2_oe       <= 0;
            io3_oe       <= 0;
            io0_out      <= 0;
            io1_out      <= 0;
            io2_out      <= 0;
            io3_out      <= 0;
            cmd_reg      <= 0;
            addr_reg     <= 0;
            addr_en_reg  <= 0;
            tx_data_reg  <= 0;
            tx_en_reg    <= 0;
            rx_en_reg    <= 0;
            rx_len_reg   <= 0;
            spi_mode_reg <= 0;
            dummy_reg    <= 0;
            mode_byte_reg    <= 0;
            mode_byte_en_reg <= 0;
        end else begin
            done     <= 0;
            rx_valid <= 0;
            case (state)
                S_IDLE: begin
                    spi_csb    <= 1;
                    spi_clk_en <= 0;
                    busy       <= 0;
                    io0_oe     <= 0;
                    io1_oe     <= 0;
                    io2_oe     <= 0;
                    io3_oe     <= 0;
                    if (start) begin
                        // Latch inputs
                        cmd_reg      <= cmd;
                        addr_reg     <= addr;
                        addr_en_reg  <= addr_en;
                        tx_data_reg  <= tx_data;
                        tx_en_reg    <= tx_en;
                        rx_en_reg    <= rx_en;
                        rx_len_reg   <= rx_len;
                        spi_mode_reg <= spi_mode;
                        dummy_reg    <= dummy_cycles;
                        mode_byte_reg    <= mode_byte;
                        mode_byte_en_reg <= mode_byte_en;
                        // Bắt đầu
                        spi_csb    <= 0;
                        busy       <= 1;
                        spi_clk_en <= 1;
                        bit_cnt    <= 1;     // Bit đầu tiên đã pre-load
                        byte_cnt   <= 0;
                        data_cnt   <= 0;
                        shift_out  <= {cmd[6:0], 1'b0}; // Pre-shifted
                        state      <= S_CMD;
                        // Command luôn gửi bằng standard SPI
                        // SPI Mode 0: data phải ổn định TRƯỚC rising edge đầu tiên
                        io0_oe     <= 1;
                        io0_out    <= cmd[7]; // Pre-load bit đầu tiên
                        io1_oe     <= 0;
                        io2_oe     <= 0;
                        io3_oe     <= 0;
                    end
                end
                S_CMD: begin
                    if (spi_clk_falling) begin
                        io0_out   <= shift_out[7];
                        shift_out <= {shift_out[6:0], 1'b0};
                        bit_cnt   <= bit_cnt + 1;
                    end
                    // Chờ rising edge cuối cùng để flash latch bit cuối
                    if (spi_clk_rising && bit_cnt == 8) begin
                        if (addr_en_reg) begin
                            shift_out <= addr_reg[23:16];  // Full byte, không pre-shift
                            bit_cnt   <= 0;  // Bắt đầu từ 0, output tại falling
                            byte_cnt  <= 0;
                            state     <= S_ADDR;
                            // Address mode phụ thuộc spi_mode
                            case (spi_mode_reg)
                                2'd0: begin // Standard
                                    io0_oe <= 1; io1_oe <= 0;
                                    io2_oe <= 0; io3_oe <= 0;
                                end
                                2'd1: begin // Dual
                                    io0_oe <= 1; io1_oe <= 1;
                                    io2_oe <= 0; io3_oe <= 0;
                                end
                                2'd2: begin // Quad
                                    io0_oe <= 1; io1_oe <= 1;
                                    io2_oe <= 1; io3_oe <= 1;
                                end
                            endcase
                        end else if (tx_en_reg) begin
                            shift_out <= tx_data_reg;
                            bit_cnt   <= 0;
                            state     <= S_TX;
                        end else if (rx_en_reg) begin
                            if (dummy_reg > 0) begin
                                bit_cnt <= 0;
                                state   <= S_DUMMY;
                            end else begin
                                // Chuyển trực tiếp sang S_RX
                                case (spi_mode_reg)
                                    2'd0: begin
                                        io0_oe  <= 1;
                                        io0_out <= 0;
                                        io1_oe  <= 0;
                                        io2_oe  <= 0;
                                        io3_oe  <= 0;
                                    end
                                    default: begin
                                        io0_oe <= 0;
                                        io1_oe <= 0;
                                        io2_oe <= 0;
                                        io3_oe <= 0;
                                    end
                                endcase
                                bit_cnt  <= 0;
                                shift_in <= 0;
                                state    <= S_RX;
                            end
                        end else begin
                            state <= S_DONE;
                        end
                    end
                end
                // Gửi 3-byte address  
                // Cũng cần đợi rising edge cuối để flash latch bit cuối
                S_ADDR: begin
                    if (spi_clk_falling) begin
                        case (spi_mode_reg)
                            2'd0: begin // Standard SPI - 1 bit/clk
                                io0_out   <= shift_out[7];
                                shift_out <= {shift_out[6:0], 1'b0};
                                bit_cnt   <= bit_cnt + 1;
                            end
                            2'd1: begin // Dual SPI - 2 bits/clk
                                io0_out   <= shift_out[6];
                                io1_out   <= shift_out[7];
                                shift_out <= {shift_out[5:0], 2'b0};
                                bit_cnt   <= bit_cnt + 2;
                            end
                            2'd2: begin // Quad SPI - 4 bits/clk
                                io0_out   <= shift_out[4];
                                io1_out   <= shift_out[5];
                                io2_out   <= shift_out[6];
                                io3_out   <= shift_out[7];
                                shift_out <= {shift_out[3:0], 4'b0};
                                bit_cnt   <= bit_cnt + 4;
                            end
                        endcase
                    end
                    
                    // Chờ rising edge sau khi đã output đủ 8 bits
                    if (spi_clk_rising && bit_cnt >= 8) begin
                        byte_cnt <= byte_cnt + 1;
                        case (byte_cnt)
                            0: begin
                                shift_out <= addr_reg[15:8];
                                bit_cnt   <= 0;
                            end
                            1: begin
                                shift_out <= addr_reg[7:0];
                                bit_cnt   <= 0;
                            end
                            2: begin
                                if (mode_byte_en_reg) begin
                                    // Send mode byte in current spi_mode
                                    shift_out <= mode_byte_reg;
                                    bit_cnt   <= 0;
                                end else begin
                                    // Address done, no mode byte
                                    if (tx_en_reg) begin
                                        shift_out <= tx_data_reg;
                                        bit_cnt   <= 0;
                                        state     <= S_TX;
                                    end else if (dummy_reg > 0) begin
                                        bit_cnt <= 0;
                                        state   <= S_DUMMY;
                                    end else if (rx_en_reg) begin
                                        case (spi_mode_reg)
                                            2'd0: begin
                                                io0_oe  <= 1;
                                                io0_out <= 0;
                                                io1_oe  <= 0;
                                                io2_oe  <= 0;
                                                io3_oe  <= 0;
                                            end
                                            default: begin
                                                io0_oe <= 0;
                                                io1_oe <= 0;
                                                io2_oe <= 0;
                                                io3_oe <= 0;
                                            end
                                        endcase
                                        bit_cnt  <= 0;
                                        shift_in <= 0;
                                        state    <= S_RX;
                                    end else begin
                                        state <= S_DONE;
                                    end
                                end
                            end
                            3: begin // Mode byte done
                                if (tx_en_reg) begin
                                    shift_out <= tx_data_reg;
                                    bit_cnt   <= 0;
                                    state     <= S_TX;
                                end else if (dummy_reg > 0) begin
                                    bit_cnt <= 0;
                                    state   <= S_DUMMY;
                                end else if (rx_en_reg) begin
                                    case (spi_mode_reg)
                                        2'd0: begin
                                            io0_oe  <= 1;
                                            io0_out <= 0;
                                            io1_oe  <= 0;
                                            io2_oe  <= 0;
                                            io3_oe  <= 0;
                                        end
                                        default: begin
                                            io0_oe <= 0;
                                            io1_oe <= 0;
                                            io2_oe <= 0;
                                            io3_oe <= 0;
                                        end
                                    endcase
                                    bit_cnt  <= 0;
                                    shift_in <= 0;
                                    state    <= S_RX;
                                end else begin
                                    state <= S_DONE;
                                end
                            end
                        endcase
                    end
                end
                
                S_DUMMY: begin
                    // Release IOs at the first falling edge of dummy phase
                    if (spi_clk_falling) begin
                        io0_oe  <= 0;
                        io1_oe  <= 0;
                        io2_oe  <= 0;
                        io3_oe  <= 0;
                    end
                    // Count dummy cycles at RISING edges (aligned with flash)
                    // Flash decrements dummycount at posedge clk, so master must
                    // count rising edges to stay synchronized
                    if (spi_clk_rising) begin
                        bit_cnt <= bit_cnt + 1;
                        if (bit_cnt + 1 >= dummy_reg) begin
                            bit_cnt <= 0;
                            if (rx_en_reg) begin
                                // Set up IO directions for RX
                                case (spi_mode_reg)
                                    2'd0: begin
                                        io0_oe  <= 1;   // Drive MOSI=0
                                        io0_out <= 0;
                                        io1_oe  <= 0;   // MISO input
                                        io2_oe  <= 0;
                                        io3_oe  <= 0;
                                    end
                                    default: begin
                                        io0_oe <= 0;
                                        io1_oe <= 0;
                                        io2_oe <= 0;
                                        io3_oe <= 0;
                                    end
                                endcase
                                shift_in <= 0;
                                state <= S_RX;
                            end else
                                state <= S_DONE;
                        end
                    end
                end
                // Gửi dữ liệu (TX)
                S_TX: begin
                    if (spi_clk_falling) begin
                        case (spi_mode_reg)
                            2'd0: begin
                                io0_out   <= shift_out[7];
                                shift_out <= {shift_out[6:0], 1'b0};
                                bit_cnt   <= bit_cnt + 1;
                            end
                            2'd1: begin
                                io0_out   <= shift_out[6];
                                io1_out   <= shift_out[7];
                                shift_out <= {shift_out[5:0], 2'b0};
                                bit_cnt   <= bit_cnt + 2;
                            end
                            2'd2: begin
                                io0_out   <= shift_out[4];
                                io1_out   <= shift_out[5];
                                io2_out   <= shift_out[6];
                                io3_out   <= shift_out[7];
                                shift_out <= {shift_out[3:0], 4'b0};
                                bit_cnt   <= bit_cnt + 4;
                            end
                        endcase
                    end
                    // Chờ rising edge cuối để flash latch bit cuối
                    if (spi_clk_rising && bit_cnt >= 8) begin
                        bit_cnt <= 0;
                        state   <= S_DONE;
                    end
                end
                S_RX: begin
                    if (spi_clk_rising) begin   
                        case (spi_mode_reg)
                            2'd0: begin // Standard - đọc MISO (io1)
                                shift_in <= {shift_in[6:0], spi_io1};
                                bit_cnt  <= bit_cnt + 1;
                            end
                            2'd1: begin // Dual
                                shift_in <= {shift_in[5:0], spi_io1, spi_io0};
                                bit_cnt  <= bit_cnt + 2;
                            end
                            2'd2: begin // Quad
                                shift_in <= {shift_in[3:0], spi_io3, spi_io2, spi_io1, spi_io0};
                                bit_cnt  <= bit_cnt + 4;
                            end
                        endcase
                        if (bit_cnt + bits_per_clk(spi_mode_reg) >= 8) begin
                            bit_cnt  <= 0;
                            data_cnt <= data_cnt + 1;
                            rx_data  <= (spi_mode_reg == 0) ?
                                        {shift_in[6:0], spi_io1} :
                                        (spi_mode_reg == 1) ?
                                        {shift_in[5:0], spi_io1, spi_io0} :
                                        {shift_in[3:0], spi_io3, spi_io2, spi_io1, spi_io0};
                            rx_valid <= 1;
                            if (data_cnt + 1 >= rx_len_reg) begin
                                state <= S_DONE;
                            end
                        end
                    end
                end
                S_DONE: begin
                    spi_csb    <= 1;
                    spi_clk_en <= 0;
                    done       <= 1;
                    busy       <= 0;
                    io0_oe     <= 0;
                    io1_oe     <= 0;
                    io2_oe     <= 0;
                    io3_oe     <= 0;
                    state      <= S_IDLE;
                end
            endcase
        end
    end

endmodule