`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// One request per handshake; each response is consumed when asserted
interface mess_ch_32B_if;
  logic valid, ready, write;
  logic [31:0] addr;
  logic [255:0] wdata, rdata;
  logic [`STREAM_ID_WIDTH-1:0] id, rid;
  logic rvalid;
  logic [1:0] wr_done;

  modport master (
    output valid, write, addr, id, wdata,
    input ready, rvalid, rid, rdata, wr_done
  );

  modport slave (
    input valid, write, addr, id, wdata,
    output ready, rvalid, rid, rdata, wr_done
  );
endinterface
