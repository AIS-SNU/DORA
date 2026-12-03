`include "mess_axi_ctrl.v"
`timescale 1ns / 1ps

// Flat Verilog ports for Vivado IP Integrator
module mess_ch_wrapper (
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk, ASSOCIATED_BUSIF S_AXI_CTRL, ASSOCIATED_RESET rstn" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    input          clk,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME rstn, POLARITY ACTIVE_LOW" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 rstn RST" *)
    input          rstn,

    // AXI4-Lite control/status slave
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_CTRL, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 16, HAS_BURST 0, HAS_LOCK 0, HAS_PROT 1, HAS_CACHE 0, HAS_QOS 0, HAS_REGION 0, SUPPORTS_NARROW_BURST 0" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWADDR" *)
    input  [15:0]  S_AXI_CTRL_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWPROT" *)
    input  [2:0]   S_AXI_CTRL_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWVALID" *)
    input          S_AXI_CTRL_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWREADY" *)
    output         S_AXI_CTRL_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WDATA" *)
    input  [31:0]  S_AXI_CTRL_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WSTRB" *)
    input  [3:0]   S_AXI_CTRL_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WVALID" *)
    input          S_AXI_CTRL_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WREADY" *)
    output         S_AXI_CTRL_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL BRESP" *)
    output [1:0]   S_AXI_CTRL_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL BVALID" *)
    output         S_AXI_CTRL_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL BREADY" *)
    input          S_AXI_CTRL_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARADDR" *)
    input  [15:0]  S_AXI_CTRL_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARPROT" *)
    input  [2:0]   S_AXI_CTRL_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARVALID" *)
    input          S_AXI_CTRL_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARREADY" *)
    output         S_AXI_CTRL_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RDATA" *)
    output [31:0]  S_AXI_CTRL_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RRESP" *)
    output [1:0]   S_AXI_CTRL_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RVALID" *)
    output         S_AXI_CTRL_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RREADY" *)
    input          S_AXI_CTRL_rready,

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

  wire [11:0] reg_addr;
  wire reg_write;
  wire [31:0] reg_wdata, reg_rdata;

  mess_axi_ctrl u_ctrl (
    .clk(clk),
    .rstn(rstn),
    .S_AXI_CTRL_awaddr(S_AXI_CTRL_awaddr),
    .S_AXI_CTRL_awprot(S_AXI_CTRL_awprot),
    .S_AXI_CTRL_awvalid(S_AXI_CTRL_awvalid),
    .S_AXI_CTRL_awready(S_AXI_CTRL_awready),
    .S_AXI_CTRL_wdata(S_AXI_CTRL_wdata),
    .S_AXI_CTRL_wstrb(S_AXI_CTRL_wstrb),
    .S_AXI_CTRL_wvalid(S_AXI_CTRL_wvalid),
    .S_AXI_CTRL_wready(S_AXI_CTRL_wready),
    .S_AXI_CTRL_bresp(S_AXI_CTRL_bresp),
    .S_AXI_CTRL_bvalid(S_AXI_CTRL_bvalid),
    .S_AXI_CTRL_bready(S_AXI_CTRL_bready),
    .S_AXI_CTRL_araddr(S_AXI_CTRL_araddr),
    .S_AXI_CTRL_arprot(S_AXI_CTRL_arprot),
    .S_AXI_CTRL_arvalid(S_AXI_CTRL_arvalid),
    .S_AXI_CTRL_arready(S_AXI_CTRL_arready),
    .S_AXI_CTRL_rdata(S_AXI_CTRL_rdata),
    .S_AXI_CTRL_rresp(S_AXI_CTRL_rresp),
    .S_AXI_CTRL_rvalid(S_AXI_CTRL_rvalid),
    .S_AXI_CTRL_rready(S_AXI_CTRL_rready),
    .reg_addr(reg_addr),
    .reg_write(reg_write),
    .reg_wdata(reg_wdata),
    .reg_rdata(reg_rdata)
  );

  mess_ch_datapath u_datapath (
    .clk(clk), .rstn(rstn),
    .reg_addr(reg_addr), .reg_write(reg_write),
    .reg_wdata(reg_wdata), .reg_rdata(reg_rdata),
    .phy_cs({LP_CH1_PHY_CS, LP_CH0_PHY_CS}),
    .phy_ca_r({LP_CH1_PHY_CA_r, LP_CH0_PHY_CA_r}),
    .phy_ca_f({LP_CH1_PHY_CA_f, LP_CH0_PHY_CA_f}),
    .phy_read_dq({LP_CH1_PHY_DQ_in_1_f, LP_CH1_PHY_DQ_in_1_r, LP_CH1_PHY_DQ_in_0_f, LP_CH1_PHY_DQ_in_0_r, LP_CH0_PHY_DQ_in_1_f, LP_CH0_PHY_DQ_in_1_r, LP_CH0_PHY_DQ_in_0_f, LP_CH0_PHY_DQ_in_0_r}),
    .phy_write_dq({LP_CH1_PHY_DQ_out_1_f, LP_CH1_PHY_DQ_out_1_r, LP_CH1_PHY_DQ_out_0_f, LP_CH1_PHY_DQ_out_0_r, LP_CH0_PHY_DQ_out_1_f, LP_CH0_PHY_DQ_out_1_r, LP_CH0_PHY_DQ_out_0_f, LP_CH0_PHY_DQ_out_0_r})
  );
endmodule
