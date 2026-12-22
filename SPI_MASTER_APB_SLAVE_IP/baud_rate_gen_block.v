module Baudrate_generator (
  input           PCLK,
  input           PRESET_n,
  input  [1:0]    spi_mode,      // 00=RUN 01=WAIT 10=STOP
  input           spiswai,       // 1=halt clock in WAIT mode
  input  [2:0]    sppr,          // baud prescaler
  input  [2:0]    spr,           // baud rate select
  input           cpol,          // clock polarity (idle level)
  input           cphase,          // clock phase
  input           ss,            // slave select active-low
  output reg      sclk,          // SPI clock output
  output reg	  miso_receive_sclk_o,
  output reg	  mosi_send_sclk0_o,
  output reg	  mosi_send_sclk_o,
  output reg      miso_receive_sclk0_o,  // receive strobe
  output [11:0]   BaudRateDivisor
);

  reg [11:0] count;
  wire        presclk;

  // ── BaudRate logic ──────────────────────────────────────────
assign presclk = (cpol)? 1'b1: 1'b0;
//logic for the baud divisor 

assign BaudRateDivisor = ((sppr+2) * (2**(spr+1)));
//logic for the sclk

always @(posedge PCLK or negedge PRESET_n)
  begin
    if(!PRESET_n)
      begin
        count <= 12'b0;
        sclk <= presclk;
      end
    else if(spi_mode == 2'b00 || (spi_mode == 2'b01 && spiswai == 1'b0) && !ss)
      begin
        if(count == (BaudRateDivisor/2 - 1'b1))
          begin
            count <= 12'd0;
            sclk <= ~sclk;
          end
        else
          begin
            count <= count + 1'b1;
            sclk <= sclk;
          end
      end
     else
          begin
            count <= 12'd0;
            sclk <= presclk;
          end
  end
//logic for the miso receive negedge and miso recieve posedeg

always @(posedge PCLK or negedge PRESET_n)
  begin
    if(!PRESET_n)
      begin
        miso_receive_sclk0_o <= 1'b0;
        miso_receive_sclk_o <= 1'b0;
      end
    else if ((!cpol && cphase) ||(cpol && !cphase))
      begin
        if(sclk)
          begin
            if(count == (BaudRateDivisor/2 - 1'b1))
              miso_receive_sclk0_o <= 1'b1;
            else 
              miso_receive_sclk0_o <= 1'b0;
          end
        else 
          miso_receive_sclk0_o <= 1'b0;
      end
    else if( (!cpol && !cphase) || (cpol && cphase))
      begin
        if(!sclk)
          begin
            if(count == ((BaudRateDivisor/2) - 1'b1))
              miso_receive_sclk_o <= 1'b1;
            else
              miso_receive_sclk_o <= 1'b0;
          end
        else
          miso_receive_sclk_o <= 1'b0;
      end
  end


// send flah 
always @(posedge PCLK or negedge PRESET_n)
  begin
    if(!PRESET_n)
      begin
        mosi_send_sclk0_o <= 1'b0;
        mosi_send_sclk_o <= 1'b0;
      end
    else if ((!cpol && cphase) ||(cpol && !cphase))
      begin
        if(sclk)
          begin
            if(count == (BaudRateDivisor/2 - 2'b10))
              mosi_send_sclk0_o <= 1'b1;
            else 
              mosi_send_sclk0_o <= 1'b0;
          end
        else 
          mosi_send_sclk0_o <= 1'b0;
      end
    else if( (!cpol && !cphase) || (cpol && cphase))
      begin
        if(!sclk)
          begin
            if(count == ((BaudRateDivisor/2) - 2'b10))
              mosi_send_sclk_o <= 1'b1;
            else
              mosi_send_sclk_o <= 1'b0;
          end
        else
          mosi_send_sclk_o <= 1'b0;
        


      end
  end
endmodule

//=======================================================Testbench=======================


`timescale 1ns/1ps

module tb_Baudrate_generator;

    // 1. Signals
    reg         PCLK;
    reg         PRESET_n;
    reg  [1:0]  spi_mode;
    reg         spiswai;
    reg  [2:0]  sppr, spr;
    reg         cpol, cphase, ss;

    wire        sclk;
    wire        miso_receive_sclk_o, miso_receive_sclk0_o;
    wire        mosi_send_sclk_o, mosi_send_sclk0_o;
    wire [11:0] BaudRateDivisor;

    // 2. DUT Instantiation
    Baudrate_generator uut (
	          PCLK,
             PRESET_n,   spi_mode,      // 00=RUN 01=WAIT 10=STOP
  spiswai,       // 1=halt clock in WAIT mode
  sppr,          // baud prescaler
  spr,           // baud rate select
  cpol,          // clock polarity (idle level)
  cphase,          // clock phase
  ss,            // slave select active-low
  sclk,          // SPI clock output
  miso_receive_sclk_o,
  mosi_send_sclk0_o,
  mosi_send_sclk_o,
    miso_receive_sclk0_o,  // receive strobe
    BaudRateDivisor
	 ); // Using .* for brevity if port names match

    // 3. Clock Generation (50MHz)
    initial begin
        PCLK = 0;
        forever #10 PCLK = ~PCLK;
    end

    // 4. Test Tasks
    task async_reset();
        begin
            PRESET_n = 0;
            #40 PRESET_n = 1;
            $display("Reset de-asserted at %t", $time);
        end
    endtask

    task configure_spi(input [2:0] p_sppr, input [2:0] p_spr, input p_cpol, input p_cphase);
        begin
            @(negedge PCLK);
            sppr = p_sppr;
            spr = p_spr;
            cpol = p_cpol;
            cphase = p_cphase;
            spi_mode = 2'b00; // RUN
            ss = 0;           // Select Slave
        end
    endtask

    // 5. Main Stimulus
    initial begin
      $dumpfile("baudrategeneratro.vcd");
      $dumpvars(0, tb_Baudrate_generator);
      
        // Initialize signals
        {spi_mode, spiswai, sppr, spr, cpol, cphase, ss} = 0;
        
        async_reset();

        // Test Case 1: Mode 0 (CPOL=0, CPHA=0)
        $display("Testing SPI Mode 0...");
        configure_spi(3'd0, 3'd0, 0, 0);
        #500;

        // Test Case 2: Mode 3 (CPOL=1, CPHA=1)
        $display("Testing SPI Mode 3...");
        configure_spi(3'd1, 3'd1, 1, 1);
        #1000;
      	
      configure_spi( 3'd0, 3'd1, 0, 1);
      #1000;

        $display("Testbench finished.");
        $finish;
    end

endmodule



