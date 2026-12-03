`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

module mess_ch_runner_adapter (
    input clk,
    input rstn,
    input [11:0] reg_addr,
    input reg_write,
    input [31:0] reg_wdata,
    output [31:0] reg_rdata,
    output ch_valid,
    input ch_ready,
    output ch_write,
    output [31:0] ch_addr,
    output [`STREAM_ID_WIDTH-1:0] ch_id,
    output [255:0] ch_wdata,
    input ch_rvalid,
    input [`STREAM_ID_WIDTH-1:0] ch_rid,
    input [255:0] ch_rdata,
    input [1:0] ch_wr_done
  );

  mess_ch_32B_if mem_ch ();

  assign ch_valid = mem_ch.valid;
  assign mem_ch.ready = ch_ready;
  assign ch_write = mem_ch.write;
  assign ch_addr = mem_ch.addr;
  assign ch_id = mem_ch.id;
  assign ch_wdata = mem_ch.wdata;
  assign mem_ch.rvalid = ch_rvalid;
  assign mem_ch.rid = ch_rid;
  assign mem_ch.rdata = ch_rdata;
  assign mem_ch.wr_done = ch_wr_done;

  mess_ch_runner u_runner (
    .clk(clk),
    .rstn(rstn),
    .reg_addr(reg_addr),
    .reg_write(reg_write),
    .reg_wdata(reg_wdata),
    .reg_rdata(reg_rdata),
    .mem_ch(mem_ch)
  );
endmodule
