`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

module emulator_top_core (
    input logic            clk,
    input logic            rstn,
    lp_phy_subch_if.memory lp_subch_phy,
    ctrl_axis_if.sender    bank_ctrl [0:15],
    bram_if.master         bank_bram [0:15]
  );
  logic [1:0] cmd_bg, cmd_ba;
  logic [`ROW_ADDR_WIDTH-1:0] cmd_row_addr;
  logic [5:0] cmd_col_addr;
  logic cmd_act, cmd_pre, cmd_prea, cmd_rd, cmd_wr;

  logic [1:0] group_ba[0:3];
  logic [`ROW_ADDR_WIDTH-1:0] group_row_addr[0:3];
  logic [5:0] group_col_addr[0:3];
  logic group_act[0:3], group_pre[0:3], group_prea[0:3];
  logic group_rd[0:3], group_wr[0:3];
  logic [47:0] group_write_data[0:3], group_read_data[0:3];
  logic group_read_valid[0:3];

  lp_cmd_handler u_lp_cmd_handler (
    .clk(clk),
    .rstn(rstn),
    .cs(lp_subch_phy.cs),
    .ca_r(lp_subch_phy.ca_r),
    .ca_f(lp_subch_phy.ca_f),
    .o_bg(cmd_bg),
    .o_ba(cmd_ba),
    .o_row_addr(cmd_row_addr),
    .o_col_addr(cmd_col_addr),
    .o_act(cmd_act),
    .o_pre(cmd_pre),
    .o_prea(cmd_prea),
    .o_rd(cmd_rd),
    .o_wr(cmd_wr)
  );

  channel_data u_channel_data (
    .clk(clk),
    .rstn(rstn),
    .write_dq(lp_subch_phy.write_dq),
    .read_dq(lp_subch_phy.read_dq),
    .i_bg(cmd_bg),
    .i_ba(cmd_ba),
    .i_row_addr(cmd_row_addr),
    .i_col_addr(cmd_col_addr),
    .i_act(cmd_act),
    .i_pre(cmd_pre),
    .i_prea(cmd_prea),
    .i_rd(cmd_rd),
    .i_wr(cmd_wr),
    .group_ba(group_ba),
    .group_act(group_act),
    .group_row_addr(group_row_addr),
    .group_pre(group_pre),
    .group_prea(group_prea),
    .group_rd(group_rd),
    .group_wr(group_wr),
    .group_col_addr(group_col_addr),
    .group_write_data(group_write_data),
    .group_read_data(group_read_data),
    .group_read_valid(group_read_valid)
  );

  for (genvar bg = 0; bg < 4; bg++) begin : g_bank_group
    localparam int FIRST_BANK = 4 * bg;

    bank_group_data u_bank_group_data (
      .clk(clk),
      .rstn(rstn),
      .i_ba(group_ba[bg]),
      .i_act(group_act[bg]),
      .i_row_addr(group_row_addr[bg]),
      .i_pre(group_pre[bg]),
      .i_prea(group_prea[bg]),
      .i_rd(group_rd[bg]),
      .i_wr(group_wr[bg]),
      .i_col_addr(group_col_addr[bg]),
      .i_data(group_write_data[bg]),
      .o_data(group_read_data[bg]),
      .o_data_valid(group_read_valid[bg]),
      .bank_ctrl(bank_ctrl[FIRST_BANK+:4]),
      .bank_bram(bank_bram[FIRST_BANK+:4])
    );
  end
endmodule
