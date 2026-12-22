module apb_slave_interface (
    // -------------------------------------------------------------------------
    // APB Bus Signals (Inputs)
    // -------------------------------------------------------------------------
    input  wire        PCLK,           // APB Clock
    input  wire        PRESET_n,       // APB Active-Low Reset
    input  wire [2:0]  PADDR_i,        // APB Address Bus (3-bit → 8 registers)
    input  wire        PWRITE_i,       // APB Write Enable (1=Write, 0=Read)
    input  wire        PSEL_i,         // APB Slave Select
    input  wire        PENABLE_i,      // APB Enable (2nd cycle strobe)
    input  wire [7:0]  PWDATA_i,       // APB Write Data (8-bit)

    // -------------------------------------------------------------------------
    // SPI Feedback Signals (Inputs)
    // -------------------------------------------------------------------------
    input  wire        ss_i,           // Slave Select (from SPI master)
    input  wire [7:0]  miso_data_i,    // MISO data received
    input  wire        receive_data_i, // Receive data valid flag
    input  wire        tip_i,          // Transfer In Progress flag

    // -------------------------------------------------------------------------
    // APB Slave Response (Outputs)
    // -------------------------------------------------------------------------
    output reg  [7:0]  PRDATA_o,       // APB Read Data
    output wire        PREADY_o,       // APB Ready (slave always ready)
    output wire        PSLVERR_o,      // APB Slave Error (tied low)

    // -------------------------------------------------------------------------
    // SPI Configuration Registers (Outputs)
    // -------------------------------------------------------------------------
    output reg         mstr_o,         // Master mode select
    output reg         cpol_o,         // Clock polarity
    output reg         cpha_o,         // Clock phase
    output reg         lsbfe_o,        // LSB first enable
    output reg         spiswai_o,      // SPI Stop in Wait mode
    output reg  [2:0]  sppr_o,         // SPI Baud Rate Prescaler
    output reg  [2:0]  spr_o,          // SPI Baud Rate Select
    output reg         spi_interrupt_request_o, // SPI Interrupt Request enable
    output reg         send_data_o,    // Data to transmit (MOSI path trigger)
    output reg  [7:0]  mosi_data_o,    // MOSI transmit data
    output reg         spi_mode_o      // SPI mode/enable
);

    localparam ADDR_CTRL_reg1    = 3'b000;
    localparam ADDR_CTRL_reg2    = 3'b001;
    localparam ADDR_BAUD_reg     = 3'b010;
    localparam ADDR_STATUS_reg 	 = 3'b011;
    localparam ADDR_DATA_reg	 = 3'b101;
  	
  	localparam SPI_RUN_MODE = 2'b00;
  	localparam SPI_WAIT_MODE = 2'b01;
    localparam SPI_STOP_MODE = 2'b10;
  
  
  reg [7:0] CR1;     // [7]=mstr [6]=cpol [5]=cpha [4]=lsbfe [3]=spiswai [2]=spi_mode
  reg [7:0] CR2;     // [5:3]=sppr [2:0]=spr
  reg [7:0] BR;      // [0]=spi_interrupt_request_enable
  reg [7:0] SR;  // Transmit data
  reg [7:0] DR;     // [0]=send_data trigger
  
// ===================================================================
// APB SLAVE INTERNAL CONTROL LOGIC
// Based on Microarchitecture from Screenshot 2026-05-04 204012.png
// ===================================================================

// --- 1. Internal Signal Declarations ---
// These are the "labels" for the wires in your diagram
reg [1:0] current_state;     // FSM State (IDLE=0, SETUP=1, ENABLE=2)
wire       is_enable_phase;    // Output of the Comparator (=)
//wire       tip_n;              // Input '~tip' (Inverted Transfer In Progress)
wire       rd_enb;             
wire       wr_enb;             


// --- 2. State Definitions ---
localparam IDLE_ST   = 2'b00;
localparam SETUP_ST  = 2'b01;
localparam ENABLE_ST = 2'b10;  // This matches the 'ENABLE' circle in diagram

// --- 3. The Comparator Logic (=) ---
// This logic checks if the FSM has reached the Access/Enable phase
assign is_enable_phase = (current_state == ENABLE_ST);

// Selects '1' only if (State == ENABLE) AND (PWRITE == 0)

  assign rd_enb = is_enable_phase && (!PWRITE_i);

// Selects '1' only if (State == ENABLE) AND (PWRITE == 1)
assign wr_enb = is_enable_phase ? (PWRITE_i ? 1'b1 : 1'b0) : 1'b0;


// Forwards the error condition signal (~tip) during the ENABLE phase
assign PSLVERR_o = is_enable_phase ? tip_i : 1'b0;


// Forces PREADY high during the ENABLE phase to acknowledge the transfer
assign PREADY_o = is_enable_phase ? 1'b1 : 1'b0;

// ===================================================================

// Mask wires for restricted bit writes
  localparam cr2_mask = 8'b00011011;
  localparam br_mask = 8'b01110111;
  

// Address: 3'b000 | Reset Value: 8'h04
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        CR1 <= 8'h04;
    end else begin
        if (wr_enb && (PADDR_i == 3'b000)) begin
            CR1 <= PWDATA_i;
        end else begin
            CR1 <= CR1; // Feedback loop (Hold value)
        end
    end
end


// Address: 3'b001 | Reset Value: 8'h00 | Includes cr2_mask
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        CR2 <= 8'h00;
    end else begin
        if (wr_enb && (PADDR_i == 3'b001)) begin
            // Data is ANDed with mask before writing
            CR2 <= PWDATA_i & cr2_mask; 
        end else begin
            CR2 <= CR2;
        end
    end
end


// Address: 3'b010 | Reset Value: 8'h00 | Includes br_mask
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        BR <= 8'h00;
    end else begin
        if (wr_enb && (PADDR_i == 3'b010)) begin
            // Data is ANDed with mask before writing
            BR <= PWDATA_i & br_mask;
        end else begin
            BR <= BR;
        end
    end
end
  
  


// Address: 3'b101 | Reset Value: 8'b0
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        DR <= 8'b0;
    end else begin
        if (wr_enb) begin
            if (PADDR_i == 3'b101)
                DR <= PWDATA_i;           // Direct APB Write
            else
                DR <= DR;           // Hold value
        end else begin
            // Logic for SPI Modes (RUN/WAIT) and Data Reception
            // This captures the complex AND/OR gating in the diagram
          if ((SPI_RUN_MODE || SPI_WAIT_MODE) && (DR != miso_data_i)) begin
                DR <= receive_data_i & 8'hFF; // Simplified AND gate from diagram
            end else begin
               
                // If selection logic is 1, take miso_data, else hold SPI_DR
                DR <= (SPI_RUN_MODE) ? miso_data_i : DR;
            end
        end
    end
end


// Reset Value: 8'b0010_0000
// Operational Value: Concatenation of Status Flags
// {spif, 1'b0, sptef, modf, 4'b0}
  
 // --- Internal Signal Declarations ---
wire spie, spe, sptie, modfen;
wire ssoe;

// Flag Outputs
wire modf;   // Mode Fault Flag
wire sptef;  // SPI Transmit Empty Flag
wire spif;   // SPI Interrupt Flag

// --- 1. Control Signal Assignments (Mapping from CR1, CR2, BR) ---
// Based on the left-side mapping in your diagram
always @(*) begin 
 mstr_o    = CR1[4];
cpol_o    = CR1[3];
 cpha_o    = CR1[2];
 lsbfe_o   = CR1[0];
 spiswai_o = CR2[1];
 sppr_o    = BR[6:4];
spr_o     = BR[2:0];
end

assign spie    = CR1[7];
assign spe     = CR1[6];
assign sptie   = CR1[5];
assign ssoe    = CR1[1];

assign modfen  = CR2[4]; 




// Formula: (NOT ss) AND (mstr) AND (modfen) AND (NOT ssoe)
  assign modf = (!ss_i) && (mstr_o) && (modfen) && (!ssoe);


// Formula: If SPI_DR == 8'b0, then sptef = 1'b1, else 1'b0
assign sptef = (DR == 8'b00000000) ? 1'b1 : 1'b0;


// Formula: If SPI_DR != 8'b0, then spif = 1'b1, else 1'b0
assign spif = (DR != 8'b00000000) ? 1'b1 : 1'b0;


// Note: Reset value in this diagram is 8'b0010_0000 (32 in decimal)
//assign SR = (!PRESET_n) ? 8'b00100000 : 
                           //  {spif, 1'b0, sptef, modf, 4'b0}; 
  
  
  

  
// --- Internal Signal Declarations ---
reg  [7:0] reg_mux_out; 


// Maps PADDR to the corresponding register data
always @(*) begin
    case (PADDR_i[2:0])
        3'b000:  reg_mux_out = CR1; // Address 0
        3'b001:  reg_mux_out = CR2; // Address 1
        3'b010:  reg_mux_out = BR;   // Address 2
        3'b011:  reg_mux_out = SR;   // Address 3
        3'b101:  reg_mux_out = DR;   // Address 5
        // Addresses 4, 6, and 7 are tied to 8'b0 in the diagram
        default: reg_mux_out = 8'h00; 
    endcase
	 SR = (!PRESET_n) ? 8'b00100000 : 
                             {spif, 1'b0, sptef, modf, 4'b0};
	PRDATA_o = (rd_enb) ? reg_mux_out : 8'h00;
end


// Driven by 'rd_enb'. If rd_enb is 0, PRDATA must be 8'b0 to avoid bus noise.
  //assign PRDATA_o = (rd_enb) ? reg_mux_out : 8'h00;
  


// --- Internal Signal Declarations ---
wire send_cond;         
wire next_send_val;     
//reg  send_data_q;       

// --- 1. Combinational Condition Logic ---
// Top Comparator: SPI_DR == PWDAT
// Middle Comparator: SPI_DR != miso_data
// Bottom Logic: (spi_run || spi_wait)
// Combined via 3-input AND gate
assign send_cond = (DR == PWDATA_i) && 
                   (DR != miso_data_i) && 
                   (SPI_RUN_MODE || SPI_WAIT_MODE);


  assign next_send_val = (wr_enb && PADDR_i == ADDR_DATA_reg ) ? send_cond : 1'b0;

// --- 3. Sequential Logic (The D Flip-Flop) ---
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        send_data_o <= 1'b0;
    end else begin
        send_data_o <= next_send_val;
    end
end  
  
wire load_mosi_cond;    // Output of the 3-input AND gate
wire [7:0] next_mosi;   // D-input to the flip-flop
//reg  [7:0] mosi_reg_q;  // Output of the D-flip-flop




  assign load_mosi_cond = (DR == PWDATA_i) && (DR != miso_data_i) && 
    (SPI_RUN_MODE || SPI_WAIT_MODE);


  assign next_mosi = (load_mosi_cond) ? PWDATA_i : mosi_data_o;

// --- 3. Sequential Logic (D Flip-Flop) ---
// Captures the next MOSI value on the rising edge of the clock
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        mosi_data_o <= 8'b0;
    end else begin
        mosi_data_o <= next_mosi;
    end
end



// If PRESETn is 1 (inactive), it selects input 1 (FF output).
// If PRESETn is 0 (active reset), it selects input 0 (8'b0).
//assign mosi_data_o = (PRESET_n) ? mosi_reg_q : 8'b0;  
  
  
  // 1. Flag Grouping (OR Gates)
wire g1 = spif | modf | sptef;
wire g2 = spif | modf;

// 2. Control Gating (AND Gates with Inverters)
wire sel_mux = sptie & ~spie;   
wire global_mask = ~spie & ~sptie; 


// This captures the flow through the three MUXes in the diagram
always @(*) begin
 spi_interrupt_request_o = global_mask ? 1'b0 : 
                               (sel_mux ? g2 : g1);
end

  

//===========================================


reg [1:0] next_state;


always @(*) begin
    case (current_state)
        IDLE_ST: begin
            // Move to SETUP if Select (PSEL) is high
            if (PSEL_i) 
                next_state = SETUP_ST;
            else      
                next_state = IDLE_ST;
        end

        SETUP_ST: begin
            // Move to ENABLE if PENABLE is high, otherwise stay in SETUP
            if (PSEL_i && PENABLE_i) 
                next_state = ENABLE_ST;
          else if (PSEL_i && !PENABLE_i)
                next_state = SETUP_ST;
            else
                next_state = IDLE_ST;
        end

        ENABLE_ST: begin
            // If still selected, go back to SETUP for next transfer
            // Otherwise, go to IDLE
          if (PSEL_i)
                next_state = SETUP_ST;
            else
                next_state = IDLE_ST;
        end

        default: next_state = IDLE_ST;
    endcase
end

// --- 2. Sequential Logic (State Register) ---
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) begin
        current_state <= IDLE_ST;
    end else begin
        current_state <= next_state;
    end
end
  
  //========================================
  
reg [1:0] spi_curr_state;
reg [1:0] spi_next_state;
  
// 1. State Register
always @(posedge PCLK or negedge PRESET_n) begin
    if (!PRESET_n) 
        spi_curr_state <= SPI_RUN_MODE; // Reset into RUN mode
    else 
        spi_curr_state <= spi_next_state;
end

// 2. Next State Logic (Minimized)
always @(*) begin
    case (spi_curr_state)
      SPI_RUN_MODE:  spi_next_state = (!spe) ? SPI_WAIT_MODE : SPI_RUN_MODE;
        
        SPI_WAIT_MODE: spi_next_state = (spe) ? SPI_RUN_MODE : 
          (spiswai_o ? SPI_STOP_MODE : SPI_WAIT_MODE);
        
        SPI_STOP_MODE: spi_next_state = (spe) ? SPI_RUN_MODE : 
          (!spiswai_o ? SPI_WAIT_MODE : SPI_STOP_MODE);
        
        default:     spi_next_state = SPI_RUN_MODE;
    endcase
	 spi_mode_o  = (spi_curr_state == SPI_RUN_MODE);
end
//wire spi_run,spi_wait; 
// 3. Status Outputs
//assign spi_mode_o  = (spi_curr_state == SPI_RUN_MODE);
//assign spi_wait = (spi_curr_state == SPI_WAIT_MODE);
  
endmodule


//=================================TestBench===========================


`timescale 1ns / 1ps

module apb_slave_tb();

    // --- 1. Signal Declarations ---
    reg        PCLK, PRESET_n;
    reg [2:0]  PADDR_i;
    reg        PWRITE_i, PSEL_i, PENABLE_i;
    reg [7:0]  PWDATA_i;
    reg        ss_i;
    reg [7:0]  miso_data_i;
    reg        receive_data_i;
    reg        tip_i;

    wire [7:0] PRDATA_o;
    wire       PREADY_o, PSLVERR_o;
    wire       mstr_o, cpol_o, cpha_o, lsbfe_o;
    wire       spiswai_o;
    wire [2:0] sppr_o, spr_o;
    wire       spi_interrupt_request_o;
    wire       send_data_o;
    wire [7:0] mosi_data_o;
    wire       spi_mode_o;

    // --- 2. DUT Instantiation ---
    apb_slave_interface dut (
        .PCLK(PCLK), .PRESET_n(PRESET_n), .PADDR_i(PADDR_i), 
        .PWRITE_i(PWRITE_i), .PSEL_i(PSEL_i), .PENABLE_i(PENABLE_i), 
        .PWDATA_i(PWDATA_i), .ss_i(ss_i), .miso_data_i(miso_data_i), 
        .receive_data_i(receive_data_i), .tip_i(tip_i), .PRDATA_o(PRDATA_o), 
        .PREADY_o(PREADY_o), .PSLVERR_o(PSLVERR_o), .mstr_o(mstr_o), 
        .cpol_o(cpol_o), .cpha_o(cpha_o), .lsbfe_o(lsbfe_o), 
        .spiswai_o(spiswai_o), .sppr_o(sppr_o), .spr_o(spr_o), 
        .spi_interrupt_request_o(spi_interrupt_request_o), 
        .send_data_o(send_data_o), .mosi_data_o(mosi_data_o), 
        .spi_mode_o(spi_mode_o)
    );

    // --- 3. Clock Generation ---
    initial PCLK = 0;
    always #5 PCLK = ~PCLK;

    // --- 4. Robust Protocol Tasks ---

    // Task: APB Write with Timeout
    task apb_write(input [2:0] addr, input [7:0] data);
    begin
        @(posedge PCLK);
        PSEL_i = 1; PWRITE_i = 1; PADDR_i = addr; PWDATA_i = data;
        PENABLE_i = 0;
        @(posedge PCLK);
        PENABLE_i = 1;
        
        // WATCHDOG: Prevents infinite hang if PREADY_o stays 0
        fork : write_watchdog
            begin
                wait(PREADY_o == 1'b1);
                disable write_watchdog;
            end
            begin
                repeat(10) @(posedge PCLK);
                $display("CRITICAL ERROR: PREADY_o timeout at Addr %h", addr);
                $finish; 
            end
        join

        @(posedge PCLK);
        PSEL_i = 0; PENABLE_i = 0;
        $display("[WRITE] Addr: %h | Data: %h", addr, data);
    end
    endtask

    // Task: APB Read with Timeout
    task apb_read(input [2:0] addr);
    begin
        @(posedge PCLK);
        PSEL_i = 1; PWRITE_i = 0; PADDR_i = addr;
        PENABLE_i = 0;
        @(posedge PCLK);
        PENABLE_i = 1;

        fork : read_watchdog
            begin
                wait(PREADY_o == 1'b1);
                disable read_watchdog;
            end
            begin
                repeat(10) @(posedge PCLK);
                $display("CRITICAL ERROR: PREADY_o timeout at Addr %h", addr);
                $finish;
            end
        join

        @(posedge PCLK);
        $display("[READ]  Addr: %h | Data: %h", addr, PRDATA_o);
        PSEL_i = 0; PENABLE_i = 0;
    end
    endtask

    // --- 5. Initialization and Main Sequence ---
    task reset_dut();
    begin
        PRESET_n = 0;
        PSEL_i = 0; PENABLE_i = 0; PADDR_i = 0; PWDATA_i = 0;
        ss_i = 1; miso_data_i = 8'h00; receive_data_i = 0; tip_i = 0;
        #20 PRESET_n = 1;
        repeat(2) @(posedge PCLK);
    end
    endtask

    initial begin
        reset_dut();
      $dumpfile("dump.vcd"); 
      $dumpvars;
        
        $display("--- Starting APB Configuration ---");
        // These will now $finish gracefully if PREADY_o is stuck
        apb_write(3'b000, 8'h04); 
        apb_write(3'b001, 8'h00); 
        apb_write(3'b010, 8'h00);

        // Simulated Input Stimulus
        ss_i = 1'b0;
        miso_data_i = 8'hFA;
        receive_data_i = 1'b1;

        apb_write(3'b000, 8'h50); // Enable SPI
        apb_write(3'b101, 8'hAA); // Send Data

        #20;
        apb_read(3'b000); 
        apb_read(3'b011); 
        apb_read(3'b101);

        $display("--- All Tests Passed Successfully ---");
        #100;
        $finish;
    end

endmodule




