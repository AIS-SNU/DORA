`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Transactions between the interleaver and one LPDDR6 subchannel controller
interface mem_subch_if;
  logic [31:0] araddr, awaddr;
  logic [`STREAM_ID_WIDTH-1:0] arid, awid, wid, rid;
  logic [255:0] wdata, rdata;
  logic arvalid, arready, awvalid, awready;
  logic wvalid, wready, rvalid, rready;
  logic [`STREAM_NUM-1:0] rd_resp_en;  // Streams eligible to return read data

  // The interleaver captures every write completion on this subchannel
  logic [7:0] bid;
  logic bvalid;

  modport master (
    output araddr, arid, arvalid, awaddr, awid, awvalid, wdata, wid, wvalid, rready, rd_resp_en,
    input arready, awready, wready, rdata, rid, rvalid, bid, bvalid
  );

  modport slave (
    input araddr, arid, arvalid, awaddr, awid, awvalid, wdata, wid, wvalid, rready, rd_resp_en,
    output arready, awready, wready, rdata, rid, rvalid, bid, bvalid
  );
endinterface
