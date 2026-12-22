module spi_top (
    // APB Bus Signals
    input  wire        PCLK,
    input  wire        PRESET_n,
    input  wire [2:0]  PADDR,
    input  wire        PSEL,
    input  wire        PENABLE,
    input  wire        PWRITE,
    input  wire [7:0]  PWDATA,
    output wire [7:0]  PRDATA,
    output wire        PREADY,
    output wire        PSLVERR,

    // SPI Interface Signals
    input  wire        miso,
    output wire        ss,
    output wire        sclk,
    output wire        mosi,
    output wire        spi_interrupt_request
);

    // --- Internal Interconnect Wires ---
    wire        mstr, cpol, cpha, lsbfe, spiswai;
    wire [2:0]  sppr, spr;
    wire [7:0]  mosi_data_bus, miso_data_bus;
    wire        send_trigger, receive_ready, tip_flag, spi_mode_en;
    wire        sclk_out_internal;

    // 1. APB Slave Interface Block
    apb_slave_interface apb_inst (
        .PCLK(PCLK), .PRESET_n(PRESET_n), .PADDR_i(PADDR),
        .PWRITE_i(PWRITE), .PSEL_i(PSEL), .PENABLE_i(PENABLE),
.PWDATA_i(PWDATA),
        .ss_i(ss), .miso_data_i(miso_data_bus),
.receive_data_i(receive_ready), .tip_i(tip_flag),
        .PRDATA_o(PRDATA), .PREADY_o(PREADY), .PSLVERR_o(PSLVERR),
        .mstr_o(mstr), .cpol_o(cpol), .cpha_o(cpha), .lsbfe_o(lsbfe),
        .spiswai_o(spiswai), .sppr_o(sppr), .spr_o(spr),
        .spi_interrupt_request_o(spi_interrupt_request),
        .send_data_o(send_trigger), .mosi_data_o(mosi_data_bus),
        .spi_mode_o(spi_mode_en)
    );

    // 2. Baud Rate Generator Block
    baud_rate_generator baud_gen_inst (
        .PCLK(PCLK), .PRESET_n(PRESET_n),
        .sppr_i(sppr), .spr_i(spr),
        .spi_mode_i(spi_mode_en),
        .sclk_o(sclk_out_internal)
    );

    // 3. Shift Register Logic Block
    shift_register_logic shift_reg_inst (
        .PCLK(PCLK), .PRESET_n(PRESET_n), .sclk_i(sclk_out_internal),
        .mstr_i(mstr), .cpol_i(cpol), .cpha_i(cpha), .lsbfe_i(lsbfe),
        .send_trigger_i(send_trigger), .mosi_parallel_i(mosi_data_bus),
        .miso_serial_i(miso), .mosi_serial_o(mosi),
        .miso_parallel_o(miso_data_bus), .receive_ready_o(receive_ready),
        .tip_o(tip_flag), .ss_o(ss)
    );

    // 4. Connect SCLK to output
    assign sclk = sclk_out_internal;

endmodule


======================================= SPI TOP Testbench==============================


`timescale 1ns/1ps

module spi_top_tb();

    // -- Testbench Signals --
    reg        PCLK, PRESET_n;
    reg [2:0]  PADDR;
    reg        PSEL, PENABLE, PWRITE;
    reg [7:0]  PWDATA;
    reg        miso;

    wire       ss, sclk, mosi;
    wire [7:0] PRDATA;
    wire       PREADY, PSLVERR;
    wire       spi_interrupt_request;

    integer i;

    // -- DUT Instantiation --
    spi_top dut (
        .PCLK(PCLK), .PRESET_n(PRESET_n), .PADDR(PADDR),
        .PSEL(PSEL), .PENABLE(PENABLE), .PWRITE(PWRITE), .PWDATA(PWDATA),
        .miso(miso), .ss(ss), .sclk(sclk), .mosi(mosi),
        .PRDATA(PRDATA), .PREADY(PREADY), .PSLVERR(PSLVERR),
        .spi_interrupt_request(spi_interrupt_request)
    );

    // -- Clock Generation --
    initial begin
        PCLK = 1'b0;
        forever #5 PCLK = ~PCLK;
    end

    // -- Reset and Initialize Tasks --
    task reset_dut;
        begin
            PRESET_n = 1'b0;
            #20 PRESET_n = 1'b1;
        end
    endtask

    task initialize_signals;
        begin
            PADDR = 3'b0; PWRITE = 0; PSEL = 0; PENABLE = 0; PWDATA =
0; miso = 0;
        end
    endtask

    // -- APB Write Task --
    task apb_write(input [2:0] addr, input [7:0] data);
        begin
            @(negedge PCLK);
            PADDR = addr; PWRITE = 1; PSEL = 1; PENABLE = 0; PWDATA = data;
            @(negedge PCLK);
            PENABLE = 1;
            wait(PREADY);
            @(negedge PCLK);
            PSEL = 0; PENABLE = 0;
        end
    endtask

    // -- APB Read Task --
    task apb_read(input [2:0] addr);
        begin
            @(negedge PCLK);
            PADDR = addr; PWRITE = 0; PSEL = 1; PENABLE = 0;
            @(negedge PCLK);
            PENABLE = 1;
            wait(PREADY);
            @(negedge PCLK);
            $display("[%0t] READ Addr=0x%0h Data=0x%0h", $time, addr, PRDATA);
            PSEL = 0; PENABLE = 0;
        end
    endtask

    // -- MISO Drive Task (Slave Emulation) --
    task drive_miso_lsb(input [7:0] data);
        begin
            wait(~ss);
            for (i = 0; i <= 7; i = i + 1) begin
                @(negedge sclk);
                miso = data[i];
            end
        end
    endtask

    // -- Main Simulation Process --
    initial begin
        $dumpfile("spi_top_tb.vcd");
        $dumpvars(0, spi_top_tb);

        initialize_signals();
        reset_dut();

        // 1. Configure: MSTR=1, SPE=1, CPOL=0, CPHA=0 (LSB First)
        apb_write(3'b000, 8'b01011111); // CR1
        apb_write(3'b010, 8'b00000001); // Baud Rate

        // 2. Send Data and Emulate Slave
        fork
            apb_write(3'b101, 8'hAA); // Trigger transfer
            drive_miso_lsb(8'hFA);    // Slave sends 0xFA
        join

        // 3. Status Check and Data Readback
        #100;
        apb_read(3'b011); // Read Status
        apb_read(3'b101); // Read Received Data

        $display("--- Simulation Completed ---");
        #100 $finish;
    end

endmodule



