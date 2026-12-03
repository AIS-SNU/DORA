`timescale 1ns / 1ps

module bram_sim #(
  parameter ADDR_WIDTH = 6,
  parameter DATA_WIDTH = 256
)(
  input                             clk_a,
  input                             en_a,
  input                             we_a,
  input [ADDR_WIDTH-1:0]            addr_a,
  input [DATA_WIDTH-1:0]            din_a,
  output reg [DATA_WIDTH-1:0]       dout_a,
  input                             clk_b,
  input                             en_b,
  input                             we_b,
  input [ADDR_WIDTH-1:0]            addr_b,
  input [DATA_WIDTH-1:0]            din_b,
  output reg [DATA_WIDTH-1:0]       dout_b
);
  localparam integer MEM_DEPTH = 1<<ADDR_WIDTH;
  reg [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];
  reg [DATA_WIDTH-1:0] dout_b_pre;
  integer idx;
  initial begin
    for (idx = 0; idx < MEM_DEPTH; idx = idx + 1) begin
      mem[idx] = {DATA_WIDTH{1'b0}};
    end
  end

  // The frontend reads in one clock
  always @(posedge clk_a) begin
    if (en_a) begin
      dout_a <= mem[addr_a];
      if (we_a) begin
        mem[addr_a] <= din_a;
      end
    end
  end

  // The PHY write pipeline expects two enabled BRAM clocks
  always @(posedge clk_b) begin
    if (en_b) begin
      dout_b_pre <= mem[addr_b];
      dout_b <= dout_b_pre;
      if (we_b) begin
        mem[addr_b] <= din_b;
      end
    end
  end
endmodule
