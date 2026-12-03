`timescale 1ns / 1ps

// Control words sent to one pseudo-channel
interface ctrl_axis_if #(
  parameter int DATA_WIDTH = 72
);
  logic [DATA_WIDTH-1:0] data;
  logic valid;
  logic ready;

  modport receiver (
    input data, valid,
    output ready
  );
  modport sender (
    output data, valid,
    input ready
  );
endinterface
