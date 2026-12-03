`timescale 1ns / 1ps

// Each CPU access is 64B aligned: two 32B INCR beats (AxLEN = 1, AxSIZE = 5)
// Writes use all byte lanes and assert WLAST on the second beat
module axi_cpu_64B_adapter #(
    parameter WR_ADDR_FIFO_DEPTH = 2 // Queued CPU write addresses and IDs
  )(
    // System signals
    input                         clk,
    input                         rstn,

    // CPU AXI interface
    input [32:0]                  S_AXI_LP_araddr,
    input [1:0]                   S_AXI_LP_arburst,
    input [7:0]                   S_AXI_LP_arlen,
    input [2:0]                   S_AXI_LP_arsize,
    input                         S_AXI_LP_arvalid,
    input [3:0]                   S_AXI_LP_arid,
    output                        S_AXI_LP_arready,

    input [32:0]                  S_AXI_LP_awaddr,
    input                         S_AXI_LP_awvalid,
    input [3:0]                   S_AXI_LP_awid,
    output                        S_AXI_LP_awready,
    input [1:0]                   S_AXI_LP_awburst,
    input [7:0]                   S_AXI_LP_awlen,
    input [2:0]                   S_AXI_LP_awsize,

    input [255:0]                 S_AXI_LP_wdata,
    input                         S_AXI_LP_wvalid,
    output                        S_AXI_LP_wready,
    input [31:0]                  S_AXI_LP_wstrb,
    input                         S_AXI_LP_wlast,

    output [255:0]                S_AXI_LP_rdata,
    output                        S_AXI_LP_rvalid,
    output [1:0]                  S_AXI_LP_rresp,
    output                        S_AXI_LP_rlast,
    output [3:0]                  S_AXI_LP_rid,
    input                         S_AXI_LP_rready,

    output [3:0]                  S_AXI_LP_bid,
    output [1:0]                  S_AXI_LP_bresp,
    output                        S_AXI_LP_bvalid,
    input                         S_AXI_LP_bready,

    mem_ch_if.master              mem_ch
  );

  //----------- Read address ---------------------------------------------------------------------
  logic r_arvalid;
  logic [32:6] r_araddr;
  logic [3:0] r_arid;

  assign S_AXI_LP_arready = !r_arvalid || mem_ch.arready;
  assign mem_ch.arvalid = r_arvalid;
  assign mem_ch.araddr = {7'b0, r_araddr, 6'b0};
  assign mem_ch.arid = r_arid;

  // Target signals: r_arvalid, r_araddr, r_arid hold one 64B read request until mem_ch accepts it
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_arvalid <= 0;
      r_araddr <= 0;
      r_arid <= 0;
    end
    else if (S_AXI_LP_arready) begin
      r_arvalid <= S_AXI_LP_arvalid;
      if (S_AXI_LP_arvalid) begin
        r_araddr <= S_AXI_LP_araddr[32:6];
        r_arid <= S_AXI_LP_arid;
      end
    end
  end

  //----------- Read data ------------------------------------------------------------------------
  logic r_rd_second_beat;
  wire w_ch_r_handshake;

  assign mem_ch.rready = S_AXI_LP_rready;
  assign S_AXI_LP_rvalid = mem_ch.rvalid;
  assign S_AXI_LP_rdata = mem_ch.rdata;
  assign S_AXI_LP_rid = mem_ch.rid;
  assign S_AXI_LP_rresp = 2'b00;
  assign S_AXI_LP_rlast = r_rd_second_beat;
  assign w_ch_r_handshake = mem_ch.rvalid && mem_ch.rready;

  // Target signal: r_rd_second_beat marks the upper 32B. mem_ch returns both beats of a read consecutively
  always_ff @(posedge clk) begin
    if (!rstn) r_rd_second_beat <= 0;
    else if (w_ch_r_handshake) r_rd_second_beat <= !r_rd_second_beat;
  end

  //----------- Write address FIFO ---------------------------------------------------------------
  localparam WR_FIFO_AW = (WR_ADDR_FIFO_DEPTH > 1) ? $clog2(WR_ADDR_FIFO_DEPTH) : 1;
  localparam WR_FIFO_COUNT_WIDTH = $clog2(WR_ADDR_FIFO_DEPTH + 1);
  localparam [WR_FIFO_AW-1:0] WR_FIFO_LAST = WR_FIFO_AW'(WR_ADDR_FIFO_DEPTH - 1);

  (* ram_style = "distributed" *) logic [32:6] r_wr_fifo_addr[0:WR_ADDR_FIFO_DEPTH-1];
  (* ram_style = "distributed" *) logic [3:0] r_wr_fifo_id[0:WR_ADDR_FIFO_DEPTH-1];
  logic [WR_FIFO_AW-1:0] r_wr_fifo_head, r_wr_fifo_tail;
  logic [WR_FIFO_COUNT_WIDTH-1:0] r_wr_fifo_count;
  wire w_cpu_aw_handshake;
  wire w_wr_fifo_pop;

  assign S_AXI_LP_awready = r_wr_fifo_count < WR_FIFO_COUNT_WIDTH'(WR_ADDR_FIFO_DEPTH);
  assign w_cpu_aw_handshake = S_AXI_LP_awvalid && S_AXI_LP_awready;

  // Target signals: r_wr_fifo_addr and r_wr_fifo_id supply the address and ID for both write beats
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_wr_fifo_head <= 0;
      r_wr_fifo_tail <= 0;
      r_wr_fifo_count <= 0;
    end
    else begin
      if (w_cpu_aw_handshake) begin
        r_wr_fifo_addr[r_wr_fifo_tail] <= S_AXI_LP_awaddr[32:6];
        r_wr_fifo_id[r_wr_fifo_tail] <= S_AXI_LP_awid;
        r_wr_fifo_tail <= (r_wr_fifo_tail == WR_FIFO_LAST) ? 0 : r_wr_fifo_tail + 1'b1;
      end
      if (w_wr_fifo_pop) r_wr_fifo_head <= (r_wr_fifo_head == WR_FIFO_LAST) ? 0 : r_wr_fifo_head + 1'b1;
      r_wr_fifo_count <= r_wr_fifo_count + WR_FIFO_COUNT_WIDTH'(w_cpu_aw_handshake) - WR_FIFO_COUNT_WIDTH'(w_wr_fifo_pop);
    end
  end

  //----------- Write address and data -----------------------------------------------------------
  logic r_wr_aw_sent, r_wr_first_w_sent;
  wire w_ch_aw_handshake, w_ch_w_handshake;
  wire w_wr_data_en;

  assign mem_ch.awvalid = (r_wr_fifo_count != 0) && !r_wr_aw_sent;
  assign mem_ch.awaddr = {7'b0, r_wr_fifo_addr[r_wr_fifo_head], 6'b0};
  assign mem_ch.awid = r_wr_fifo_id[r_wr_fifo_head];

  assign w_wr_data_en = (r_wr_fifo_count != 0) && (!r_wr_first_w_sent || r_wr_aw_sent);
  assign S_AXI_LP_wready = w_wr_data_en && mem_ch.wready;
  assign mem_ch.wvalid = w_wr_data_en && S_AXI_LP_wvalid;
  assign mem_ch.wdata = S_AXI_LP_wdata;
  assign mem_ch.wid = r_wr_fifo_id[r_wr_fifo_head];

  assign w_ch_aw_handshake = mem_ch.awvalid && mem_ch.awready;
  assign w_ch_w_handshake = mem_ch.wvalid && mem_ch.wready;
  assign w_wr_fifo_pop = r_wr_first_w_sent && w_ch_w_handshake;

  // Target signals: r_wr_aw_sent and r_wr_first_w_sent record independent transfers. Both must finish before the second W beat
  always_ff @(posedge clk) begin
    if (!rstn || w_wr_fifo_pop) begin
      r_wr_aw_sent <= 0;
      r_wr_first_w_sent <= 0;
    end
    else begin
      if (w_ch_aw_handshake) r_wr_aw_sent <= 1;
      if (w_ch_w_handshake) r_wr_first_w_sent <= 1;
    end
  end

  //----------- Write response -------------------------------------------------------------------
  // Each completed mem_ch block supplies the B response for one CPU write
  assign mem_ch.bready = S_AXI_LP_bready;
  assign S_AXI_LP_bvalid = mem_ch.bvalid;
  assign S_AXI_LP_bid = mem_ch.bid[3:0];
  assign S_AXI_LP_bresp = 2'b00;

endmodule
