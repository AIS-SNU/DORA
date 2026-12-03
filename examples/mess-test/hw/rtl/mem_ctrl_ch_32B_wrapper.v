`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

module mem_ctrl_ch_32B_wrapper (
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk, ASSOCIATED_BUSIF MESS_CH_32B:LPDDR6_PHY, ASSOCIATED_RESET rstn" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    input          clk,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME rstn, POLARITY ACTIVE_LOW" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 rstn RST" *)
    input          rstn,

    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_VALID" *)
    input ch_valid,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_READY" *)
    output ch_ready,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_WRITE" *)
    input ch_write,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_ADDR" *)
    input [31:0] ch_addr,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_ID" *)
    input [`STREAM_ID_WIDTH-1:0] ch_id,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_WDATA" *)
    input [255:0] ch_wdata,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_RVALID" *)
    output ch_rvalid,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_RID" *)
    output [`STREAM_ID_WIDTH-1:0] ch_rid,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_RDATA" *)
    output [255:0] ch_rdata,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_WR_DONE" *)
    output [1:0] ch_wr_done,

    // LPDDR6 SubChannel 0 PHY
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CS" *)
    output         LP_CH0_PHY_CS,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CA_R" *)
    output [3:0]   LP_CH0_PHY_CA_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CA_F" *)
    output [3:0]   LP_CH0_PHY_CA_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_0_R" *)
    input  [11:0]  LP_CH0_PHY_DQ_in_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_0_F" *)
    input  [11:0]  LP_CH0_PHY_DQ_in_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_1_R" *)
    input  [11:0]  LP_CH0_PHY_DQ_in_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_1_F" *)
    input  [11:0]  LP_CH0_PHY_DQ_in_1_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_0_R" *)
    output [11:0]  LP_CH0_PHY_DQ_out_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_0_F" *)
    output [11:0]  LP_CH0_PHY_DQ_out_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_1_R" *)
    output [11:0]  LP_CH0_PHY_DQ_out_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_1_F" *)
    output [11:0]  LP_CH0_PHY_DQ_out_1_f,

    // LPDDR6 SubChannel 1 PHY
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CS" *)
    output         LP_CH1_PHY_CS,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CA_R" *)
    output [3:0]   LP_CH1_PHY_CA_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CA_F" *)
    output [3:0]   LP_CH1_PHY_CA_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_0_R" *)
    input  [11:0]  LP_CH1_PHY_DQ_in_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_0_F" *)
    input  [11:0]  LP_CH1_PHY_DQ_in_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_1_R" *)
    input  [11:0]  LP_CH1_PHY_DQ_in_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_1_F" *)
    input  [11:0]  LP_CH1_PHY_DQ_in_1_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_0_R" *)
    output [11:0]  LP_CH1_PHY_DQ_out_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_0_F" *)
    output [11:0]  LP_CH1_PHY_DQ_out_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_1_R" *)
    output [11:0]  LP_CH1_PHY_DQ_out_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_1_F" *)
    output [11:0]  LP_CH1_PHY_DQ_out_1_f
  );

  mem_ctrl_ch_32B_adapter u_adapter (
    .clk(clk),
    .rstn(rstn),
    .ch_valid(ch_valid),
    .ch_ready(ch_ready),
    .ch_write(ch_write),
    .ch_addr(ch_addr),
    .ch_id(ch_id),
    .ch_wdata(ch_wdata),
    .ch_rvalid(ch_rvalid),
    .ch_rid(ch_rid),
    .ch_rdata(ch_rdata),
    .ch_wr_done(ch_wr_done),
    .phy_cs({LP_CH1_PHY_CS, LP_CH0_PHY_CS}),
    .phy_ca_r({LP_CH1_PHY_CA_r, LP_CH0_PHY_CA_r}),
    .phy_ca_f({LP_CH1_PHY_CA_f, LP_CH0_PHY_CA_f}),
    .phy_read_dq({LP_CH1_PHY_DQ_in_1_f, LP_CH1_PHY_DQ_in_1_r, LP_CH1_PHY_DQ_in_0_f, LP_CH1_PHY_DQ_in_0_r, LP_CH0_PHY_DQ_in_1_f, LP_CH0_PHY_DQ_in_1_r, LP_CH0_PHY_DQ_in_0_f, LP_CH0_PHY_DQ_in_0_r}),
    .phy_write_dq({LP_CH1_PHY_DQ_out_1_f, LP_CH1_PHY_DQ_out_1_r, LP_CH1_PHY_DQ_out_0_f, LP_CH1_PHY_DQ_out_0_r, LP_CH0_PHY_DQ_out_1_f, LP_CH0_PHY_DQ_out_1_r, LP_CH0_PHY_DQ_out_0_f, LP_CH0_PHY_DQ_out_0_r})
  );
endmodule
