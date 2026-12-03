`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Vivado IP Integrator module reference for the two-subchannel memory controller

module mem_ctrl_ch_top_wrapper #(
    parameter STREAM_RD_FIFO_DEPTH = 16,
    parameter RD_RESP_FIFO_DEPTH = 16,
    parameter SUBCH_WR_FIFO_DEPTH = 8,
    parameter integer SUBCH_SEL_BIT = 6,
    parameter STREAM_WR_FIFO_DEPTH = 2 * `TICKET_NUM,
    parameter integer READ_DEPTH = `SUBCH_RD_ADDR_DEPTH,
    parameter integer WRITE_DEPTH = `SUBCH_WR_ADDR_DEPTH,
    parameter integer TICKET_NUM = `TICKET_NUM
  )(
    // System signals
    input                         clk,
    input                         rstn,

    // Block addresses, 256-bit data beats, and block write completions
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_AR, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AR TDATA" *)
    input [39:0]                  S_AXI_LP_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AR TVALID" *)
    input                         S_AXI_LP_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AR TREADY" *)
    output                        S_AXI_LP_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AR TUSER" *)
    input [`STREAM_ID_WIDTH-1:0]  S_AXI_LP_arid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_AW, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AW TDATA" *)
    input [39:0]                  S_AXI_LP_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AW TVALID" *)
    input                         S_AXI_LP_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AW TREADY" *)
    output                        S_AXI_LP_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_AW TUSER" *)
    input [`STREAM_ID_WIDTH-1:0]  S_AXI_LP_awid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_W, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_W TDATA" *)
    input [255:0]                 S_AXI_LP_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_W TVALID" *)
    input                         S_AXI_LP_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_W TREADY" *)
    output                        S_AXI_LP_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_W TUSER" *)
    input [`STREAM_ID_WIDTH-1:0]  S_AXI_LP_wid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_R, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_R TDATA" *)
    output [255:0]                S_AXI_LP_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_R TVALID" *)
    output                        S_AXI_LP_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_R TREADY" *)
    input                         S_AXI_LP_rready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_R TUSER" *)
    output [`STREAM_ID_WIDTH-1:0] S_AXI_LP_rid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_B, HAS_TREADY 1" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_B TDATA" *)
    output [7:0]                  S_AXI_LP_bid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_B TVALID" *)
    output                        S_AXI_LP_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_B TREADY" *)
    input                         S_AXI_LP_bready,

    // LPDDR6 SubChannel 0 PHY
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CS" *)
    output                        LP_CH0_PHY_CS,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CA_R" *)
    output [3:0]                  LP_CH0_PHY_CA_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CA_F" *)
    output [3:0]                  LP_CH0_PHY_CA_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_0_R" *)
    input [11:0]                  LP_CH0_PHY_DQ_in_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_0_F" *)
    input [11:0]                  LP_CH0_PHY_DQ_in_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_1_R" *)
    input [11:0]                  LP_CH0_PHY_DQ_in_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_1_F" *)
    input [11:0]                  LP_CH0_PHY_DQ_in_1_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_0_R" *)
    output [11:0]                 LP_CH0_PHY_DQ_out_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_0_F" *)
    output [11:0]                 LP_CH0_PHY_DQ_out_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_1_R" *)
    output [11:0]                 LP_CH0_PHY_DQ_out_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_1_F" *)
    output [11:0]                 LP_CH0_PHY_DQ_out_1_f,

    // LPDDR6 SubChannel 1 PHY
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CS" *)
    output                        LP_CH1_PHY_CS,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CA_R" *)
    output [3:0]                  LP_CH1_PHY_CA_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CA_F" *)
    output [3:0]                  LP_CH1_PHY_CA_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_0_R" *)
    input [11:0]                  LP_CH1_PHY_DQ_in_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_0_F" *)
    input [11:0]                  LP_CH1_PHY_DQ_in_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_1_R" *)
    input [11:0]                  LP_CH1_PHY_DQ_in_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_1_F" *)
    input [11:0]                  LP_CH1_PHY_DQ_in_1_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_0_R" *)
    output [11:0]                 LP_CH1_PHY_DQ_out_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_0_F" *)
    output [11:0]                 LP_CH1_PHY_DQ_out_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_1_R" *)
    output [11:0]                 LP_CH1_PHY_DQ_out_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_1_F" *)
    output [11:0]                 LP_CH1_PHY_DQ_out_1_f
  );

  mem_ctrl_ch_top_adapter #(
    .READ_DEPTH(READ_DEPTH),
    .WRITE_DEPTH(WRITE_DEPTH),
    .TICKET_NUM(TICKET_NUM),
    .SUBCH_SEL_BIT(SUBCH_SEL_BIT),
    .STREAM_RD_FIFO_DEPTH(STREAM_RD_FIFO_DEPTH),
    .STREAM_WR_FIFO_DEPTH(STREAM_WR_FIFO_DEPTH),
    .RD_RESP_FIFO_DEPTH(RD_RESP_FIFO_DEPTH),
    .SUBCH_WR_FIFO_DEPTH(SUBCH_WR_FIFO_DEPTH)
  ) u_adapter (
    .clk(clk),
    .rstn(rstn),
    .S_AXI_LP_araddr(S_AXI_LP_araddr),
    .S_AXI_LP_arvalid(S_AXI_LP_arvalid),
    .S_AXI_LP_arready(S_AXI_LP_arready),
    .S_AXI_LP_arid(S_AXI_LP_arid),
    .S_AXI_LP_awaddr(S_AXI_LP_awaddr),
    .S_AXI_LP_awvalid(S_AXI_LP_awvalid),
    .S_AXI_LP_awready(S_AXI_LP_awready),
    .S_AXI_LP_awid(S_AXI_LP_awid),
    .S_AXI_LP_wdata(S_AXI_LP_wdata),
    .S_AXI_LP_wvalid(S_AXI_LP_wvalid),
    .S_AXI_LP_wready(S_AXI_LP_wready),
    .S_AXI_LP_wid(S_AXI_LP_wid),
    .S_AXI_LP_rdata(S_AXI_LP_rdata),
    .S_AXI_LP_rvalid(S_AXI_LP_rvalid),
    .S_AXI_LP_rready(S_AXI_LP_rready),
    .S_AXI_LP_rid(S_AXI_LP_rid),
    .S_AXI_LP_bid(S_AXI_LP_bid),
    .S_AXI_LP_bvalid(S_AXI_LP_bvalid),
    .S_AXI_LP_bready(S_AXI_LP_bready),
    .LP_CH0_PHY_CS(LP_CH0_PHY_CS),
    .LP_CH0_PHY_CA_r(LP_CH0_PHY_CA_r),
    .LP_CH0_PHY_CA_f(LP_CH0_PHY_CA_f),
    .LP_CH0_PHY_DQ_in_0_r(LP_CH0_PHY_DQ_in_0_r),
    .LP_CH0_PHY_DQ_in_0_f(LP_CH0_PHY_DQ_in_0_f),
    .LP_CH0_PHY_DQ_in_1_r(LP_CH0_PHY_DQ_in_1_r),
    .LP_CH0_PHY_DQ_in_1_f(LP_CH0_PHY_DQ_in_1_f),
    .LP_CH0_PHY_DQ_out_0_r(LP_CH0_PHY_DQ_out_0_r),
    .LP_CH0_PHY_DQ_out_0_f(LP_CH0_PHY_DQ_out_0_f),
    .LP_CH0_PHY_DQ_out_1_r(LP_CH0_PHY_DQ_out_1_r),
    .LP_CH0_PHY_DQ_out_1_f(LP_CH0_PHY_DQ_out_1_f),
    .LP_CH1_PHY_CS(LP_CH1_PHY_CS),
    .LP_CH1_PHY_CA_r(LP_CH1_PHY_CA_r),
    .LP_CH1_PHY_CA_f(LP_CH1_PHY_CA_f),
    .LP_CH1_PHY_DQ_in_0_r(LP_CH1_PHY_DQ_in_0_r),
    .LP_CH1_PHY_DQ_in_0_f(LP_CH1_PHY_DQ_in_0_f),
    .LP_CH1_PHY_DQ_in_1_r(LP_CH1_PHY_DQ_in_1_r),
    .LP_CH1_PHY_DQ_in_1_f(LP_CH1_PHY_DQ_in_1_f),
    .LP_CH1_PHY_DQ_out_0_r(LP_CH1_PHY_DQ_out_0_r),
    .LP_CH1_PHY_DQ_out_0_f(LP_CH1_PHY_DQ_out_0_f),
    .LP_CH1_PHY_DQ_out_1_r(LP_CH1_PHY_DQ_out_1_r),
    .LP_CH1_PHY_DQ_out_1_f(LP_CH1_PHY_DQ_out_1_f)
  );
endmodule
