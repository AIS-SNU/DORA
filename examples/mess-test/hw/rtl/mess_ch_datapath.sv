`timescale 1ns / 1ps

module mess_ch_datapath (
    input logic clk,
    input logic rstn,
    input logic [11:0] reg_addr,
    input logic reg_write,
    input logic [31:0] reg_wdata,
    output logic [31:0] reg_rdata,
    output logic [1:0] phy_cs,
    output logic [1:0][3:0] phy_ca_r, phy_ca_f,
    input logic [1:0][47:0] phy_read_dq,
    output logic [1:0][47:0] phy_write_dq
  );

  mess_ch_32B_if mem_ch ();
  lp_phy_subch_if phy [0:1] ();

  mess_ch_runner u_runner (
    .clk(clk), .rstn(rstn),
    .reg_addr(reg_addr), .reg_write(reg_write),
    .reg_wdata(reg_wdata), .reg_rdata(reg_rdata),
    .mem_ch(mem_ch)
  );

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
