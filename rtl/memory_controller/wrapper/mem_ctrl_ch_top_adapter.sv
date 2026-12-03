`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Connect the flat Vivado ports to the memory channel and LPDDR6 PHY interfaces

module mem_ctrl_ch_top_adapter #(
    parameter STREAM_RD_FIFO_DEPTH = 16,
    parameter RD_RESP_FIFO_DEPTH = 16,
    parameter SUBCH_WR_FIFO_DEPTH = 8,
    parameter integer SUBCH_SEL_BIT = 6,
    parameter STREAM_WR_FIFO_DEPTH = 2 * `TICKET_NUM,
    parameter int READ_DEPTH = `SUBCH_RD_ADDR_DEPTH,
    parameter int WRITE_DEPTH = `SUBCH_WR_ADDR_DEPTH,
    parameter int TICKET_NUM = `TICKET_NUM
  )(
    // System signals
    input                         clk,
    input                         rstn,

    // Block addresses, 256-bit data beats, and block write completions
    input [39:0]                  S_AXI_LP_araddr,
    input                         S_AXI_LP_arvalid,
    output                        S_AXI_LP_arready,
    input [`STREAM_ID_WIDTH-1:0]  S_AXI_LP_arid,

    input [39:0]                  S_AXI_LP_awaddr,
    input                         S_AXI_LP_awvalid,
    output                        S_AXI_LP_awready,
    input [`STREAM_ID_WIDTH-1:0]  S_AXI_LP_awid,

    input [255:0]                 S_AXI_LP_wdata,
    input                         S_AXI_LP_wvalid,
    output                        S_AXI_LP_wready,
    input [`STREAM_ID_WIDTH-1:0]  S_AXI_LP_wid,

    output [255:0]                S_AXI_LP_rdata,
    output                        S_AXI_LP_rvalid,
    input                         S_AXI_LP_rready,
    output [`STREAM_ID_WIDTH-1:0] S_AXI_LP_rid,

    output [7:0]                  S_AXI_LP_bid,
    output                        S_AXI_LP_bvalid,
    input                         S_AXI_LP_bready,

    // LPDDR6 SubChannel 0 PHY
    output                        LP_CH0_PHY_CS,
    output [3:0]                  LP_CH0_PHY_CA_r,
    output [3:0]                  LP_CH0_PHY_CA_f,
    input [11:0]                  LP_CH0_PHY_DQ_in_0_r,
    input [11:0]                  LP_CH0_PHY_DQ_in_0_f,
    input [11:0]                  LP_CH0_PHY_DQ_in_1_r,
    input [11:0]                  LP_CH0_PHY_DQ_in_1_f,
    output [11:0]                 LP_CH0_PHY_DQ_out_0_r,
    output [11:0]                 LP_CH0_PHY_DQ_out_0_f,
    output [11:0]                 LP_CH0_PHY_DQ_out_1_r,
    output [11:0]                 LP_CH0_PHY_DQ_out_1_f,

    // LPDDR6 SubChannel 1 PHY
    output                        LP_CH1_PHY_CS,
    output [3:0]                  LP_CH1_PHY_CA_r,
    output [3:0]                  LP_CH1_PHY_CA_f,
    input [11:0]                  LP_CH1_PHY_DQ_in_0_r,
    input [11:0]                  LP_CH1_PHY_DQ_in_0_f,
    input [11:0]                  LP_CH1_PHY_DQ_in_1_r,
    input [11:0]                  LP_CH1_PHY_DQ_in_1_f,
    output [11:0]                 LP_CH1_PHY_DQ_out_0_r,
    output [11:0]                 LP_CH1_PHY_DQ_out_0_f,
    output [11:0]                 LP_CH1_PHY_DQ_out_1_r,
    output [11:0]                 LP_CH1_PHY_DQ_out_1_f
  );

  mem_ch_if mem_ch ();
  lp_phy_if lp_phy ();

  assign mem_ch.araddr = S_AXI_LP_araddr;
  assign mem_ch.arvalid = S_AXI_LP_arvalid;
  assign S_AXI_LP_arready = mem_ch.arready;
  assign mem_ch.arid = S_AXI_LP_arid;

  assign mem_ch.awaddr = S_AXI_LP_awaddr;
  assign mem_ch.awvalid = S_AXI_LP_awvalid;
  assign S_AXI_LP_awready = mem_ch.awready;
  assign mem_ch.awid = S_AXI_LP_awid;

  assign mem_ch.wdata = S_AXI_LP_wdata;
  assign mem_ch.wvalid = S_AXI_LP_wvalid;
  assign S_AXI_LP_wready = mem_ch.wready;
  assign mem_ch.wid = S_AXI_LP_wid;

  assign S_AXI_LP_rdata = mem_ch.rdata;
  assign S_AXI_LP_rvalid = mem_ch.rvalid;
  assign mem_ch.rready = S_AXI_LP_rready;
  assign S_AXI_LP_rid = mem_ch.rid;

  assign S_AXI_LP_bid = mem_ch.bid;
  assign S_AXI_LP_bvalid = mem_ch.bvalid;
  assign mem_ch.bready = S_AXI_LP_bready;

  assign LP_CH0_PHY_CS = lp_phy.subch0.cs;
  assign LP_CH0_PHY_CA_r = lp_phy.subch0.ca_r;
  assign LP_CH0_PHY_CA_f = lp_phy.subch0.ca_f;
  assign {LP_CH0_PHY_DQ_out_1_f, LP_CH0_PHY_DQ_out_1_r, LP_CH0_PHY_DQ_out_0_f, LP_CH0_PHY_DQ_out_0_r} = lp_phy.subch0.write_dq;
  assign lp_phy.subch0.read_dq = {LP_CH0_PHY_DQ_in_1_f, LP_CH0_PHY_DQ_in_1_r, LP_CH0_PHY_DQ_in_0_f, LP_CH0_PHY_DQ_in_0_r};

  assign LP_CH1_PHY_CS = lp_phy.subch1.cs;
  assign LP_CH1_PHY_CA_r = lp_phy.subch1.ca_r;
  assign LP_CH1_PHY_CA_f = lp_phy.subch1.ca_f;
  assign {LP_CH1_PHY_DQ_out_1_f, LP_CH1_PHY_DQ_out_1_r, LP_CH1_PHY_DQ_out_0_f, LP_CH1_PHY_DQ_out_0_r} = lp_phy.subch1.write_dq;
  assign lp_phy.subch1.read_dq = {LP_CH1_PHY_DQ_in_1_f, LP_CH1_PHY_DQ_in_1_r, LP_CH1_PHY_DQ_in_0_f, LP_CH1_PHY_DQ_in_0_r};

  mem_ctrl_ch_top #(
    .READ_DEPTH(READ_DEPTH),
    .WRITE_DEPTH(WRITE_DEPTH),
    .TICKET_NUM(TICKET_NUM),
    .SUBCH_SEL_BIT(SUBCH_SEL_BIT),
    .STREAM_RD_FIFO_DEPTH(STREAM_RD_FIFO_DEPTH),
    .STREAM_WR_FIFO_DEPTH(STREAM_WR_FIFO_DEPTH),
    .RD_RESP_FIFO_DEPTH(RD_RESP_FIFO_DEPTH),
    .SUBCH_WR_FIFO_DEPTH(SUBCH_WR_FIFO_DEPTH)
  ) u_core (
    .clk(clk),
    .rstn(rstn),
    .mem_ch(mem_ch),
    .lp_phy(lp_phy)
  );
endmodule
