`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

module mem_ctrl_ch_32B_adapter (
    input clk,
    input rstn,
    input ch_valid,
    output ch_ready,
    input ch_write,
    input [31:0] ch_addr,
    input [`STREAM_ID_WIDTH-1:0] ch_id,
    input [255:0] ch_wdata,
    output ch_rvalid,
    output [`STREAM_ID_WIDTH-1:0] ch_rid,
    output [255:0] ch_rdata,
    output [1:0] ch_wr_done,
    output logic [1:0] phy_cs,
    output logic [1:0][3:0] phy_ca_r, phy_ca_f,
    input logic [1:0][47:0] phy_read_dq,
    output logic [1:0][47:0] phy_write_dq
  );

  mess_ch_32B_if mem_ch ();
  lp_phy_subch_if phy [0:1] ();

  assign mem_ch.valid = ch_valid;
  assign ch_ready = mem_ch.ready;
  assign mem_ch.write = ch_write;
  assign mem_ch.addr = ch_addr;
  assign mem_ch.id = ch_id;
  assign mem_ch.wdata = ch_wdata;
  assign ch_rvalid = mem_ch.rvalid;
  assign ch_rid = mem_ch.rid;
  assign ch_rdata = mem_ch.rdata;
  assign ch_wr_done = mem_ch.wr_done;

  mem_ctrl_ch_32B u_channel (
    .clk(clk), .rstn(rstn), .mem_ch(mem_ch), .lp_subch_phy(phy)
  );

  for (genvar sc = 0; sc < 2; sc++) begin : g_phy
    assign phy_cs[sc] = phy[sc].cs;
    assign phy_ca_r[sc] = phy[sc].ca_r;
    assign phy_ca_f[sc] = phy[sc].ca_f;
    assign phy_write_dq[sc] = phy[sc].write_dq;
    assign phy[sc].read_dq = phy_read_dq[sc];
  end
endmodule
