`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

module mess_ch_runner_wrapper (
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk, ASSOCIATED_BUSIF MESS_CH_32B, ASSOCIATED_RESET rstn" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    input          clk,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME rstn, POLARITY ACTIVE_LOW" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 rstn RST" *)
    input          rstn,

    input [11:0] reg_addr,
    input reg_write,
    input [31:0] reg_wdata,
    output [31:0] reg_rdata,

    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_VALID" *)
    output ch_valid,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_READY" *)
    input ch_ready,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_WRITE" *)
    output ch_write,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_ADDR" *)
    output [31:0] ch_addr,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_ID" *)
    output [`STREAM_ID_WIDTH-1:0] ch_id,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_WDATA" *)
    output [255:0] ch_wdata,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_RVALID" *)
    input ch_rvalid,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_RID" *)
    input [`STREAM_ID_WIDTH-1:0] ch_rid,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_RDATA" *)
    input [255:0] ch_rdata,
    (* X_INTERFACE_INFO = "dora.org:interface:mess_ch_32b:1.0 MESS_CH_32B MESS_WR_DONE" *)
    input [1:0] ch_wr_done
  );

  mess_ch_runner_adapter u_adapter (
    .clk(clk),
    .rstn(rstn),
    .reg_addr(reg_addr),
    .reg_write(reg_write),
    .reg_wdata(reg_wdata),
    .reg_rdata(reg_rdata),
    .ch_valid(ch_valid),
    .ch_ready(ch_ready),
    .ch_write(ch_write),
    .ch_addr(ch_addr),
    .ch_id(ch_id),
    .ch_wdata(ch_wdata),
    .ch_rvalid(ch_rvalid),
    .ch_rid(ch_rid),
    .ch_rdata(ch_rdata),
    .ch_wr_done(ch_wr_done)
  );
endmodule
