`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Allocate a ticket to each accepted request and route it to its bank
// Target operating frequency: 100MHz

module cmd_issue #(
    parameter int TICKET_NUM = `TICKET_NUM,
    localparam int TICKET_IDX_WIDTH = TICKET_NUM > 1 ? $clog2(TICKET_NUM) : 1
  )(
    // System signals
    input                               clk,
    input                               rstn,

    // Translated subchannel request
    output                              i_ready,
    input                               i_valid,
    input [`STREAM_ID_WIDTH-1:0]        i_stream_id,
    input [`TRNS_MDATA_WIDTH-1:0]       i_trns_mdata,
    input [1:0]                         i_trns_ba,
    input [1:0]                         i_trns_bg,

    // Refresh handler signal
    input                               i_istop_ref,

    // Tickets retired by the data path
    input [`STREAM_NUM-1:0]             i_rd_ticket_pop,
    input [`STREAM_NUM-1:0]             i_wr_ticket_pop,

    // To bank handlers
    input wire                          o_ready [15:0],
    output wire                         o_valid [15:0],
    output wire [`STREAM_ID_WIDTH-1:0]  o_stream_id [15:0],
    output wire [`TRNS_MDATA_WIDTH-1:0] o_trns_mdata [15:0],
    output wire [TICKET_IDX_WIDTH-1:0] o_ticket_idx [15:0]
  );

  //----------- Input request register ------------------------------------------------------------
  // Target signal: w_bank_idx - bank group and bank address of the buffered request -> Bank dispatch
  //                i_ready - accepts a translated request this cycle -> address translator
  logic w_ready;
  logic r_valid;
  logic [`STREAM_ID_WIDTH-1:0] r_stream_id;
  logic [`TRNS_MDATA_WIDTH-1:0] r_trns_mdata;
  logic [TICKET_IDX_WIDTH-1:0] r_ticket_idx;
  logic [1:0] r_trns_ba;
  logic [1:0] r_trns_bg;
  logic n_valid;
  logic [`STREAM_ID_WIDTH-1:0] n_stream_id;
  logic [`TRNS_MDATA_WIDTH-1:0] n_trns_mdata;
  logic [TICKET_IDX_WIDTH-1:0] n_ticket_idx;
  logic [1:0] n_trns_ba;
  logic [1:0] n_trns_bg;
  wire [3:0] w_bank_idx;
  wire i_isrd, i_iswr;

  assign i_ready = w_ready;
  assign w_bank_idx = {r_trns_bg, r_trns_ba};
  assign i_isrd = i_trns_mdata[`TRNS_MDATA_R_OFFSET];
  assign i_iswr = i_trns_mdata[`TRNS_MDATA_W_OFFSET];

  // Target signal: r_valid - the input register holds a request -> Bank dispatch
  //                r_stream_id, r_trns_mdata, r_ticket_idx - buffered stream, transaction and ticket -> bank output registers
  //                r_trns_bg, r_trns_ba - destination bank group and bank address -> w_bank_idx
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_valid <= 0;
      r_stream_id <= 0;
      r_trns_mdata <= 0;
      r_ticket_idx <= 0;
      r_trns_ba <= 0;
      r_trns_bg <= 0;
    end
    else begin
      r_valid <= n_valid;
      r_stream_id <= n_stream_id;
      r_trns_mdata <= n_trns_mdata;
      r_ticket_idx <= n_ticket_idx;
      r_trns_ba <= n_trns_ba;
      r_trns_bg <= n_trns_bg;
    end
  end

  //----------- Bank output registers -------------------------------------------------------------
  // Target signal: o_valid - a request is available at this bank -> bank handler
  //                o_stream_id, o_trns_mdata, o_ticket_idx - stream, transaction and ticket for this bank -> bank handler
  logic [15:0] r_o_valid;
  logic [`STREAM_ID_WIDTH*16-1:0] r_o_stream_id;
  logic [`TRNS_MDATA_WIDTH*16-1:0] r_o_trns_mdata;
  logic [TICKET_IDX_WIDTH*16-1:0] r_o_ticket_idx;
  logic [15:0] n_o_valid;
  logic [`STREAM_ID_WIDTH*16-1:0] n_o_stream_id;
  logic [`TRNS_MDATA_WIDTH*16-1:0] n_o_trns_mdata;
  logic [TICKET_IDX_WIDTH*16-1:0] n_o_ticket_idx;
  wire [15:0] w_o_ready;

  for (genvar bank = 0; bank < 16; bank++) begin : g_bank_ports
    assign w_o_ready[bank] = o_ready[bank];
    assign o_valid[bank] = r_o_valid[bank];
    assign o_stream_id[bank] = r_o_stream_id[bank*`STREAM_ID_WIDTH+:`STREAM_ID_WIDTH];
    assign o_trns_mdata[bank] = r_o_trns_mdata[bank*`TRNS_MDATA_WIDTH+:`TRNS_MDATA_WIDTH];
    assign o_ticket_idx[bank] = r_o_ticket_idx[bank*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH];
  end

  // Target signal: r_o_valid - one valid bit for each buffered bank request -> o_valid and Bank dispatch
  //                r_o_stream_id, r_o_trns_mdata, r_o_ticket_idx - request held for each bank -> o_stream_id, o_trns_mdata and o_ticket_idx
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_o_valid <= 0;
      r_o_stream_id <= 0;
      r_o_trns_mdata <= 0;
      r_o_ticket_idx <= 0;
    end
    else begin
      r_o_valid <= n_o_valid;
      r_o_stream_id <= n_o_stream_id;
      r_o_trns_mdata <= n_o_trns_mdata;
      r_o_ticket_idx <= n_o_ticket_idx;
    end
  end

  //----------- Per-stream ticket queues ----------------------------------------------------------
  // Target signal: rd_ticket_full, wr_ticket_full - all tickets for this stream and direction are allocated -> Request admission
  //                rd_ticket_empty, wr_ticket_empty - no tickets for this stream and direction are outstanding -> Ticket retirement
  localparam logic [TICKET_IDX_WIDTH-1:0] LAST_TICKET_IDX = TICKET_IDX_WIDTH'(TICKET_NUM - 1);

  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] r_rd_ticket_head;
  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] r_rd_ticket_tail;
  logic [`STREAM_NUM-1:0] r_rd_ticket_head_phase;
  logic [`STREAM_NUM-1:0] r_rd_ticket_tail_phase;
  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] n_rd_ticket_head;
  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] n_rd_ticket_tail;
  logic [`STREAM_NUM-1:0] n_rd_ticket_head_phase;
  logic [`STREAM_NUM-1:0] n_rd_ticket_tail_phase;

  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] r_wr_ticket_head;
  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] r_wr_ticket_tail;
  logic [`STREAM_NUM-1:0] r_wr_ticket_head_phase;
  logic [`STREAM_NUM-1:0] r_wr_ticket_tail_phase;
  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] n_wr_ticket_head;
  logic [TICKET_IDX_WIDTH*`STREAM_NUM-1:0] n_wr_ticket_tail;
  logic [`STREAM_NUM-1:0] n_wr_ticket_head_phase;
  logic [`STREAM_NUM-1:0] n_wr_ticket_tail_phase;

  logic [`STREAM_NUM-1:0] rd_ticket_full;
  logic [`STREAM_NUM-1:0] wr_ticket_full;
  logic [`STREAM_NUM-1:0] rd_ticket_empty;
  logic [`STREAM_NUM-1:0] wr_ticket_empty;

  // Target signal: rd_ticket_full, wr_ticket_full - equal indices with opposite wrap phases -> Request admission
  //                rd_ticket_empty, wr_ticket_empty - equal indices with matching wrap phases -> Ticket retirement
  always_comb begin
    for (int i = 0; i < `STREAM_NUM; i++) begin
      rd_ticket_full[i] = (r_rd_ticket_tail[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == r_rd_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH]) && (r_rd_ticket_tail_phase[i] != r_rd_ticket_head_phase[i]);
      rd_ticket_empty[i] = (r_rd_ticket_tail[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == r_rd_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH]) && (r_rd_ticket_tail_phase[i] == r_rd_ticket_head_phase[i]);
      wr_ticket_full[i] = (r_wr_ticket_tail[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == r_wr_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH]) && (r_wr_ticket_tail_phase[i] != r_wr_ticket_head_phase[i]);
      wr_ticket_empty[i] = (r_wr_ticket_tail[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == r_wr_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH]) && (r_wr_ticket_tail_phase[i] == r_wr_ticket_head_phase[i]);
    end
  end

  // Target signal: r_rd_ticket_head, r_rd_ticket_tail - oldest outstanding and next free read ticket per stream -> Ticket retirement and Request admission
  //                r_rd_ticket_head_phase, r_rd_ticket_tail_phase - read pointer wrap phases -> rd_ticket_empty and rd_ticket_full
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_rd_ticket_head <= 0;
      r_rd_ticket_tail <= 0;
      r_rd_ticket_head_phase <= 0;
      r_rd_ticket_tail_phase <= 0;
    end
    else begin
      r_rd_ticket_head <= n_rd_ticket_head;
      r_rd_ticket_tail <= n_rd_ticket_tail;
      r_rd_ticket_head_phase <= n_rd_ticket_head_phase;
      r_rd_ticket_tail_phase <= n_rd_ticket_tail_phase;
    end
  end

  // Target signal: r_wr_ticket_head, r_wr_ticket_tail - oldest outstanding and next free write ticket per stream -> Ticket retirement and Request admission
  //                r_wr_ticket_head_phase, r_wr_ticket_tail_phase - write pointer wrap phases -> wr_ticket_empty and wr_ticket_full
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_wr_ticket_head <= 0;
      r_wr_ticket_tail <= 0;
      r_wr_ticket_head_phase <= 0;
      r_wr_ticket_tail_phase <= 0;
    end
    else begin
      r_wr_ticket_head <= n_wr_ticket_head;
      r_wr_ticket_tail <= n_wr_ticket_tail;
      r_wr_ticket_head_phase <= n_wr_ticket_head_phase;
      r_wr_ticket_tail_phase <= n_wr_ticket_tail_phase;
    end
  end

  //----------- Ticket retirement -----------------------------------------------------------------
  // Target signal: n_rd_ticket_head, n_rd_ticket_head_phase - advance when the data path retires a read -> read ticket queue registers
  //                n_wr_ticket_head, n_wr_ticket_head_phase - advance when the data path retires a write -> write ticket queue registers
  always_comb begin
    n_rd_ticket_head = r_rd_ticket_head;
    n_wr_ticket_head = r_wr_ticket_head;
    n_rd_ticket_head_phase = r_rd_ticket_head_phase;
    n_wr_ticket_head_phase = r_wr_ticket_head_phase;
    for (int i = 0; i < `STREAM_NUM; i++) begin
      if (i_rd_ticket_pop[i] & ~rd_ticket_empty[i]) begin
        if (r_rd_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == LAST_TICKET_IDX) begin
          n_rd_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = 0;
          n_rd_ticket_head_phase[i] = ~r_rd_ticket_head_phase[i];
        end
        else begin
          n_rd_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = r_rd_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] + 1;
        end
      end

      if (i_wr_ticket_pop[i] & ~wr_ticket_empty[i]) begin
        if (r_wr_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == LAST_TICKET_IDX) begin
          n_wr_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = 0;
          n_wr_ticket_head_phase[i] = ~r_wr_ticket_head_phase[i];
        end
        else begin
          n_wr_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = r_wr_ticket_head[i*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] + 1;
        end
      end
    end
  end

  //----------- Request admission and bank dispatch -----------------------------------------------
  // Target signal: w_ready - the input register can take this request and allocate a ticket -> i_ready
  //                n_valid, n_stream_id, n_trns_mdata, n_ticket_idx, n_trns_ba, n_trns_bg - request buffered for dispatch -> input request register
  //                n_o_valid, n_o_stream_id, n_o_trns_mdata, n_o_ticket_idx - per-bank request after handshakes and dispatch -> bank output registers
  //                n_rd_ticket_tail, n_rd_ticket_tail_phase - next free read ticket and wrap phase -> read ticket queue registers
  //                n_wr_ticket_tail, n_wr_ticket_tail_phase - next free write ticket and wrap phase -> write ticket queue registers
  always_comb begin
    n_valid = r_valid;
    n_stream_id = r_stream_id;
    n_trns_mdata = r_trns_mdata;
    n_ticket_idx = r_ticket_idx;
    n_trns_ba = r_trns_ba;
    n_trns_bg = r_trns_bg;
    n_o_valid = r_o_valid & ~w_o_ready;
    n_o_stream_id = r_o_stream_id;
    n_o_trns_mdata = r_o_trns_mdata;
    n_o_ticket_idx = r_o_ticket_idx;
    w_ready = 0;
    n_rd_ticket_tail = r_rd_ticket_tail;
    n_wr_ticket_tail = r_wr_ticket_tail;
    n_rd_ticket_tail_phase = r_rd_ticket_tail_phase;
    n_wr_ticket_tail_phase = r_wr_ticket_tail_phase;

    // A bank can accept a new request in the cycle its previous request leaves
    if (r_valid && !n_o_valid[w_bank_idx] && !i_istop_ref) begin
      n_valid = 0;
      n_o_valid[w_bank_idx] = 1'b1;
      n_o_stream_id[`STREAM_ID_WIDTH*w_bank_idx+:`STREAM_ID_WIDTH] = r_stream_id;
      n_o_trns_mdata[`TRNS_MDATA_WIDTH*w_bank_idx+:`TRNS_MDATA_WIDTH] = r_trns_mdata;
      n_o_ticket_idx[TICKET_IDX_WIDTH*w_bank_idx+:TICKET_IDX_WIDTH] = r_ticket_idx;
      n_stream_id = 0;
      n_trns_mdata = 0;
      n_ticket_idx = 0;
      n_trns_ba = 0;
      n_trns_bg = 0;
    end

    // Allocate a ticket when the input register accepts a new request
    if (i_valid && ~n_valid && ~i_istop_ref & ((i_isrd & ~rd_ticket_full[i_stream_id]) | (i_iswr & ~wr_ticket_full[i_stream_id]))) begin
      w_ready = 1'b1;
      n_valid = 1'b1;
      n_stream_id = i_stream_id;
      n_trns_mdata = i_trns_mdata;
      if (i_isrd) begin
        n_ticket_idx = r_rd_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH];
        if (r_rd_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == LAST_TICKET_IDX) begin
          n_rd_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = 0;
          n_rd_ticket_tail_phase[i_stream_id] = ~r_rd_ticket_tail_phase[i_stream_id];
        end
        else begin
          n_rd_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = r_rd_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] + 1;
        end
      end
      else if (i_iswr) begin
        n_ticket_idx = r_wr_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH];
        if (r_wr_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] == LAST_TICKET_IDX) begin
          n_wr_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = 0;
          n_wr_ticket_tail_phase[i_stream_id] = ~r_wr_ticket_tail_phase[i_stream_id];
        end
        else begin
          n_wr_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = r_wr_ticket_tail[i_stream_id*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] + 1;
        end
      end
      n_trns_ba = i_trns_ba;
      n_trns_bg = i_trns_bg;
    end
  end

endmodule
