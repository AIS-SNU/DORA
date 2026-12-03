`timescale 1ns / 1ps

module ctrl_axis_cdc #(
  parameter DATA_WIDTH = 32,
  parameter ADDR_BITS = 4
)(
  input                     slow_clk,
  input                     fast_clk,
  input                     rstn,
  // Upstream (slow_clk domain)
  input [DATA_WIDTH-1:0]    s_data,
  output                    s_ready,
  input                     s_valid,
  // Downstream (fast_clk domain)
  output [DATA_WIDTH-1:0]   m_data,
  input                     m_ready,
  output                    m_valid
);
  localparam DEPTH = (1 << ADDR_BITS);

  reg [DATA_WIDTH-1:0] fifo [0:DEPTH-1];
  reg [ADDR_BITS:0]    wbin;
  reg [ADDR_BITS:0]    wgray;
  reg [ADDR_BITS:0]    rbin;
  reg [ADDR_BITS:0]    rgray;
  reg [ADDR_BITS:0]    rgray_s1;
  reg [ADDR_BITS:0]    rgray_s2;
  reg [ADDR_BITS:0]    wgray_s1;
  reg [ADDR_BITS:0]    wgray_s2;

  wire                 wpush;
  wire                 rpop;
  wire [ADDR_BITS:0]   wbin_plus1;
  wire [ADDR_BITS:0]   wbin_next;
  wire [ADDR_BITS:0]   wgray_next;
  wire [ADDR_BITS:0]   rbin_next;
  wire [ADDR_BITS:0]   rgray_next;
  wire [ADDR_BITS:0]   full_gray;

  function [ADDR_BITS:0] bin2gray;
    input [ADDR_BITS:0] bin;
    begin
      bin2gray = (bin >> 1) ^ bin;
    end
  endfunction

  assign wbin_plus1 = wbin + {{ADDR_BITS{1'b0}}, 1'b1};
  assign wpush = s_valid && s_ready;
  assign rpop = m_valid && m_ready;
  assign wbin_next = wbin + {{ADDR_BITS{1'b0}}, wpush};
  assign rbin_next = rbin + {{ADDR_BITS{1'b0}}, rpop};
  assign wgray_next = bin2gray(wbin_next);
  assign rgray_next = bin2gray(rbin_next);
  assign full_gray = {~rgray_s2[ADDR_BITS:ADDR_BITS-1], rgray_s2[ADDR_BITS-2:0]};

  assign s_ready = (bin2gray(wbin_plus1) != full_gray);
  assign m_valid = (rgray != wgray_s2);
  assign m_data = fifo[rbin[ADDR_BITS-1:0]];

  always @(posedge slow_clk or negedge rstn) begin
    if (~rstn) begin
      wbin <= {(ADDR_BITS+1){1'b0}};
      wgray <= {(ADDR_BITS+1){1'b0}};
      rgray_s1 <= {(ADDR_BITS+1){1'b0}};
      rgray_s2 <= {(ADDR_BITS+1){1'b0}};
    end
    else begin
      rgray_s1 <= rgray;
      rgray_s2 <= rgray_s1;
      if (wpush) begin
        fifo[wbin[ADDR_BITS-1:0]] <= s_data;
        wbin <= wbin_next;
        wgray <= wgray_next;
      end
    end
  end

  always @(posedge fast_clk or negedge rstn) begin
    if (~rstn) begin
      rbin <= {(ADDR_BITS+1){1'b0}};
      rgray <= {(ADDR_BITS+1){1'b0}};
      wgray_s1 <= {(ADDR_BITS+1){1'b0}};
      wgray_s2 <= {(ADDR_BITS+1){1'b0}};
    end
    else begin
      wgray_s1 <= wgray;
      wgray_s2 <= wgray_s1;
      if (rpop) begin
        rbin <= rbin_next;
        rgray <= rgray_next;
      end
    end
  end
endmodule
