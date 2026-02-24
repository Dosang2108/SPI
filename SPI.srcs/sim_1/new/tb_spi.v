
`timescale 1ns / 1ps

module tb_spi;
    parameter SYS_CLK_PERIOD = 20;  // 50 MHz system clock
    reg         sys_clk;
    reg         rst_n;

    // SPI master control
    reg         start;
    reg  [7:0]  cmd;
    reg  [23:0] addr;
    reg         addr_en;
    reg  [7:0]  tx_data;
    reg         tx_en;
    reg         rx_en;
    reg  [9:0]  rx_len;
    reg  [1:0]  spi_mode;
    reg  [3:0]  dummy_cycles;
    reg  [7:0]  mode_byte;
    reg         mode_byte_en;

    wire [7:0]  rx_data;
    wire        rx_valid;
    wire        busy;
    wire        done;

    // SPI bus
    wire        spi_csb;
    wire        spi_clk;
    wire        spi_io0;
    wire        spi_io1;
    wire        spi_io2;
    wire        spi_io3;

    // Lưu dữ liệu nhận
    reg [7:0]   rx_buffer [0:255];
    integer     rx_idx;
    // Clock generation
    initial sys_clk = 0;
    always #(SYS_CLK_PERIOD/2) sys_clk = ~sys_clk;
    // DUT: SPI Master
    spi_master #(
        .CLK_DIV(2)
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
        .spi_csb      (spi_csb),
        .spi_clk      (spi_clk),
        .spi_io0      (spi_io0),
        .spi_io1      (spi_io1),
        .spi_io2      (spi_io2),
        .spi_io3      (spi_io3)
    );
    // DUT: SPI Flash Slave
    spiflash u_flash (
        .csb (spi_csb),
        .clk (spi_clk),
        .io0 (spi_io0),
        .io1 (spi_io1),
        .io2 (spi_io2),
        .io3 (spi_io3)
    );
    // Capture RX data
    always @(posedge sys_clk) begin
        if (rx_valid) begin
            rx_buffer[rx_idx] <= rx_data;
            $display("[%0t] RX[%0d] = 0x%02h", $time, rx_idx, rx_data);
            rx_idx <= rx_idx + 1;
        end
    end

    // Reset hệ thống
    task reset;
        begin
            rst_n  = 0;
            start  = 0;
            cmd    = 0;
            addr   = 0;
            addr_en = 0;
            tx_data = 0;
            tx_en  = 0;
            rx_en  = 0;
            rx_len = 0;
            spi_mode = 0;
            dummy_cycles = 0;
            mode_byte = 0;
            mode_byte_en = 0;
            rx_idx = 0;
            #(SYS_CLK_PERIOD * 10);
            rst_n  = 1;
            #(SYS_CLK_PERIOD * 5);
        end
    endtask
    task wait_done;
        begin
            @(posedge done);
            @(posedge sys_clk);
            #1;
        end
    endtask
    task send_cmd_only;
        input [7:0] c;
        begin
            $display("\n[%0t] === Sending command: 0x%02h ===", $time, c);
            @(posedge sys_clk);
            cmd          = c;
            addr_en      = 0;
            tx_en        = 0;
            rx_en        = 0;
            spi_mode     = 0;
            dummy_cycles = 0;
            mode_byte_en = 0;
            start        = 1;
            @(posedge sys_clk);
            start = 0;
            wait_done;
            $display("[%0t] === Command 0x%02h done ===", $time, c);
        end
    endtask
    task spi_read;
        input [23:0] a;
        input [9:0]  len;
        begin
            $display("\n[%0t] === SPI Read: addr=0x%06h, len=%0d ===", $time, a, len);
            rx_idx = 0;
            @(posedge sys_clk);
            cmd          = 8'h03;
            addr         = a;
            addr_en      = 1;
            tx_en        = 0;
            rx_en        = 1;
            rx_len       = len;
            spi_mode     = 2'd0;  // Standard SPI
            dummy_cycles = 0;
            mode_byte_en = 0;
            start        = 1;
            @(posedge sys_clk);
            start = 0;
            wait_done;
            $display("[%0t] === SPI Read done ===", $time);
        end
    endtask
    task dspi_read;
        input [23:0] a;
        input [9:0]  len;
        begin
            $display("\n[%0t] === Dual SPI Read: addr=0x%06h, len=%0d ===", $time, a, len);
            rx_idx = 0;
            @(posedge sys_clk);
            cmd          = 8'hBB;
            addr         = a;
            addr_en      = 1;
            tx_en        = 0;
            rx_en        = 1;
            rx_len       = len;
            spi_mode     = 2'd1;  // Dual SPI
            dummy_cycles = 8;     // 8 dummy cycles theo slave
            mode_byte    = 8'h00; // Mode byte (non-XIP)
            mode_byte_en = 1;
            start        = 1;
            @(posedge sys_clk);
            start = 0;
            wait_done;
            $display("[%0t] === Dual SPI Read done ===", $time);
        end
    endtask
    task qspi_read;
        input [23:0] a;
        input [9:0]  len;
        begin
            $display("\n[%0t] === Quad SPI Read: addr=0x%06h, len=%0d ===", $time, a, len);
            rx_idx = 0;
            @(posedge sys_clk);
            cmd          = 8'hEB;
            addr         = a;
            addr_en      = 1;
            tx_en        = 0;
            rx_en        = 1;
            rx_len       = len;
            spi_mode     = 2'd2;  // Quad SPI
            dummy_cycles = 8;     // 8 dummy cycles theo slave
            mode_byte    = 8'h00; // Mode byte (non-XIP)
            mode_byte_en = 1;
            start        = 1;
            @(posedge sys_clk);
            start = 0;
            wait_done;
            $display("[%0t] === Quad SPI Read done ===", $time);
        end
    endtask
    integer i;

    initial begin
        $dumpfile("tb_spi.vcd");
        $dumpvars(0, tb_spi);
        $display("========================================");
        $display("  SPI Master - Flash Testbench");
        $display("========================================");
        $display("\n>>> Initializing Flash Memory with Test Data <<<");
        for (i = 0; i < 256; i = i + 1) begin
            u_flash.memory[i] = i[7:0];  // Pattern: 0x00, 0x01, 0x02, ...
        end
        for (i = 256; i < 512; i = i + 1) begin
            u_flash.memory[i] = ~i[7:0]; // Inverted pattern
        end
        $display("Flash memory initialized: 0x000-0x0FF = 0x00-0xFF");
        $display("                          0x100-0x1FF = inverted pattern");
        reset;

        $display("\n>>> TEST 1: Power Up Flash <<<");
        send_cmd_only(8'hAB);
        #(SYS_CLK_PERIOD * 10);

        $display("\n>>> TEST 2: Standard SPI Read - 16 bytes from 0x000000 <<<");
        spi_read(24'h000000, 10'd16);
        #(SYS_CLK_PERIOD * 10);
        $display("\n--- Standard SPI Read Results ---");
        for (i = 0; i < 16; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[i],
                (rx_buffer[i] == u_flash.memory[i]) ? "OK" : "FAIL");

        $display("\n>>> TEST 3: Standard SPI Read - 8 bytes from 0x000100 <<<");
        spi_read(24'h000100, 10'd8);
        #(SYS_CLK_PERIOD * 10);

        $display("\n--- Read from 0x100 Results ---");
        for (i = 0; i < 8; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[24'h100 + i],
                (rx_buffer[i] == u_flash.memory[24'h100 + i]) ? "OK" : "FAIL");

         $display("\n>>> TEST 4: Power Down then Power Up <<<");
        send_cmd_only(8'hB9);  // Power down
        #(SYS_CLK_PERIOD * 10);
        send_cmd_only(8'hAB);  // Power up
        #(SYS_CLK_PERIOD * 10);

        //--- Test 5: Đọc lại để xác nhận ---
        $display("\n>>> TEST 5: Read after Power cycle - 4 bytes from 0x000000 <<<");
        spi_read(24'h000000, 10'd4);
        #(SYS_CLK_PERIOD * 10);

        $display("\n--- Verify after power cycle ---");
        for (i = 0; i < 4; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[i],
                (rx_buffer[i] == u_flash.memory[i]) ? "OK" : "FAIL");

        //--- Test 6: Dual SPI Read (io0 + io1) ---
        $display("\n>>> TEST 6: Dual SPI Read - 16 bytes from 0x000000 <<<");
        dspi_read(24'h000000, 10'd16);
        #(SYS_CLK_PERIOD * 10);
        $display("\n--- Dual SPI Read Results ---");
        for (i = 0; i < 16; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[i],
                (rx_buffer[i] == u_flash.memory[i]) ? "OK" : "FAIL");

        //--- Test 7: Quad SPI Read (io0 + io1 + io2 + io3) ---
        $display("\n>>> TEST 7: Quad SPI Read - 16 bytes from 0x000000 <<<");
        qspi_read(24'h000000, 10'd16);
        #(SYS_CLK_PERIOD * 10);
        $display("\n--- Quad SPI Read Results ---");
        for (i = 0; i < 16; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[i],
                (rx_buffer[i] == u_flash.memory[i]) ? "OK" : "FAIL");

        //--- Test 8: Dual SPI Read from 0x100 ---
        $display("\n>>> TEST 8: Dual SPI Read - 8 bytes from 0x000100 <<<");
        dspi_read(24'h000100, 10'd8);
        #(SYS_CLK_PERIOD * 10);
        $display("\n--- Dual Read from 0x100 Results ---");
        for (i = 0; i < 8; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[24'h100 + i],
                (rx_buffer[i] == u_flash.memory[24'h100 + i]) ? "OK" : "FAIL");

        //--- Test 9: Quad SPI Read from 0x100 ---
        $display("\n>>> TEST 9: Quad SPI Read - 8 bytes from 0x000100 <<<");
        qspi_read(24'h000100, 10'd8);
        #(SYS_CLK_PERIOD * 10);
        $display("\n--- Quad Read from 0x100 Results ---");
        for (i = 0; i < 8; i = i + 1)
            $display("  [%02d] 0x%02h  (expected: 0x%02h) %s",
                i, rx_buffer[i], u_flash.memory[24'h100 + i],
                (rx_buffer[i] == u_flash.memory[24'h100 + i]) ? "OK" : "FAIL");

        //--- Kết thúc ---
        #(SYS_CLK_PERIOD * 20);
        $display("\n========================================");
        $display("  Simulation Complete");
        $display("========================================");
        $finish;
    end

    // Timeout watchdog
    initial begin
        #(SYS_CLK_PERIOD * 100000);
        $display("ERROR: Simulation timeout!");
        $finish;
    end

endmodule
