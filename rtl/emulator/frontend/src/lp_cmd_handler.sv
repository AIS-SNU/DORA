`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// LP Command Handler module
// Target operating frequency: 100MHz

module lp_cmd_handler (
    // System signals
    input                        clk,
    input                        rstn,

    // LPDDR6 EMULATION TOP
    input logic                  cs,
    input logic [3:0]            ca_r,
    input logic [3:0]            ca_f,

    // Command Signals to Internal Modules
    output [1:0]                 o_bg,
    output [1:0]                 o_ba,
    output [`ROW_ADDR_WIDTH-1:0] o_row_addr,
    output [5:0]                 o_col_addr,
    output                       o_act,
    output                       o_pre,
    output                       o_prea,
    output                       o_rd,
    output                       o_wr
  );

  //----------- Commands ---------------------------------------------------------------------
  logic r_cnt;
  logic [3:0] r_LP_ca_r[1:0];
  logic [3:0] r_LP_ca_f[1:0];
  logic r_cmd_valid;

  always_ff @(posedge clk) begin
    if (~rstn) begin
      for (int i = 0; i < 2; i++) begin
        r_LP_ca_r[i] <= 0;
        r_LP_ca_f[i] <= 0;
      end
      r_cmd_valid <= 0;
      r_cnt <= 0;
    end
    else begin
      if (cs) begin
        r_LP_ca_r[r_cnt] <= ca_r;
        r_LP_ca_f[r_cnt] <= ca_f;
        r_cnt <= ~r_cnt;
        r_cmd_valid <= r_cnt;
      end
      else begin
        r_cmd_valid <= 1'b0;
      end
    end
  end

  //----------- Commands ---------------------------------------------------------------------
  // Supported LP commands
  logic act_1;
  logic act_2;
  logic pre_a;  // Precharge all bank
  logic pre_b;  // Precharge single bank
  logic rd;
  logic rd_ap;  // Read with auto precharge
  logic wr;
  logic wr_ap;  // Write with auto precharge

  // Address Register
  logic [`ROW_ADDR_WIDTH-1:0] r_row_addr;
  logic [1:0] r_bg;
  logic [1:0] r_ba;
  logic [`ROW_ADDR_WIDTH-1:0] n_row_addr;
  logic [1:0] n_bg;
  logic [1:0] n_ba;

  assign act_1 = r_cmd_valid & r_LP_ca_r[0][2] & r_LP_ca_r[0][1] & r_LP_ca_r[0][0] & r_LP_ca_f[0][0];
  assign act_2 = r_cmd_valid & r_LP_ca_r[0][2] & r_LP_ca_r[0][1] & r_LP_ca_r[0][0] & ~r_LP_ca_f[0][0];
  assign pre_a = r_cmd_valid & ~r_LP_ca_r[0][2] & ~r_LP_ca_r[0][1] & ~r_LP_ca_r[0][0] & r_LP_ca_f[0][1] & r_LP_ca_f[0][0] & r_LP_ca_r[1][3];
  assign pre_b = r_cmd_valid & ~r_LP_ca_r[0][2] & ~r_LP_ca_r[0][1] & ~r_LP_ca_r[0][0] & r_LP_ca_f[0][1] & r_LP_ca_f[0][0] & ~r_LP_ca_r[1][3];
  assign rd = r_cmd_valid & ~r_LP_ca_r[0][2] & r_LP_ca_r[0][1] & r_LP_ca_r[0][0] & ~r_LP_ca_f[0][2];
  assign rd_ap = r_cmd_valid & ~r_LP_ca_r[0][2] & r_LP_ca_r[0][1] & r_LP_ca_r[0][0] & r_LP_ca_f[0][2];
  assign wr = r_cmd_valid & r_LP_ca_r[0][2] & ~r_LP_ca_r[0][1] & r_LP_ca_r[0][0] & ~r_LP_ca_f[0][2];
  assign wr_ap = r_cmd_valid & r_LP_ca_r[0][2] & ~r_LP_ca_r[0][1] & r_LP_ca_r[0][0] & r_LP_ca_f[0][2];

  //----------- Output logic ---------------------------------------------------------------------
  logic [1:0] r_o_bg;
  logic [1:0] r_o_ba;
  logic [`ROW_ADDR_WIDTH-1:0] r_o_row_addr;
  logic [5:0] r_o_col_addr;
  logic r_o_act;
  logic r_o_pre;
  logic r_o_prea;
  logic r_o_rd;
  logic r_o_wr;
  logic [1:0] n_o_bg;
  logic [1:0] n_o_ba;
  logic [`ROW_ADDR_WIDTH-1:0] n_o_row_addr;
  logic [5:0] n_o_col_addr;
  logic n_o_act;
  logic n_o_pre;
  logic n_o_prea;
  logic n_o_rd;
  logic n_o_wr;

  assign o_bg = r_o_bg;
  assign o_ba = r_o_ba;
  assign o_row_addr = r_o_row_addr;
  assign o_col_addr = r_o_col_addr;
  assign o_act = r_o_act;
  assign o_pre = r_o_pre;
  assign o_prea = r_o_prea;
  assign o_rd = r_o_rd;
  assign o_wr = r_o_wr;

  //----------- Main FSM ---------------------------------------------------------------------
  always_comb begin
    n_bg = r_bg;
    n_ba = r_ba;
    n_o_bg = r_o_bg;
    n_o_ba = r_o_ba;
    n_o_row_addr = r_o_row_addr;
    n_o_col_addr = r_o_col_addr;
    n_o_act = 0;
    n_o_pre = 0;
    n_o_prea = 0;
    n_o_rd = 0;
    n_o_wr = 0;
    n_row_addr = r_row_addr;
    if (wr) begin
      n_o_bg = r_LP_ca_f[1][3:2];
      n_o_ba = r_LP_ca_f[1][1:0];
      n_o_col_addr = {r_LP_ca_r[1][3:0], r_LP_ca_f[0][1:0]};
      n_o_wr = 1'b1;
    end
    else if (act_1) begin
      n_bg = r_LP_ca_f[1][3:2];
      n_ba = r_LP_ca_f[1][1:0];
      n_row_addr[16:11] = {r_LP_ca_f[0][2:1], r_LP_ca_r[1][3:0]};
    end
    else if (act_2) begin
      n_o_bg = r_bg;
      n_o_ba = r_ba;
      n_row_addr[10:0] = {r_LP_ca_f[0][3:1], r_LP_ca_r[1][3:0], r_LP_ca_f[1][3:0]};
      n_o_row_addr = n_row_addr;
      n_o_act = 1'b1;
    end
    else if (pre_a) begin
      n_o_prea = 1'b1;
    end
    else if (pre_b) begin
      n_o_bg = r_LP_ca_f[1][3:2];
      n_o_ba = r_LP_ca_f[1][1:0];
      n_o_pre = 1'b1;
    end
    else if (rd) begin
      n_o_bg = r_LP_ca_f[1][3:2];
      n_o_ba = r_LP_ca_f[1][1:0];
      n_o_col_addr = {r_LP_ca_r[1][3:0], r_LP_ca_f[0][1:0]};
      n_o_rd = 1'b1;
    end
    else if (rd_ap) begin
      n_o_bg = r_LP_ca_f[1][3:2];
      n_o_ba = r_LP_ca_f[1][1:0];
      n_o_col_addr = {r_LP_ca_r[1][3:0], r_LP_ca_f[0][1:0]};
      n_o_rd = 1'b1;
      n_o_pre = 1'b1;
    end
    else if (wr_ap) begin
      n_o_bg = r_LP_ca_f[1][3:2];
      n_o_ba = r_LP_ca_f[1][1:0];
      n_o_col_addr = {r_LP_ca_r[1][3:0], r_LP_ca_f[0][1:0]};
      n_o_wr = 1'b1;
      n_o_pre = 1'b1;
    end
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      r_row_addr <= 0;
      r_bg <= 0;
      r_ba <= 0;
      r_o_bg <= 0;
      r_o_ba <= 0;
      r_o_row_addr <= 0;
      r_o_col_addr <= 0;
      r_o_act <= 0;
      r_o_pre <= 0;
      r_o_rd <= 0;
      r_o_wr <= 0;
      r_o_prea <= 0;
    end
    else begin
      r_row_addr <= n_row_addr;
      r_bg <= n_bg;
      r_ba <= n_ba;
      r_o_bg <= n_o_bg;
      r_o_ba <= n_o_ba;
      r_o_row_addr <= n_o_row_addr;
      r_o_col_addr <= n_o_col_addr;
      r_o_act <= n_o_act;
      r_o_pre <= n_o_pre;
      r_o_rd <= n_o_rd;
      r_o_wr <= n_o_wr;
      r_o_prea <= n_o_prea;
    end
  end

endmodule
