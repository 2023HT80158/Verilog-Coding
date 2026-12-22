module shift_reg (
  input            PCLK,
  input            PRESET_n,
  input            ss_i,
  input            send_data_i,
  input            receive_data_i,
  input            lsbfe_i,
  input            cpha_i,
  input            cpol_i,
  input            miso_receive_sclk_o,
  input            miso_receive_sclk0_o,
  input            mosi_send_sclk_o,
  input            mosi_send_sclk0_o,
  input      [7:0] data_mosi_i,
  input            miso_i,
  output reg       mosi_o,
  output     [7:0] data_miso_o
);

  reg [7:0] shift_reg;          // TX shift register
  reg [7:0] temp_reg;           // RX shift register
  reg [2:0] count;              // TX LSB first: 0->7
  reg [2:0] count1;             // TX MSB first: 7->0
  reg [2:0] count2;             // RX LSB first: 0->7
  reg [2:0] count3;             // RX MSB first: 7->0

  // RX parallel output
  assign data_miso_o = receive_data_i ? temp_reg : 8'h00;

  // Strobe select: cpol XOR cpha
  // cpol^cpha=1 -> negedge sclk strobes (sclk0)
  // cpol^cpha=0 -> posedge sclk strobes
  wire negedge_mode  = cpol_i ^ cpha_i;
  wire mosi_strobe   = negedge_mode ? mosi_send_sclk0_o    : mosi_send_sclk_o;
  wire miso_strobe   = negedge_mode ? miso_receive_sclk0_o : miso_receive_sclk_o;

  // ── TX shift register load ────────────────────────────────────
  // Load parallel data on send_data_i
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      shift_reg <= 8'h00;
    else if (send_data_i)
      shift_reg <= data_mosi_i;
  end

  // ── count: TX LSB first 0->7
  // mosi_send_sclk + count<=3'd7 -> MUX sel lsbfe
  // count increments each mosi_strobe when lsbfe=1
  // resets to 3'd0 when count==3'd7 or ss deasserted
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      count <= 3'd0;
    else if (!ss_i && mosi_strobe && lsbfe_i) begin
      if (count <= 3'd7)
        count <= count + 1'b1;
      else
        count <= 3'd0;
    end
    else if (ss_i)
      count <= 3'd0;
  end

  // ── count1: TX MSB first 7->0 
  // mosi_send_sclk + count1>=3'd0 -> MUX sel !lsbfe
  // count1 decrements each mosi_strobe when lsbfe=0
  // resets to 3'd7 when count1==3'd0 or ss deasserted
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      count1 <= 3'd7;
    else if (!ss_i && mosi_strobe && !lsbfe_i) begin
      if (count1 >= 3'd0)
        count1 <= count1 - 1'b1;
      else
        count1 <= 3'd7;
    end
    else if (ss_i)
      count1 <= 3'd7;
  end

  
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      mosi_o <= 1'b0;
    else if (!ss_i) begin
      if (lsbfe_i)
        mosi_o <= shift_reg[count];   // LSB first
      else
        mosi_o <= shift_reg[count1];  // MSB first
    end
    else
      mosi_o <= 1'b0;
  end

  // ── count2: RX LSB first 0->7
  // miso_receive_sclk0 + count2<=3'd7 -> lsbfe=1
  // resets to 3'd0 on ss deassert
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      count2 <= 3'd0;
    else if (!ss_i && miso_strobe && lsbfe_i) begin
      if (count2 <= 3'd7)
        count2 <= count2 + 1'b1;
      else
        count2 <= 3'd0;
    end
    else if (ss_i)
      count2 <= 3'd0;
  end

  // ── count3: RX MSB first 7->0 
  // miso_receive_sclk0 + count3>=3'd0 -> lsbfe=0
  // resets to 3'd7 on ss deassert
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      count3 <= 3'd7;
    else if (!ss_i && miso_strobe && !lsbfe_i) begin
      if (count3 >= 3'd0)
        count3 <= count3 - 1'b1;
      else
        count3 <= 3'd7;
    end
    else if (ss_i)
      count3 <= 3'd7;
  end

  // ── RX temp_reg
  // MUX1: lsbfe=1 -> temp[count2]=miso, lsbfe=0 -> temp[count3]=miso
  // MUX2: cpha^cpol gate (same as MOSI)
  // MUX3: ss=0 -> shift in, ss=1 -> 8'b0
  // D-FF: registered, PRESETn=0 -> temp=8'b0
  always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n)
      temp_reg <= 8'h00;
    else if (!ss_i && miso_strobe) begin
      if (lsbfe_i)
        temp_reg[count2] <= miso_i;   // LSB first
      else
        temp_reg[count3] <= miso_i;   // MSB first
    end
    else if (ss_i)
      temp_reg <= 8'h00;
  end

endmodule

//=================================TestBench===========================




`timescale 1ns / 1ps

module shift_reg_tb;

  reg        PCLK, PRESET_n, ss_i;
  reg        send_data_i, receive_data_i;
  reg        lsbfe_i, cpha_i, cpol_i;
  reg        miso_receive_sclk_o, miso_receive_sclk0_o;
  reg        mosi_send_sclk_o,    mosi_send_sclk0_o;
  reg  [7:0] data_mosi_i;
  reg        miso_i;

  wire       mosi_o;
  wire [7:0] data_miso_o;

  shift_reg dut (
    .PCLK                (PCLK),
    .PRESET_n            (PRESET_n),
    .ss_i                (ss_i),
    .send_data_i         (send_data_i),
    .receive_data_i      (receive_data_i),
    .lsbfe_i             (lsbfe_i),
    .cpha_i              (cpha_i),
    .cpol_i              (cpol_i),
    .miso_receive_sclk_o (miso_receive_sclk_o),
    .miso_receive_sclk0_o(miso_receive_sclk0_o),
    .mosi_send_sclk_o    (mosi_send_sclk_o),
    .mosi_send_sclk0_o   (mosi_send_sclk0_o),
    .data_mosi_i         (data_mosi_i),
    .miso_i              (miso_i),
    .mosi_o              (mosi_o),
    .data_miso_o         (data_miso_o)
  );

  initial PCLK = 0;
  always  #5 PCLK = ~PCLK;

  // ── Task: initialize ─────────────────────────────────────────
  task initialize;
    begin
      ss_i                 = 1'b1;
      send_data_i          = 1'b0;
      receive_data_i       = 1'b0;
      lsbfe_i              = 1'b0;
      cpha_i               = 1'b0;
      cpol_i               = 1'b0;
      miso_receive_sclk_o  = 1'b0;
      miso_receive_sclk0_o = 1'b0;
      mosi_send_sclk_o     = 1'b0;
      mosi_send_sclk0_o    = 1'b0;
      data_mosi_i          = 8'h00;
      miso_i               = 1'b0;
    end
  endtask

  // ── Task: reset ──────────────────────────────────────────────
  task reset;
    begin
      PRESET_n = 1'b0;
      initialize;
      repeat(2) @(negedge PCLK);
      PRESET_n = 1'b1;
      @(negedge PCLK);
      $display("[%0t] RESET done", $time);
    end
  endtask

  // ── Task: load ───────────────────────────────────────────────
  task load;
    input [7:0] data;
    begin
      ss_i        = 1'b0;
      data_mosi_i = data;
      send_data_i = 1'b1;
      @(negedge PCLK);
      send_data_i = 1'b0;
      $display("[%0t] Loaded 0x%0h", $time, data);
    end
  endtask

  // ── Task: tx_stimulus ────────────────────────────────────────
  // drives mosi strobe n times, negedge_mode selects sclk0
  task tx_stimulus;
    input integer     bits;
    input             negedge_mode;
    integer i;
    begin
      for (i = 0; i < bits; i = i + 1) begin
        @(negedge PCLK);
        if (negedge_mode) mosi_send_sclk0_o = 1'b1;
        else              mosi_send_sclk_o  = 1'b1;
        @(negedge PCLK);
        if (negedge_mode) mosi_send_sclk0_o = 1'b0;
        else              mosi_send_sclk_o  = 1'b0;
        $display("[%0t] TX bit[%0d] mosi=%b cnt=%0d cnt1=%0d",
                  $time, i, mosi_o, dut.count, dut.count1);
      end
    end
  endtask

  // ── Task: rx_stimulus ────────────────────────────────────────
  // drives miso strobe n times with slave data
  // lsb_first=1: drives data[0..7], lsb_first=0: drives data[7..0]
  task rx_stimulus;
    input [7:0]   slave_data;
    input         negedge_mode;
    input         lsb_first;
    integer i;
    reg [7:0] sd;
    begin
      sd             = slave_data;
      receive_data_i = 1'b1;
      for (i = 0; i < 8; i = i + 1) begin
        miso_i = lsb_first ? sd[i] : sd[7-i];
        @(negedge PCLK);
        if (negedge_mode) miso_receive_sclk0_o = 1'b1;
        else              miso_receive_sclk_o  = 1'b1;
        @(negedge PCLK);
        if (negedge_mode) miso_receive_sclk0_o = 1'b0;
        else              miso_receive_sclk_o  = 1'b0;
        $display("[%0t] RX bit[%0d] miso=%b cnt2=%0d cnt3=%0d temp=%08b",
                  $time, i, miso_i, dut.count2, dut.count3, dut.temp_reg);
      end
    end
  endtask

  // ── Task: check ──────────────────────────────────────────────
  task check;
    input [64*8-1:0] name;
    input [7:0]      got;
    input [7:0]      expected;
    begin
      if (got === expected)
        $display("[%0t] PASS %s=0x%0h", $time, name, got);
      else
        $display("[%0t] FAIL %s=0x%0h (expect=0x%0h)",
                  $time, name, got, expected);
    end
  endtask

  // ── Task: end_transfer ───────────────────────────────────────
  task end_transfer;
    begin
      ss_i           = 1'b1;
      receive_data_i = 1'b0;
      repeat(2) @(negedge PCLK);
    end
  endtask

  // ── Main ─────────────────────────────────────────────────────
  initial begin
    $dumpfile("shift_reg_tb.vcd");
    $dumpvars(0, shift_reg_tb);

    // Test 1: MSB first TX 0xA5 posedge mode
    $display("\n--- Test1: MSB first TX 0xA5 ---");
    reset;
    lsbfe_i = 1'b0;
    load(8'hA5);
    tx_stimulus(8, 0);
    end_transfer;

    // Test 2: LSB first TX 0xA5 posedge mode
    $display("\n--- Test2: LSB first TX 0xA5 ---");
    reset;
    lsbfe_i = 1'b1;
    load(8'hA5);
    tx_stimulus(8, 0);
    end_transfer;

    // Test 3: MSB first RX 0x3C posedge mode
    $display("\n--- Test3: MSB first RX 0x3C ---");
    reset;
    lsbfe_i = 1'b0;
    ss_i    = 1'b0;
    rx_stimulus(8'h3C, 0, 0);
    @(negedge PCLK);
    check("MSB RX", data_miso_o, 8'h3C);
    end_transfer;

    // Test 4: LSB first RX 0x3C posedge mode
    $display("\n--- Test4: LSB first RX 0x3C ---");
    reset;
    lsbfe_i = 1'b1;
    ss_i    = 1'b0;
    rx_stimulus(8'h3C, 0, 1);
    @(negedge PCLK);
    check("LSB RX", data_miso_o, 8'h3C);
    end_transfer;

    // Test 5: Full TX then RX MSB 0xFF->0xAA
    $display("\n--- Test5: Full TX=0xFF RX=0xAA MSB ---");
    reset;
    lsbfe_i = 1'b0;
    load(8'hFF);
    tx_stimulus(8, 0);
    rx_stimulus(8'hAA, 0, 0);
    @(negedge PCLK);
    check("Full MSB RX", data_miso_o, 8'hAA);
    end_transfer;

    // Test 6: cpol=1 cpha=0 negedge mode TX 0xB3
    $display("\n--- Test6: negedge mode TX=0xB3 ---");
    reset;
    lsbfe_i = 1'b0; cpol_i = 1'b1; cpha_i = 1'b0;
    load(8'hB3);
    tx_stimulus(8, 1);
    end_transfer;

    // Test 7: ss deassert resets counts
    $display("\n--- Test7: ss deassert resets counts ---");
    reset;
    lsbfe_i = 1'b0;
    load(8'hFF);
    tx_stimulus(4, 0);   // only 4 bits
    end_transfer;
    if (dut.count1 === 3'd7)
      $display("[%0t] PASS count1 reset=7", $time);
    else
      $display("[%0t] FAIL count1=%0d", $time, dut.count1);

    $display("\n--- Testbench Complete ---");
    $finish;
  end

  initial begin #200000; $display("TIMEOUT"); $finish; end

endmodule


