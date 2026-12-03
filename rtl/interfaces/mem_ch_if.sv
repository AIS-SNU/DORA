`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// One 64-byte-aligned address per block. W and R each transfer the low then high
// 256-bit beat. A write completes once, after both subchannel writes finish
interface mem_ch_if;
  wire [39:0] araddr, awaddr;
  wire [`STREAM_ID_WIDTH-1:0] arid, awid, wid, rid;
  wire [255:0] wdata, rdata;
  wire arvalid, arready, awvalid, awready;
  wire wvalid, wready, rvalid, rready;
  wire [7:0] bid;
  wire bvalid, bready;

  modport master (
    output araddr, arid, arvalid, awaddr, awid, awvalid, wdata, wid, wvalid, rready, bready,
    input arready, awready, wready, rdata, rid, rvalid, bid, bvalid
  );

  modport slave (
    input araddr, arid, arvalid, awaddr, awid, awvalid, wdata, wid, wvalid, rready, bready,
    output arready, awready, wready, rdata, rid, rvalid, bid, bvalid
  );
endinterface
