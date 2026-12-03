`timescale 1ns / 1ps

package tb_address_pkg;
  localparam BLOCKS = 128;
  localparam SETUP_BLOCKS = 32;

  // Vary channel, bank, row and column independently
  function automatic logic [32:0] block_addr(input int index);
    logic [32:0] addr;
    addr = 0;
    addr[6] = index[0];
    addr[15:13] = index[3:1];
    addr[17:16] = index[5:4];
    addr[7] = index[6];
    return addr;
  endfunction

  function automatic int block_index(input logic [32:0] addr);
    return int'({addr[7], addr[17:16], addr[15:13], addr[6]});
  endfunction
endpackage

interface tb_axi_if;
  logic [32:0] awaddr, araddr;
  logic [3:0] awid, arid, rid, bid;
  logic [255:0] wdata, rdata;
  logic [1:0] rresp, bresp;
  logic awvalid, awready, wvalid, wready, wlast;
  logic arvalid, arready, rvalid, rready, rlast, bvalid, bready;
endinterface

interface tb_traffic_state_if;
  import tb_address_pkg::*;
  int read_pct, ops, seed;
  bit check_integrity;
  bit [BLOCKS-1:0] written, writing, reading;
  int aw_count, ar_count, b_count, r_count, compared;
  int peak_outstanding, r_stall_cycles, b_stall_cycles;
  logic [15:0] dfi_reads, dfi_writes;
endinterface
