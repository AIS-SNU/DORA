`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

module mem_ctrl_ch_32B (
    input logic clk,
    input logic rstn,
    mess_ch_32B_if.slave mem_ch,
    lp_phy_subch_if.controller lp_subch_phy [0:1]
  );

  // Allow for all buffered writes plus one W before the first B is sent
  localparam int B_PENDING_WIDTH = $clog2(`STREAM_NUM * `TICKET_NUM + 2);

  mem_subch_if mem_subch [0:1] ();
  wire subch_idx;
  wire [31:0] local_addr;
  wire [1:0] req_ready, rd_valid;
  logic aw_sent, w_sent;
  logic rd_priority;
  wire rd_subch_idx;

  // Stripe consecutive 32 B accesses across the two subchannels
  assign subch_idx = mem_ch.addr[5];
  assign local_addr = {1'b0, mem_ch.addr[31:6], mem_ch.addr[4:0]};
  assign mem_ch.ready = req_ready[subch_idx];

  // Return one read beat and capture both independent write completions
  assign rd_subch_idx = rd_valid[1] && (!rd_valid[0] || rd_priority);
  assign mem_ch.rvalid = |rd_valid;
  assign mem_ch.rid = rd_subch_idx ? mem_subch[1].rid : mem_subch[0].rid;
  assign mem_ch.rdata = rd_subch_idx ? mem_subch[1].rdata : mem_subch[0].rdata;

  always_ff @(posedge clk) begin
    if (!rstn) rd_priority <= 1'b0;
    else if (mem_ch.rvalid) rd_priority <= !rd_subch_idx;
  end

  wire [1:0] aw_handshake, w_handshake;
  always_ff @(posedge clk) begin
    if (!rstn || (mem_ch.valid && mem_ch.ready)) begin
      aw_sent <= 1'b0;
      w_sent <= 1'b0;
    end
    else begin
      if (|aw_handshake) aw_sent <= 1'b1;
      if (|w_handshake) w_sent <= 1'b1;
    end
  end

  for (genvar sc = 0; sc < 2; sc++) begin : g_subch
    wire selected;
    assign selected = mem_ch.valid && subch_idx == 1'(sc);
    assign mem_subch[sc].araddr = local_addr;
    assign mem_subch[sc].arid = mem_ch.id;
    assign mem_subch[sc].arvalid = selected && !mem_ch.write;
    assign mem_subch[sc].awaddr = local_addr;
    assign mem_subch[sc].awid = mem_ch.id;
    assign mem_subch[sc].awvalid = selected && mem_ch.write && !aw_sent;
    assign mem_subch[sc].wid = mem_ch.id;
    assign mem_subch[sc].wdata = mem_ch.wdata;
    assign mem_subch[sc].wvalid = selected && mem_ch.write && !w_sent;
    assign aw_handshake[sc] = mem_subch[sc].awvalid && mem_subch[sc].awready;
    assign w_handshake[sc] = mem_subch[sc].wvalid && mem_subch[sc].wready;
    assign req_ready[sc] = mem_ch.write ? (aw_sent || mem_subch[sc].awready) && (w_sent || mem_subch[sc].wready) : mem_subch[sc].arready;
    assign mem_subch[sc].rd_resp_en = '1;
    assign rd_valid[sc] = mem_subch[sc].rvalid;
    assign mem_subch[sc].rready = rd_subch_idx == 1'(sc);
    assign mem_ch.wr_done[sc] = mem_subch[sc].bvalid;

    mem_ctrl_subch_top #(
      .B_PENDING_WIDTH(B_PENDING_WIDTH)
    ) u_controller (
      .clk(clk),
      .rstn(rstn),
      .mem_subch(mem_subch[sc]),
      .lp_subch_phy(lp_subch_phy[sc])
    );
  end
endmodule
