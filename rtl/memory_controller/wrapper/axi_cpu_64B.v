`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Vivado wrapper for fixed 64B CPU AXI accesses

module axi_cpu_64B #(
    parameter WR_ADDR_FIFO_DEPTH = 2 // Queued CPU write addresses and IDs
  )(
    // System signals
    input                         clk,
    input                         rstn,

    // CPU AXI interface
    input [32:0]                  S_AXI_LP_araddr,
    input [1:0]                   S_AXI_LP_arburst,
    input [7:0]                   S_AXI_LP_arlen,
    input [2:0]                   S_AXI_LP_arsize,
    input                         S_AXI_LP_arvalid,
    input [3:0]                   S_AXI_LP_arid,
    output                        S_AXI_LP_arready,

    input [32:0]                  S_AXI_LP_awaddr,
    input                         S_AXI_LP_awvalid,
    input [3:0]                   S_AXI_LP_awid,
    output                        S_AXI_LP_awready,
    input [1:0]                   S_AXI_LP_awburst,
    input [7:0]                   S_AXI_LP_awlen,
    input [2:0]                   S_AXI_LP_awsize,

    input [255:0]                 S_AXI_LP_wdata,
    input                         S_AXI_LP_wvalid,
    output                        S_AXI_LP_wready,
    input [31:0]                  S_AXI_LP_wstrb,
    input                         S_AXI_LP_wlast,

    output [255:0]                S_AXI_LP_rdata,
    output                        S_AXI_LP_rvalid,
    output [1:0]                  S_AXI_LP_rresp,
    output                        S_AXI_LP_rlast,
    output [3:0]                  S_AXI_LP_rid,
    input                         S_AXI_LP_rready,

    output [3:0]                  S_AXI_LP_bid,
    output [1:0]                  S_AXI_LP_bresp,
    output                        S_AXI_LP_bvalid,
    input                         S_AXI_LP_bready,

    // One write completion per 64-byte block
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXIS_B, HAS_TREADY 1" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_B TDATA" *)
    input [7:0]                   M_AXI_LP_bid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_B TVALID" *)
    input                         M_AXI_LP_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 S_AXIS_B TREADY" *)
    output                        M_AXI_LP_bready,

    // 64-byte block addresses and 256-bit data beats
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_AR, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AR TDATA" *)
    output [39:0]                 M_AXI_LP_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AR TVALID" *)
    output                        M_AXI_LP_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AR TREADY" *)
    input                         M_AXI_LP_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AR TUSER" *)
    output [`STREAM_ID_WIDTH-1:0] M_AXI_LP_arid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_AW, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AW TDATA" *)
    output [39:0]                 M_AXI_LP_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AW TVALID" *)
    output                        M_AXI_LP_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AW TREADY" *)
    input                         M_AXI_LP_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_AW TUSER" *)
    output [`STREAM_ID_WIDTH-1:0] M_AXI_LP_awid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_W, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_W TDATA" *)
    output [255:0]                M_AXI_LP_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_W TVALID" *)
    output                        M_AXI_LP_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_W TREADY" *)
    input                         M_AXI_LP_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_W TUSER" *)
    output [`STREAM_ID_WIDTH-1:0] M_AXI_LP_wid,

    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME M_AXIS_R, HAS_TREADY 1, HAS_TUSER 1, TUSER_WIDTH 4" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_R TDATA" *)
    input [255:0]                 M_AXI_LP_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_R TVALID" *)
    input                         M_AXI_LP_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_R TREADY" *)
    output                        M_AXI_LP_rready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 M_AXIS_R TUSER" *)
    input [`STREAM_ID_WIDTH-1:0]  M_AXI_LP_rid
  );

  mem_ch_if mem_ch ();

  assign M_AXI_LP_araddr = mem_ch.araddr;
  assign M_AXI_LP_arvalid = mem_ch.arvalid;
  assign mem_ch.arready = M_AXI_LP_arready;
  assign M_AXI_LP_arid = mem_ch.arid;

  assign M_AXI_LP_awaddr = mem_ch.awaddr;
  assign M_AXI_LP_awvalid = mem_ch.awvalid;
  assign mem_ch.awready = M_AXI_LP_awready;
  assign M_AXI_LP_awid = mem_ch.awid;

  assign M_AXI_LP_wdata = mem_ch.wdata;
  assign M_AXI_LP_wvalid = mem_ch.wvalid;
  assign mem_ch.wready = M_AXI_LP_wready;
  assign M_AXI_LP_wid = mem_ch.wid;

  assign mem_ch.rdata = M_AXI_LP_rdata;
  assign mem_ch.rvalid = M_AXI_LP_rvalid;
  assign M_AXI_LP_rready = mem_ch.rready;
  assign mem_ch.rid = M_AXI_LP_rid;

  assign mem_ch.bid = M_AXI_LP_bid;
  assign mem_ch.bvalid = M_AXI_LP_bvalid;
  assign M_AXI_LP_bready = mem_ch.bready;

  axi_cpu_64B_adapter #(
    .WR_ADDR_FIFO_DEPTH(WR_ADDR_FIFO_DEPTH)
  ) u_core (
    .clk(clk),
    .rstn(rstn),
    .S_AXI_LP_araddr(S_AXI_LP_araddr),
    .S_AXI_LP_arburst(S_AXI_LP_arburst),
    .S_AXI_LP_arlen(S_AXI_LP_arlen),
    .S_AXI_LP_arsize(S_AXI_LP_arsize),
    .S_AXI_LP_arvalid(S_AXI_LP_arvalid),
    .S_AXI_LP_arid(S_AXI_LP_arid),
    .S_AXI_LP_arready(S_AXI_LP_arready),
    .S_AXI_LP_awaddr(S_AXI_LP_awaddr),
    .S_AXI_LP_awvalid(S_AXI_LP_awvalid),
    .S_AXI_LP_awid(S_AXI_LP_awid),
    .S_AXI_LP_awready(S_AXI_LP_awready),
    .S_AXI_LP_awburst(S_AXI_LP_awburst),
    .S_AXI_LP_awlen(S_AXI_LP_awlen),
    .S_AXI_LP_awsize(S_AXI_LP_awsize),
    .S_AXI_LP_wdata(S_AXI_LP_wdata),
    .S_AXI_LP_wvalid(S_AXI_LP_wvalid),
    .S_AXI_LP_wready(S_AXI_LP_wready),
    .S_AXI_LP_wstrb(S_AXI_LP_wstrb),
    .S_AXI_LP_wlast(S_AXI_LP_wlast),
    .S_AXI_LP_rdata(S_AXI_LP_rdata),
    .S_AXI_LP_rvalid(S_AXI_LP_rvalid),
    .S_AXI_LP_rresp(S_AXI_LP_rresp),
    .S_AXI_LP_rlast(S_AXI_LP_rlast),
    .S_AXI_LP_rid(S_AXI_LP_rid),
    .S_AXI_LP_rready(S_AXI_LP_rready),
    .S_AXI_LP_bid(S_AXI_LP_bid),
    .S_AXI_LP_bresp(S_AXI_LP_bresp),
    .S_AXI_LP_bvalid(S_AXI_LP_bvalid),
    .S_AXI_LP_bready(S_AXI_LP_bready),
    .mem_ch(mem_ch)
  );
endmodule
