`timescale 1ns / 1ps

// BRAM data signals are named from the master's point of view
interface bram_if #(
  parameter int ADDR_WIDTH = 6,
  parameter int DATA_WIDTH = 256
);
  logic clk;
  logic [ADDR_WIDTH-1:0] addr;
  logic [DATA_WIDTH-1:0] wdata;
  logic [DATA_WIDTH-1:0] rdata;
  logic we;
  logic en;

  modport master (
    output clk, addr, wdata, we, en,
    input rdata
  );
  modport memory (
    input clk, addr, wdata, we, en,
    output rdata
  );
endinterface
