module Slave_control_select (
  input         PCLK,
  input         PRESET_n,
  input         mstr_i,
  input         spiswai_i,
  input  [1:0]  spi_mode_i,
  input         send_data_i,
  input  [11:0] BaudRateDivisor_i,
  output reg    receive_data_o,
  output reg    ss_o,
  output reg    tip_o
);

  reg  [15:0] count;
  reg         rcv;
  wire [15:0] target;

  assign target = BaudRateDivisor_i << 3;  // BaudDiv * 8

  wire active = mstr_i &&
                ((spi_mode_i == 2'b00) || (spi_mode_i == 2'b01)) &&
                (spiswai_i == 1'b0);

  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
      ss_o           <= 1'b1;
      count          <= 16'hFFFF;
      receive_data_o <= 1'b0;
      tip_o          <= 1'b0;
      rcv            <= 1'b0;
    end
    else if (active) begin
      receive_data_o <= rcv;
      if (send_data_i && count == 16'hFFFF) begin
        ss_o  <= 1'b0;
        count <= 16'b0;
        rcv   <= 1'b0;
        tip_o <= 1'b1;
      end
      else if (tip_o && count < (target - 1'b1)) begin
        ss_o  <= 1'b0;
        count <= count + 1'b1;
        rcv   <= 1'b0;
        tip_o <= 1'b1;
      end
      else if (tip_o && (count == (target - 1'b1))) begin
        ss_o  <= 1'b1;
        count <= 16'hFFFF;
        rcv   <= 1'b1;
        tip_o <= 1'b0;
      end
    end
    else begin
      rcv <= 1'b0;
    end
  end

endmodule




//======================TestBench=======================


`timescale 1ns/1ps
module Slave_control_select_tb;

  reg         PCLK, PRESET_n;
  reg         mstr_i, spiswai_i;
  reg  [1:0]  spi_mode_i;
  reg         send_data_i;
  reg  [11:0] BaudRateDivisor_i;

  wire        receive_data_o;
  wire        ss_o;
  wire        tip_o;

  Slave_control_select dut (
    .PCLK             (PCLK),
    .PRESET_n         (PRESET_n),
    .mstr_i           (mstr_i),
    .spiswai_i        (spiswai_i),
    .spi_mode_i       (spi_mode_i),
    .send_data_i      (send_data_i),
    .BaudRateDivisor_i(BaudRateDivisor_i),
    .receive_data_o   (receive_data_o),
    .ss_o             (ss_o),
    .tip_o            (tip_o)
  );

  initial begin
    PCLK = 1'b0;
    forever #5 PCLK = ~PCLK;
  end
  
  task reset;
    begin
      @(negedge PCLK)
      PRESET_n = 1'b0;
      @(negedge PCLK)
      PRESET_n = 1'b1;
    end
  endtask
  
  task initialize;
    begin
      mstr_i  = 1'b0;
      spiswai_i = 1'b0;
      spi_mode_i = 2'b00;
      send_data_i = 1'b0;
      BaudRateDivisor_i = 12'b0;
    end
  endtask
  
  task stimulus;
    begin
      @(negedge PCLK)
      mstr_i = 1'b1;
      spiswai_i = 1'b0;
      spi_mode_i = 2'b01;
      send_data_i = 1'b1;
      @(negedge PCLK)
      send_data_i =  1'b0;
    end
  endtask
  
  initial begin
    $dumpfile("slave_ctrl_tb.vcd");
    $dumpvars(0, Slave_control_select_tb);
    initialize;
    reset;
    stimulus;
    BaudRateDivisor_i = 12'd4;
  end
  
  initial 
    begin
    #1000 $finish();
  end
  
endmodule 

