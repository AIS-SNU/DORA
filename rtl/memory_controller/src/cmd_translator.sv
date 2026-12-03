`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Command Translator module
// Target operating frequency: 100MHz

module cmd_translator (
    // System signals
    input                             clk,
    input                             rstn,

    // Input
    input [`DRAM_CMD_MDATA_WIDTH-1:0] i_dram_cmd_mdata,
    input                             i_dram_cmd_mdata_valid,
    input [1:0]                       i_dram_cmd_bg,
    input [1:0]                       i_dram_cmd_ba,

    // LPDDR6 PHY
    output                            PHY_CS,
    output [3:0]                      PHY_CA_r,  // Rising edge
    output [3:0]                      PHY_CA_f  // Falling edge
  );

  //----------- Comand Decode ---------------------------------------------------------------------
  wire w_act;
  wire w_pre;
  wire w_rd;
  wire w_wr;
  wire w_sync;  // Sync signal that goes with RD/WR
  wire w_preab;
  wire w_refab;
  wire [`ROW_ADDR_WIDTH-1:0] w_row_addr;
  wire [`COL_ADDR_WIDTH-1:0] w_col_addr;

  assign w_act = i_dram_cmd_mdata[`DRAM_CMD_MDATA_ACT_OFFSET];
  assign w_pre = i_dram_cmd_mdata[`DRAM_CMD_MDATA_PRE_OFFSET];
  assign w_rd = i_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET];
  assign w_wr = i_dram_cmd_mdata[`DRAM_CMD_MDATA_W_OFFSET];
  assign w_sync = i_dram_cmd_mdata[`DRAM_CMD_MDATA_SYNC_OFFSET];
  assign w_preab = i_dram_cmd_mdata[`DRAM_CMD_MDATA_PREAB_OFFSET];
  assign w_refab = i_dram_cmd_mdata[`DRAM_CMD_MDATA_REFAB_OFFSET];
  assign w_row_addr = i_dram_cmd_mdata[`DRAM_CMD_MDATA_ADDR_OFFSET+:`ROW_ADDR_WIDTH];
  assign w_col_addr = i_dram_cmd_mdata[`DRAM_CMD_MDATA_ADDR_OFFSET+:`COL_ADDR_WIDTH];

  logic [`ROW_ADDR_WIDTH-1:0] r_row_addr;
  logic [`COL_ADDR_WIDTH-1:0] r_col_addr;
  logic [1:0] r_bg;
  logic [1:0] r_ba;
  logic [`ROW_ADDR_WIDTH-1:0] n_row_addr;
  logic [`COL_ADDR_WIDTH-1:0] n_col_addr;
  logic [1:0] n_bg;
  logic [1:0] n_ba;

  logic r_PHY_CS;
  logic [3:0] r_PHY_CA_r;
  logic [3:0] r_PHY_CA_f;
  logic n_PHY_CS;
  logic [3:0] n_PHY_CA_r;
  logic [3:0] n_PHY_CA_f;

  assign PHY_CS = r_PHY_CS;
  assign PHY_CA_r = r_PHY_CA_r;
  assign PHY_CA_f = r_PHY_CA_f;

  //for debugging

  logic [63:0] r_wr_cnt;
  logic [63:0] n_wr_cnt;

  //----------- Main States ---------------------------------------------------------------------

  typedef enum logic [4:0] {
    IDLE = 5'd0,
    ACT1 = 5'd1,
    ACT2 = 5'd2,
    ACT3 = 5'd3,
    RD = 5'd4,
    WR = 5'd5,
    PRE = 5'd6,
    PREAB = 5'd7,
    REFAB = 5'd8
  } cmd_state_t;

  cmd_state_t state, n_state;

  //----------- Main Logic ---------------------------------------------------------------------
  always_comb begin
    n_state = state;
    n_row_addr = r_row_addr;
    n_col_addr = r_col_addr;
    n_bg = r_bg;
    n_ba = r_ba;
    n_PHY_CS = 0;
    n_PHY_CA_r = 0;
    n_PHY_CA_f = 0;
    n_wr_cnt = r_wr_cnt;
    case (state)
      IDLE: begin
        if (w_act) begin  // ACT-1
          n_row_addr = w_row_addr;
          n_PHY_CS = 1'b1;
          n_PHY_CA_r = 4'b0111;
          n_PHY_CA_f = {1'b0, n_row_addr[16:15], 1'b1};
          n_state = ACT1;
          n_bg = i_dram_cmd_bg;
          n_ba = i_dram_cmd_ba;
        end
        if (w_rd) begin
          n_col_addr = w_col_addr;
          n_PHY_CS = 1'b1;
          n_PHY_CA_r = {w_sync, 3'b011};
          n_PHY_CA_f = {2'b0, n_col_addr[1:0]};
          n_state = RD;
          n_bg = i_dram_cmd_bg;
          n_ba = i_dram_cmd_ba;
        end
        if (w_wr) begin
          n_col_addr = w_col_addr;
          n_PHY_CS = 1'b1;
          n_PHY_CA_r = {w_sync, 3'b101};
          n_PHY_CA_f = {2'b0, n_col_addr[1:0]};
          n_state = WR;
          n_bg = i_dram_cmd_bg;
          n_ba = i_dram_cmd_ba;
        end
        if (w_pre) begin
          n_PHY_CS = 1'b1;
          n_PHY_CA_r = 4'b0000;
          n_PHY_CA_f = 4'b0011;
          n_state = PRE;
          n_bg = i_dram_cmd_bg;
          n_ba = i_dram_cmd_ba;
        end
        if (w_preab) begin
          n_PHY_CS = 1'b1;
          n_PHY_CA_r = 4'b0000;
          n_PHY_CA_f = 4'b0011;
          n_state = PREAB;
          n_bg = i_dram_cmd_bg;
          n_ba = i_dram_cmd_ba;
        end
        if (w_refab) begin
          n_PHY_CS = 1'b1;
          n_PHY_CA_r = 4'b0000;
          n_PHY_CA_f = 4'b0001;
          n_state = PREAB;
          n_bg = i_dram_cmd_bg;
          n_ba = i_dram_cmd_ba;
        end
      end
      ACT1: begin  // ACT-1
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = r_row_addr[14:11];
        n_PHY_CA_f = {r_bg, r_ba};
        n_state = ACT2;
      end
      ACT2: begin  // ACT-2
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = 4'b0111;
        n_PHY_CA_f = {r_row_addr[10:8], 1'b0};
        n_state = ACT3;
      end
      ACT3: begin  // ACT-2
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = r_row_addr[7:4];
        n_PHY_CA_f = r_row_addr[3:0];
        n_state = IDLE;
      end
      RD: begin  // Read
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = r_col_addr[5:2];
        n_PHY_CA_f = {r_bg, r_ba};
        n_state = IDLE;
      end
      WR: begin  // Write
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = r_col_addr[5:2];
        n_PHY_CA_f = {r_bg, r_ba};
        n_state = IDLE;
        n_wr_cnt = r_wr_cnt + 1;
      end
      PRE: begin  // Precharge
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = 4'b0000;
        n_PHY_CA_f = {r_bg, r_ba};
        n_state = IDLE;
      end
      PREAB: begin  // Precharge All banks
        n_PHY_CS = 1'b1;
        n_PHY_CA_r = 4'b1000;
        n_PHY_CA_f = {r_bg, r_ba};
        n_state = IDLE;
      end
      default: n_state = state;
    endcase
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      state <= IDLE;
      r_row_addr <= 0;
      r_col_addr <= 0;
      r_PHY_CS <= 0;
      r_PHY_CA_r <= 0;
      r_PHY_CA_f <= 0;
      r_bg <= 0;
      r_ba <= 0;
      r_wr_cnt <= 0;
    end
    else begin
      state <= n_state;
      r_row_addr <= n_row_addr;
      r_col_addr <= n_col_addr;
      r_PHY_CS <= n_PHY_CS;
      r_PHY_CA_r <= n_PHY_CA_r;
      r_PHY_CA_f <= n_PHY_CA_f;
      r_bg <= n_bg;
      r_ba <= n_ba;
      r_wr_cnt <= n_wr_cnt;
    end
  end

endmodule
