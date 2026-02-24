module spi_top #(
    parameter CLK_DIV    = 4,
    parameter DATA_WIDTH = 8
)(
    input  wire        sys_clk,
    input  wire        rst_n,

    // Control interface
    input  wire        start,
    input  wire [7:0]  cmd,
    input  wire [23:0] addr,
    input  wire        addr_en,
    input  wire [7:0]  tx_data,
    input  wire        tx_en,
    input  wire        rx_en,
    input  wire [9:0]  rx_len,
    input  wire [1:0]  spi_mode,
    input  wire [3:0]  dummy_cycles,
    input  wire [7:0]  mode_byte,
    input  wire        mode_byte_en,

    output wire [7:0]  rx_data,
    output wire        rx_valid,
    output wire        busy,
    output wire        done,

    // External SPI pins
    output wire        spi_csb,
    output wire        spi_clk_o,
    inout  wire        spi_io0,
    inout  wire        spi_io1,
    inout  wire        spi_io2,
    inout  wire        spi_io3
);

    // Internal SPI bus wires
    wire        w_spi_csb;
    wire        w_spi_clk;
    wire        w_spi_io0;
    wire        w_spi_io1;
    wire        w_spi_io2;
    wire        w_spi_io3;

    assign spi_csb   = w_spi_csb;
    assign spi_clk_o = w_spi_clk;
    assign spi_io0   = w_spi_io0;
    assign spi_io1   = w_spi_io1;
    assign spi_io2   = w_spi_io2;
    assign spi_io3   = w_spi_io3;

    // SPI Master
    spi_master #(
        .CLK_DIV    (CLK_DIV),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_master (
        .sys_clk      (sys_clk),
        .rst_n        (rst_n),
        .start        (start),
        .cmd          (cmd),
        .addr         (addr),
        .addr_en      (addr_en),
        .tx_data      (tx_data),
        .tx_en        (tx_en),
        .rx_en        (rx_en),
        .rx_len       (rx_len),
        .spi_mode     (spi_mode),
        .dummy_cycles (dummy_cycles),
        .mode_byte    (mode_byte),
        .mode_byte_en (mode_byte_en),
        .rx_data      (rx_data),
        .rx_valid     (rx_valid),
        .busy         (busy),
        .done         (done),
        .spi_csb      (w_spi_csb),
        .spi_clk      (w_spi_clk),
        .spi_io0      (w_spi_io0),
        .spi_io1      (w_spi_io1),
        .spi_io2      (w_spi_io2),
        .spi_io3      (w_spi_io3)
    );

    // SPI Flash
    spiflash u_flash (
        .csb (w_spi_csb),
        .clk (w_spi_clk),
        .io0 (w_spi_io0),
        .io1 (w_spi_io1),
        .io2 (w_spi_io2),
        .io3 (w_spi_io3)
    );

endmodule
