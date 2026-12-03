`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// mem_ctrl_ch_top module
// Split each aligned 64B block into two 32B subchannel requests
// Target operating frequency: 100MHz
// Maximum outstanding 64B read : 272 by default (16 streams x 16 entries in r_stream_rd_subch_fifo + 16 shared read response FIFO entries), from AR to the second R handshake
// Maximum outstanding 64B write: 513 by default (16 streams x 32 entries in r_stream_wr_subch_fifo + 1 shared B response register), from AW to the B handshake

module mem_ctrl_ch_top #(
    parameter integer SUBCH_SEL_BIT = 6,
    parameter STREAM_RD_FIFO_DEPTH = 16,                    // 64B reads tracked per stream. Each entry records the subchannel for each 32B beat
    parameter STREAM_WR_FIFO_DEPTH = 2 * `TICKET_NUM, // 64B writes tracked per stream. Each entry records which subchannels must return the two B responses
    parameter RD_RESP_FIFO_DEPTH = 16,                   // Completed 64B read responses buffered across all streams for the channel R output
    parameter SUBCH_WR_FIFO_DEPTH = 8, // 32B writes buffered per subchannel. Each entry holds the address, data, and stream ID
    parameter int READ_DEPTH = `SUBCH_RD_ADDR_DEPTH,
    parameter int WRITE_DEPTH = `SUBCH_WR_ADDR_DEPTH,
    parameter int TICKET_NUM = `TICKET_NUM
  )(
    input           clk,
    input           rstn,

    mem_ch_if.slave mem_ch,
    lp_phy_if       lp_phy
  );

  mem_subch_if mem_subch[0:1] ();

  //----------- Address mapping ---------------------------------------------------------------------
  // Target signal: map_addr return value {subch, addr} - subch selects the subchannel, addr is the byte address within it -> Write request FSM and Read request FSM
  localparam [31:0] SUBCH_LOW_MASK = 32'hffff_ffff >> (32 - SUBCH_SEL_BIT);

  typedef struct packed {
    logic subch;       // Subchannel number (0 or 1) for this 32B access
    logic [31:0] addr; // Local byte address within that subchannel
  } subch_addr_t;

  function automatic subch_addr_t map_addr(input logic [32:0] addr);
    logic [31:0] local_addr;
    local_addr = addr[31:0] & SUBCH_LOW_MASK; // Lower bits (bits under SUBCH_SEL_BIT)
    local_addr |= addr[32:1] & ~SUBCH_LOW_MASK; // Higher bits (bits over SUBCH_SEL_BIT)
    map_addr = {addr[SUBCH_SEL_BIT], local_addr};
  endfunction

  //----------- Write request FSM -------------------------------------------------------------------
  // Target signal: w_wr_addr - selected subchannel and local byte address for the current 32B write -> Subchannel write FIFOs
  //                w_wr_id - stream ID of the current 32B write -> Subchannel write FIFOs and Write response order per ID
  //                w_ch_w_handshake - the upstream 32B write data beat transfers this cycle -> Subchannel write FIFOs
  //                w_ch_wr_data_done - the second 32B write data beat transfers this cycle -> Write response order per ID
  //                r_wr_subch - saved subchannel indices for the first and second 32B beats -> Write response order per ID
  typedef enum logic {FIRST_BEAT, SECOND_BEAT} beat_state_t;

  beat_state_t wr_state, n_wr_state;
  subch_addr_t r_wr_second_addr;
  logic [`STREAM_ID_WIDTH-1:0] r_wr_id;
  logic [1:0] r_wr_subch;

  wire subch_addr_t w_wr_first_addr;
  wire subch_addr_t w_wr_second_addr;
  wire [1:0] w_subch_wr_fifo_ready;
  wire [`STREAM_NUM-1:0] w_stream_wr_fifo_ready;
  wire w_wr_first_ready;

  subch_addr_t w_wr_addr;
  logic [`STREAM_ID_WIDTH-1:0] w_wr_id;
  logic w_awready, w_wready;
  wire w_ch_aw_handshake, w_ch_w_handshake, w_ch_wr_data_done;

  // Incoming channel write request
  assign w_wr_first_addr = map_addr({mem_ch.awaddr[32:6], 6'd0});
  assign w_wr_second_addr = map_addr({mem_ch.awaddr[32:6], 6'd32});
  assign w_wr_first_ready = w_subch_wr_fifo_ready[w_wr_first_addr.subch] && w_stream_wr_fifo_ready[mem_ch.awid];
  assign w_ch_aw_handshake = mem_ch.awvalid && mem_ch.awready;
  assign w_ch_w_handshake = mem_ch.wvalid && mem_ch.wready;
  assign w_ch_wr_data_done = (wr_state == SECOND_BEAT) && w_ch_w_handshake;

  // Target signal: n_wr_state - next write beat, advanced when the channel transfers the current 32B data beat -> wr_state
  //                w_wr_addr - subchannel and local byte address for the current 32B write -> Subchannel write FIFOs
  //                w_wr_id - stream ID of the current write beat -> Subchannel write FIFOs and Write response order per ID
  //                w_awready - can accept the 64B write address together with its first data beat -> mem_ch.awready
  //                w_wready - can accept the current 32B write data beat -> mem_ch.wready
  always_comb begin
    n_wr_state = wr_state;
    w_wr_addr = w_wr_first_addr;
    w_wr_id = mem_ch.awid;
    w_awready = 0;
    w_wready = 0;
    case (wr_state)
      FIRST_BEAT: begin
        // AW request and the first wdata should be received together
        w_awready = w_wr_first_ready && mem_ch.awvalid && mem_ch.wvalid;
        w_wready = w_wr_first_ready && mem_ch.awvalid && mem_ch.wvalid;
        if (w_ch_aw_handshake && w_ch_w_handshake) n_wr_state = SECOND_BEAT;
      end
      SECOND_BEAT: begin
        w_wr_addr = r_wr_second_addr;
        w_wr_id = r_wr_id;
        w_wready = w_subch_wr_fifo_ready[r_wr_second_addr.subch];
        if (w_ch_wr_data_done) n_wr_state = FIRST_BEAT;
      end
    endcase
  end

  assign mem_ch.awready = w_awready;
  assign mem_ch.wready = w_wready;

  // Target signal: wr_state - current write beat (FIRST_BEAT or SECOND_BEAT) -> Write request FSM
  //                r_wr_second_addr - saved subchannel and local byte address of the upper 32B -> second write beat
  //                r_wr_id - stream ID saved with the write address -> second write beat
  //                r_wr_subch - subchannel indices saved on the write address handshake (bit 0 = first beat, bit 1 = second beat) -> r_stream_wr_subch_fifo
  always_ff @(posedge clk) begin
    if (!rstn) begin
      wr_state <= FIRST_BEAT;
      r_wr_second_addr <= '0;
      r_wr_id <= 0;
      r_wr_subch <= 0;
    end
    else begin
      wr_state <= n_wr_state;
      if (w_ch_aw_handshake) begin
        r_wr_second_addr <= w_wr_second_addr;
        r_wr_id <= mem_ch.awid;
        r_wr_subch <= {w_wr_second_addr.subch, w_wr_first_addr.subch};
      end
    end
  end

  //----------- Subchannel write FIFOs --------------------------------------------------------------
  // Target signal: w_subch_wr_fifo_ready - a set bit means the FIFO can accept a 32B write this cycle (bit 0 = subchannel 0, bit 1 = subchannel 1) -> Write request FSM
  localparam WR_FIFO_AW = (SUBCH_WR_FIFO_DEPTH > 1) ? $clog2(SUBCH_WR_FIFO_DEPTH) : 1;
  localparam WR_FIFO_COUNT_WIDTH = $clog2(SUBCH_WR_FIFO_DEPTH + 1);
  localparam [WR_FIFO_AW-1:0] WR_FIFO_LAST = WR_FIFO_AW'(SUBCH_WR_FIFO_DEPTH - 1);

  // This loop creates one write FIFO for subchannel 0 (sc = 0) and one for subchannel 1 (sc = 1)
  // Each subchannel accepts the 32B data beat before its address
  for (genvar sc = 0; sc < 2; sc++) begin : gen_wr_queue
    (* ram_style = "distributed" *) logic [31:0] r_subch_wr_fifo_addr[0:SUBCH_WR_FIFO_DEPTH-1];
    (* ram_style = "distributed" *) logic [255:0] r_subch_wr_fifo_data[0:SUBCH_WR_FIFO_DEPTH-1];
    (* ram_style = "distributed" *) logic [`STREAM_ID_WIDTH-1:0] r_subch_wr_fifo_id[0:SUBCH_WR_FIFO_DEPTH-1];
    logic [WR_FIFO_AW-1:0] r_subch_wr_fifo_tail, r_subch_wr_fifo_w_head, r_subch_wr_fifo_aw_head;
    logic [WR_FIFO_COUNT_WIDTH-1:0] r_subch_wr_fifo_count, r_subch_wr_fifo_w_pending;

    (* max_fanout = 32 *) wire w_subch_wvalid;
    wire w_subch_wr_fifo_push;
    wire w_subch_w_handshake;
    wire w_subch_aw_handshake;

    assign w_subch_wr_fifo_push = w_ch_w_handshake && (w_wr_addr.subch == sc);
    assign w_subch_w_handshake = mem_subch[sc].wvalid && mem_subch[sc].wready;
    assign w_subch_aw_handshake = mem_subch[sc].awvalid && mem_subch[sc].awready;
    assign w_subch_wvalid = (r_subch_wr_fifo_w_pending != 0);
    assign w_subch_wr_fifo_ready[sc] = (r_subch_wr_fifo_count < WR_FIFO_COUNT_WIDTH'(SUBCH_WR_FIFO_DEPTH)) || w_subch_aw_handshake;

    assign mem_subch[sc].awvalid = (r_subch_wr_fifo_count != r_subch_wr_fifo_w_pending);
    assign mem_subch[sc].awid = r_subch_wr_fifo_id[r_subch_wr_fifo_aw_head];
    assign mem_subch[sc].awaddr = r_subch_wr_fifo_addr[r_subch_wr_fifo_aw_head];
    assign mem_subch[sc].wvalid = w_subch_wvalid;
    assign mem_subch[sc].wid = r_subch_wr_fifo_id[r_subch_wr_fifo_w_head];
    assign mem_subch[sc].wdata = r_subch_wr_fifo_data[r_subch_wr_fifo_w_head];

    // Subchannel write FIFO management
    // Target signal: r_subch_wr_fifo_addr - local byte address of each queued 32B write -> awaddr on this subchannel
    //                r_subch_wr_fifo_data - 32B data beat for each queued write -> wdata on this subchannel
    //                r_subch_wr_fifo_id - stream ID for each queued write -> awid and wid on this subchannel
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_subch_wr_fifo_tail <= 0;
        r_subch_wr_fifo_w_head <= 0;
        r_subch_wr_fifo_aw_head <= 0;
        r_subch_wr_fifo_count <= 0;
        r_subch_wr_fifo_w_pending <= 0;
      end
      else begin
        if (w_subch_wr_fifo_push) begin // Producer
          r_subch_wr_fifo_addr[r_subch_wr_fifo_tail] <= w_wr_addr.addr;
          r_subch_wr_fifo_data[r_subch_wr_fifo_tail] <= mem_ch.wdata;
          r_subch_wr_fifo_id[r_subch_wr_fifo_tail] <= w_wr_id;
          r_subch_wr_fifo_tail <= (r_subch_wr_fifo_tail == WR_FIFO_LAST) ? 0 : r_subch_wr_fifo_tail + 1;
        end
        if (w_subch_w_handshake) begin // Consumer (write data)
          r_subch_wr_fifo_w_head <= (r_subch_wr_fifo_w_head == WR_FIFO_LAST) ? 0 : r_subch_wr_fifo_w_head + 1;
        end
        if (w_subch_aw_handshake) begin // Consumer (write address)
          r_subch_wr_fifo_aw_head <= (r_subch_wr_fifo_aw_head == WR_FIFO_LAST) ? 0 : r_subch_wr_fifo_aw_head + 1;
        end
        // Counter
        r_subch_wr_fifo_count <= r_subch_wr_fifo_count + WR_FIFO_COUNT_WIDTH'(w_subch_wr_fifo_push) - WR_FIFO_COUNT_WIDTH'(w_subch_aw_handshake); // AW request count
        r_subch_wr_fifo_w_pending <= r_subch_wr_fifo_w_pending + WR_FIFO_COUNT_WIDTH'(w_subch_wr_fifo_push) - WR_FIFO_COUNT_WIDTH'(w_subch_w_handshake); // W request count
      end
    end
  end

  //----------- Write response order per ID ---------------------------------------------------------
  // Target signal: w_stream_wr_fifo_ready - bit for each stream is 1 when its FIFO can record another 64B write -> Write request FSM
  //                w_stream_wr_complete - bit for each stream is 1 when both 32B completions for its oldest queued write have arrived -> Write response output
  // One 64B write produces one B response after both 32B writes complete
  localparam B_FIFO_AW = (STREAM_WR_FIFO_DEPTH > 1) ? $clog2(STREAM_WR_FIFO_DEPTH) : 1;
  localparam B_FIFO_COUNT_WIDTH = $clog2(STREAM_WR_FIFO_DEPTH + 1);
  localparam B_RESP_COUNT_WIDTH = $clog2(2 * STREAM_WR_FIFO_DEPTH + 1);
  localparam [B_FIFO_AW-1:0] B_FIFO_LAST = B_FIFO_AW'(STREAM_WR_FIFO_DEPTH - 1);

  wire [`STREAM_NUM-1:0] w_stream_wr_complete;
  logic [`STREAM_NUM-1:0] w_stream_wr_fifo_pop;

  for (genvar stream_id = 0; stream_id < `STREAM_NUM; stream_id++) begin : gen_b_stream
    (* ram_style = "distributed" *) logic [1:0] r_stream_wr_subch_fifo[0:STREAM_WR_FIFO_DEPTH-1];
    logic [B_FIFO_AW-1:0] r_stream_wr_fifo_head, r_stream_wr_fifo_tail;
    logic [B_FIFO_COUNT_WIDTH-1:0] r_stream_wr_fifo_count;
    logic [B_RESP_COUNT_WIDTH-1:0] r_stream_wr_resp_count_subch0, r_stream_wr_resp_count_subch1;
    wire [1:0] w_stream_wr_subch;
    wire [B_RESP_COUNT_WIDTH-1:0] w_stream_wr_resp_needed_subch0;
    wire [B_RESP_COUNT_WIDTH-1:0] w_stream_wr_resp_needed_subch1;
    wire w_stream_wr_resp_valid_subch0;
    wire w_stream_wr_resp_valid_subch1;
    wire w_stream_wr_fifo_push;

    assign w_stream_wr_subch = r_stream_wr_subch_fifo[r_stream_wr_fifo_head];
    assign w_stream_wr_resp_needed_subch0 = B_RESP_COUNT_WIDTH'(w_stream_wr_subch[0] == 1'b0) + B_RESP_COUNT_WIDTH'(w_stream_wr_subch[1] == 1'b0);
    assign w_stream_wr_resp_needed_subch1 = B_RESP_COUNT_WIDTH'(w_stream_wr_subch[0] == 1'b1) + B_RESP_COUNT_WIDTH'(w_stream_wr_subch[1] == 1'b1);
    assign w_stream_wr_resp_valid_subch0 = mem_subch[0].bvalid && (mem_subch[0].bid == stream_id);
    assign w_stream_wr_resp_valid_subch1 = mem_subch[1].bvalid && (mem_subch[1].bid == stream_id);
    assign w_stream_wr_fifo_push = w_ch_wr_data_done && (w_wr_id == stream_id);

    // Count incoming B pulses per subchannel until both writes at the FIFO head are complete
    assign w_stream_wr_complete[stream_id] = (r_stream_wr_fifo_count != 0) && (r_stream_wr_resp_count_subch0 >= w_stream_wr_resp_needed_subch0) && (r_stream_wr_resp_count_subch1 >= w_stream_wr_resp_needed_subch1);
    assign w_stream_wr_fifo_ready[stream_id] = (r_stream_wr_fifo_count < B_FIFO_COUNT_WIDTH'(STREAM_WR_FIFO_DEPTH)) || w_stream_wr_fifo_pop[stream_id];

    // Per stream write FIFO management
    // Target signal: r_stream_wr_subch_fifo - subchannel indices for each queued write (bit 0 = first beat, bit 1 = second beat) -> w_stream_wr_subch
    //                r_stream_wr_resp_count_subch0 - unconsumed 32B write completions from subchannel 0 -> w_stream_wr_complete
    //                r_stream_wr_resp_count_subch1 - unconsumed 32B write completions from subchannel 1 -> w_stream_wr_complete
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_stream_wr_fifo_tail <= 0;
        r_stream_wr_fifo_head <= 0;
        r_stream_wr_fifo_count <= 0;
        r_stream_wr_resp_count_subch0 <= 0;
        r_stream_wr_resp_count_subch1 <= 0;
      end
      else begin
        if (w_stream_wr_fifo_push) begin // Producer
          r_stream_wr_subch_fifo[r_stream_wr_fifo_tail] <= r_wr_subch;
          r_stream_wr_fifo_tail <= (r_stream_wr_fifo_tail == B_FIFO_LAST) ? 0 : r_stream_wr_fifo_tail + 1;
        end
        if (w_stream_wr_fifo_pop[stream_id]) begin // Consumer
          r_stream_wr_fifo_head <= (r_stream_wr_fifo_head == B_FIFO_LAST) ? 0 : r_stream_wr_fifo_head + 1;
        end
        // Counter
        r_stream_wr_fifo_count <= r_stream_wr_fifo_count + B_FIFO_COUNT_WIDTH'(w_stream_wr_fifo_push) - B_FIFO_COUNT_WIDTH'(w_stream_wr_fifo_pop[stream_id]);
        r_stream_wr_resp_count_subch0 <= r_stream_wr_resp_count_subch0 + B_RESP_COUNT_WIDTH'(w_stream_wr_resp_valid_subch0) - (w_stream_wr_fifo_pop[stream_id] ? w_stream_wr_resp_needed_subch0 : '0);
        r_stream_wr_resp_count_subch1 <= r_stream_wr_resp_count_subch1 + B_RESP_COUNT_WIDTH'(w_stream_wr_resp_valid_subch1) - (w_stream_wr_fifo_pop[stream_id] ? w_stream_wr_resp_needed_subch1 : '0);
      end
    end
  end

  //----------- Write response output ---------------------------------------------------------------
  // Target signal: w_stream_wr_fifo_pop - bit for each stream is 1 when its oldest completion enters the channel output register -> Write response order per ID
  logic [`STREAM_ID_WIDTH-1:0] r_wr_resp_start_id, r_ch_bid;
  logic r_ch_bvalid;
  logic [`STREAM_NUM-1:0] w_stream_wr_candidates;
  logic [`STREAM_ID_WIDTH-1:0] w_wr_select_id;
  wire w_wr_select_valid;
  wire w_ch_b_handshake;
  wire w_ch_wr_resp_ready;
  wire w_ch_wr_resp_load;

  assign w_wr_select_valid = |w_stream_wr_complete; // At least one respond to send
  assign w_ch_b_handshake = mem_ch.bvalid && mem_ch.bready;
  assign w_ch_wr_resp_ready = !r_ch_bvalid || w_ch_b_handshake; // Can prepare the next bresp
  assign w_ch_wr_resp_load = w_ch_wr_resp_ready && w_wr_select_valid; // Load the next pending bresp

  assign mem_ch.bvalid = r_ch_bvalid;
  assign mem_ch.bid = 8'(r_ch_bid);

  // Write response stream selection
  // Target signal: w_stream_wr_candidates - stream IDs with completed writes in the current round-robin search -> w_wr_select_id
  //                w_wr_select_id - stream ID selected for the next channel write response -> r_ch_bid
  //                w_stream_wr_fifo_pop - one bit per stream, set when its completion enters the channel output register -> Write response order per ID
  always_comb begin
    // Response selection
    w_stream_wr_candidates = w_stream_wr_complete & ({`STREAM_NUM{1'b1}} << r_wr_resp_start_id);
    if (w_stream_wr_candidates == 0) w_stream_wr_candidates = w_stream_wr_complete;
    w_wr_select_id = 0;
    for (int i = `STREAM_NUM - 1; i >= 0; i--) begin
      if (w_stream_wr_candidates[i]) w_wr_select_id = `STREAM_ID_WIDTH'(i);
    end
    // Send selected singal
    w_stream_wr_fifo_pop = '0;
    if (w_ch_wr_resp_load) w_stream_wr_fifo_pop[w_wr_select_id] = 1'b1;
  end

  // Target signal: r_ch_bvalid - a completed 64B write is available at the channel output -> mem_ch.bvalid
  //                r_ch_bid - stream ID held with that completion until the channel accepts it -> mem_ch.bid
  //                r_wr_resp_start_id - first stream ID to check on the next round-robin search -> w_stream_wr_candidates
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_ch_bvalid <= 0;
      r_ch_bid <= 0;
      r_wr_resp_start_id <= 0;
    end
    else begin
      if (w_ch_wr_resp_load) begin
        r_ch_bvalid <= 1;
        r_ch_bid <= w_wr_select_id;
        r_wr_resp_start_id <= w_wr_select_id + 1'b1;
      end
      else if (w_ch_b_handshake) begin
        r_ch_bvalid <= 0;
      end
    end
  end

  //----------- Read request FSM --------------------------------------------------------------------
  // Target signal: w_ch_ar_handshake - the upstream 64B read address transfers this cycle -> Read response order per ID
  //                w_rd_first_addr.subch - subchannel for the lower 32B of the requested block -> Read response order per ID
  //                w_rd_second_addr.subch - subchannel for the upper 32B of the requested block -> Read response order per ID
  beat_state_t rd_state;
  beat_state_t n_rd_state;
  subch_addr_t r_rd_second_addr;
  logic [`STREAM_ID_WIDTH-1:0] r_rd_id;

  wire subch_addr_t w_rd_first_addr;
  wire subch_addr_t w_rd_second_addr;
  wire [1:0] w_subch_arready;
  wire [`STREAM_NUM-1:0] w_stream_rd_fifo_ready;

  subch_addr_t w_rd_addr;
  logic [`STREAM_ID_WIDTH-1:0] w_rd_id;
  logic w_arready;
  logic w_subch_arvalid;
  wire w_ch_ar_handshake;
  wire w_subch_ar_handshake;

  // Incoming channel read request
  assign mem_ch.arready = w_arready;
  assign w_ch_ar_handshake = mem_ch.arvalid && mem_ch.arready;
  assign w_rd_first_addr = map_addr({mem_ch.araddr[32:6], 6'd0}); // The translated first 32B request
  assign w_rd_second_addr = map_addr({mem_ch.araddr[32:6], 6'd32}); // The translated second 32B request

  // Outgoing subchannel read requests
  assign w_subch_arready = {mem_subch[1].arready, mem_subch[0].arready};
  assign w_subch_ar_handshake = (mem_subch[0].arvalid && mem_subch[0].arready) || (mem_subch[1].arvalid && mem_subch[1].arready);

  // Target signal: n_rd_state - next read beat, advanced when a subchannel accepts the current 32B address -> rd_state
  //                w_rd_addr - subchannel and local byte address for the current 32B read -> subchannel read address and selection
  //                w_rd_id - stream ID for the current 32B read -> mem_subch[c].arid
  //                w_arready - can accept a 64B read and issue its first 32B address this cycle -> mem_ch.arready
  //                w_subch_arvalid - the current 32B read address is available for the selected subchannel -> mem_subch[c].arvalid
  always_comb begin
    n_rd_state = rd_state;
    w_rd_addr = w_rd_first_addr;
    w_rd_id = mem_ch.arid;
    w_arready = 0;
    w_subch_arvalid = 0;

    case (rd_state)
      FIRST_BEAT: begin
        w_arready = w_stream_rd_fifo_ready[mem_ch.arid] && w_subch_arready[w_rd_first_addr.subch]; // Upstream ready only when the first subch is ready
        w_subch_arvalid = w_stream_rd_fifo_ready[mem_ch.arid] && mem_ch.arvalid; // Subch valid only when upstream ar is valid
        if (w_subch_ar_handshake) n_rd_state = SECOND_BEAT;
      end
      SECOND_BEAT: begin
        w_rd_addr = r_rd_second_addr;
        w_rd_id = r_rd_id;
        w_subch_arvalid = 1;
        if (w_subch_ar_handshake) n_rd_state = FIRST_BEAT;
      end
    endcase
  end

  for (genvar c = 0; c < 2; c++) begin : gen_rd_addr
    assign mem_subch[c].araddr = w_rd_addr.addr;
    assign mem_subch[c].arid = w_rd_id;
    assign mem_subch[c].arvalid = w_subch_arvalid && (w_rd_addr.subch == c);
  end

  // Target signal: rd_state - current read address beat (FIRST_BEAT or SECOND_BEAT) -> Read request FSM
  //                r_rd_second_addr - saved subchannel and local byte address of the upper 32B -> second read request
  //                r_rd_id - stream ID saved with the 64B read address -> second read request
  always_ff @(posedge clk) begin
    if (!rstn) begin
      rd_state <= FIRST_BEAT;
      r_rd_second_addr <= '0;
      r_rd_id <= 0;
    end
    else begin
      rd_state <= n_rd_state;
      if (w_ch_ar_handshake) begin
        r_rd_second_addr <= w_rd_second_addr;
        r_rd_id <= mem_ch.arid;
      end
    end
  end

  //----------- Read response order per ID ----------------------------------------------------------
  // Read FIFO management
  // Target signal: w_stream_rd_fifo_ready - bit for each stream is 1 when its FIFO can record the subchannel order for another 64B read -> Read request FSM
  //                mem_subch[0].rd_resp_en - bit for each stream is 1 when its next 32B response is expected from subchannel 0 -> subchannel controllers
  //                mem_subch[1].rd_resp_en - bit for each stream is 1 when its next 32B response is expected from subchannel 1 -> subchannel controllers
  //                r_stream_rd_beat_idx - next expected 32B beat for each stream (0 = first, 1 = second) -> Subchannel read response selection and Read response FIFO and output
  localparam RD_FIFO_AW = (STREAM_RD_FIFO_DEPTH > 1) ? $clog2(STREAM_RD_FIFO_DEPTH) : 1;
  localparam RD_FIFO_COUNT_WIDTH = $clog2(STREAM_RD_FIFO_DEPTH + 1);
  localparam [RD_FIFO_AW-1:0] RD_FIFO_LAST = RD_FIFO_AW'(STREAM_RD_FIFO_DEPTH - 1);

  logic [`STREAM_NUM-1:0] r_stream_rd_beat_idx;
  wire w_subch_r_handshake;
  wire [`STREAM_ID_WIDTH-1:0] w_subch_rid;

  for (genvar stream_id = 0; stream_id < `STREAM_NUM; stream_id++) begin : gen_rd_order
    (* ram_style = "distributed" *) logic [1:0] r_stream_rd_subch_fifo[0:STREAM_RD_FIFO_DEPTH-1];
    logic [RD_FIFO_AW-1:0] r_stream_rd_fifo_head, r_stream_rd_fifo_tail;
    logic [RD_FIFO_COUNT_WIDTH-1:0] r_stream_rd_fifo_count;

    wire w_stream_rd_fifo_push;
    wire w_subch_stream_r_handshake;
    wire w_stream_rd_fifo_pop;
    wire [1:0] w_stream_rd_subch;
    wire w_stream_rd_expected_subch;

    assign w_stream_rd_fifo_push = w_ch_ar_handshake && (mem_ch.arid == stream_id); // Current stream requset arrived
    assign w_subch_stream_r_handshake = w_subch_r_handshake && (w_subch_rid == stream_id); // Current stream rdata handshake
    assign w_stream_rd_fifo_pop = w_subch_stream_r_handshake && r_stream_rd_beat_idx[stream_id]; // Current stream 64B all received

    assign w_stream_rd_subch = r_stream_rd_subch_fifo[r_stream_rd_fifo_head]; // The subchannel index for two beats
    assign w_stream_rd_expected_subch = w_stream_rd_subch[r_stream_rd_beat_idx[stream_id]]; // Current waiting subch

    assign w_stream_rd_fifo_ready[stream_id] = (r_stream_rd_fifo_count < RD_FIFO_COUNT_WIDTH'(STREAM_RD_FIFO_DEPTH)) || w_stream_rd_fifo_pop; // FIFO not full in the next cycle
    assign mem_subch[0].rd_resp_en[stream_id] = (r_stream_rd_fifo_count != 0) && (w_stream_rd_expected_subch==0); // Receive signal to the subchannel
    assign mem_subch[1].rd_resp_en[stream_id] = (r_stream_rd_fifo_count != 0) && (w_stream_rd_expected_subch==1); // Receive singal to the subchannel

    // Per stream read FIFO management
    // Target signal: r_stream_rd_subch_fifo - subchannel indices for each queued read (bit 0 = first beat, bit 1 = second beat) -> w_stream_rd_subch
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_stream_rd_fifo_tail <= 0;
        r_stream_rd_fifo_head <= 0;
        r_stream_rd_fifo_count <= 0;
      end
      else begin
        if (w_stream_rd_fifo_push) begin // Producer
          r_stream_rd_subch_fifo[r_stream_rd_fifo_tail] <= {w_rd_second_addr.subch, w_rd_first_addr.subch};
          r_stream_rd_fifo_tail <= (r_stream_rd_fifo_tail == RD_FIFO_LAST) ? 0 : r_stream_rd_fifo_tail + 1;
        end
        if (w_stream_rd_fifo_pop) begin // Consumer
          r_stream_rd_fifo_head <= (r_stream_rd_fifo_head == RD_FIFO_LAST) ? 0 : r_stream_rd_fifo_head + 1;
        end
        // Counter
        r_stream_rd_fifo_count <= r_stream_rd_fifo_count + RD_FIFO_COUNT_WIDTH'(w_stream_rd_fifo_push) - RD_FIFO_COUNT_WIDTH'(w_stream_rd_fifo_pop);
      end
    end

    // Per stream beat index management
    // Target signal: r_stream_rd_beat_idx -> next expected 32B beat (0 = first, 1 = second)
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_stream_rd_beat_idx[stream_id] <= 0;
      end
      else if (w_subch_stream_r_handshake) begin
        r_stream_rd_beat_idx[stream_id] <= !r_stream_rd_beat_idx[stream_id];
      end
    end
  end

  //----------- Subchannel read response selection --------------------------------------------------
  // Target signal: w_subch_r_handshake - a 32B read response transfers from the selected subchannel this cycle -> Read response order per ID and Read response FIFO and output
  //                w_subch_rid - stream ID of the selected subchannel's read response -> Read response order per ID and Read response FIFO and output
  //                w_subch_rdata - 32B read data beat from the selected subchannel -> Read response FIFO and output
  logic r_rd_priority_subch1;
  logic w_rd_select_subch_idx;
  wire w_ch_rd_resp_fifo_ready;
  wire [1:0] w_subch_r_can_transfer;
  wire [255:0] w_subch_rdata;

  // Only the second 32B beat needs space in the channel response FIFO
  assign w_subch_r_can_transfer[0] = mem_subch[0].rvalid && (!r_stream_rd_beat_idx[mem_subch[0].rid] || w_ch_rd_resp_fifo_ready);
  assign w_subch_r_can_transfer[1] = mem_subch[1].rvalid && (!r_stream_rd_beat_idx[mem_subch[1].rid] || w_ch_rd_resp_fifo_ready);
  assign w_subch_rdata = w_rd_select_subch_idx ? mem_subch[1].rdata : mem_subch[0].rdata;

  assign w_subch_r_handshake = (mem_subch[0].rvalid && mem_subch[0].rready) || (mem_subch[1].rvalid && mem_subch[1].rready);
  assign w_subch_rid = w_rd_select_subch_idx ? mem_subch[1].rid : mem_subch[0].rid;
  assign mem_subch[0].rready = w_subch_r_can_transfer[0] && !w_rd_select_subch_idx;
  assign mem_subch[1].rready = w_subch_r_can_transfer[1] && w_rd_select_subch_idx;

  // Read data channel selection
  // Target signal: w_rd_select_subch_idx - selects the read response from subchannel 0 or 1 -> subchannel RREADY, RID and RDATA selection
  always_comb begin
    if (w_subch_r_can_transfer[0] && w_subch_r_can_transfer[1]) begin // Select higher priority if both can transfer
      w_rd_select_subch_idx = r_rd_priority_subch1;
    end
    else begin
      w_rd_select_subch_idx = w_subch_r_can_transfer[1];
    end
  end

  // Target signal: r_rd_priority_subch1 - which subchannel wins when both can transfer (0 = subchannel 0, 1 = subchannel 1) -> w_rd_select_subch_idx
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_rd_priority_subch1 <= 0;
    end
    else if (w_subch_r_can_transfer[0] && w_subch_r_can_transfer[1]) begin
      r_rd_priority_subch1 <= !r_rd_priority_subch1;
    end
  end

  //----------- Read response FIFO and output -------------------------------------------------------
  // Target signal: w_ch_rd_resp_fifo_ready - the FIFO can accept a complete 64B response this cycle, including when another response leaves -> Subchannel read response selection
  localparam RD_PAIR_FIFO_AW = (RD_RESP_FIFO_DEPTH > 1) ? $clog2(RD_RESP_FIFO_DEPTH) : 1;
  localparam RD_PAIR_FIFO_COUNT_WIDTH = $clog2(RD_RESP_FIFO_DEPTH + 1);
  localparam [RD_PAIR_FIFO_AW-1:0] RD_PAIR_FIFO_LAST = RD_PAIR_FIFO_AW'(RD_RESP_FIFO_DEPTH - 1);

  (* ram_style = "distributed" *) logic [255:0] r_stream_rd_first_data[`STREAM_NUM-1:0]; // Buffer for the first 32B of the 64B data
  (* ram_style = "distributed" *) logic [255:0] r_ch_rd_resp_fifo_first[0:RD_RESP_FIFO_DEPTH-1]; // FIFO for the first 32B
  (* ram_style = "distributed" *) logic [255:0] r_ch_rd_resp_fifo_second[0:RD_RESP_FIFO_DEPTH-1]; // FIFO for the second 32B
  (* ram_style = "distributed" *) logic [`STREAM_ID_WIDTH-1:0] r_ch_rd_resp_fifo_id[0:RD_RESP_FIFO_DEPTH-1]; // FIFO for the rid indices
  logic [RD_PAIR_FIFO_AW-1:0] r_ch_rd_resp_fifo_head, r_ch_rd_resp_fifo_tail;
  logic [RD_PAIR_FIFO_COUNT_WIDTH-1:0] r_ch_rd_resp_fifo_count;
  logic r_second_beat;

  wire w_rd_pair_first_accept;
  wire w_rd_pair_fifo_push;
  wire w_ch_r_handshake;
  wire w_ch_rd_resp_done;

  assign w_rd_pair_first_accept = w_subch_r_handshake && !r_stream_rd_beat_idx[w_subch_rid]; // The first 32B from the 64B
  assign w_rd_pair_fifo_push = w_subch_r_handshake && r_stream_rd_beat_idx[w_subch_rid];

  assign w_ch_r_handshake = mem_ch.rvalid && mem_ch.rready; // Upstream rdata handshake (32B)
  assign w_ch_rd_resp_done = w_ch_r_handshake && r_second_beat; // Upstream transaction finished (64B)
  assign w_ch_rd_resp_fifo_ready = (r_ch_rd_resp_fifo_count < RD_PAIR_FIFO_COUNT_WIDTH'(RD_RESP_FIFO_DEPTH)) || w_ch_rd_resp_done;

  assign mem_ch.rvalid = (r_ch_rd_resp_fifo_count != 0);
  assign mem_ch.rid = r_ch_rd_resp_fifo_id[r_ch_rd_resp_fifo_head];
  assign mem_ch.rdata = r_second_beat ? r_ch_rd_resp_fifo_second[r_ch_rd_resp_fifo_head] : r_ch_rd_resp_fifo_first[r_ch_rd_resp_fifo_head];

  // Target signal: r_stream_rd_first_data - first 32B beat held for each stream until its second beat arrives -> r_ch_rd_resp_fifo_first
  //                r_second_beat - next 32B beat to send upstream (0 = lower, 1 = upper) -> mem_ch.rdata and w_ch_rd_resp_done
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_second_beat <= 0;
    end
    else begin
      if (w_rd_pair_first_accept) begin // Buffer first 32B, from subchannels
        r_stream_rd_first_data[w_subch_rid] <= w_subch_rdata;
      end
      if (w_ch_r_handshake) begin // 32B toggler, to channels
        r_second_beat <= !r_second_beat;
      end
    end
  end

  // r_ch_rd_resp_fifo management logic
  // Target signal: r_ch_rd_resp_fifo_first - lower 32B of each assembled response -> mem_ch.rdata
  //                r_ch_rd_resp_fifo_second - upper 32B of each assembled response -> mem_ch.rdata
  //                r_ch_rd_resp_fifo_id - stream ID shared by both beats of each response -> mem_ch.rid
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_ch_rd_resp_fifo_tail <= 0;
      r_ch_rd_resp_fifo_head <= 0;
      r_ch_rd_resp_fifo_count <= 0;
    end
    else begin
      if (w_rd_pair_fifo_push) begin // Producer
        r_ch_rd_resp_fifo_first[r_ch_rd_resp_fifo_tail] <= r_stream_rd_first_data[w_subch_rid];
        r_ch_rd_resp_fifo_second[r_ch_rd_resp_fifo_tail] <= w_subch_rdata;
        r_ch_rd_resp_fifo_id[r_ch_rd_resp_fifo_tail] <= w_subch_rid;
        r_ch_rd_resp_fifo_tail <= (r_ch_rd_resp_fifo_tail == RD_PAIR_FIFO_LAST) ? 0 : r_ch_rd_resp_fifo_tail + 1;
      end
      if (w_ch_rd_resp_done) begin // Consumer
        r_ch_rd_resp_fifo_head <= (r_ch_rd_resp_fifo_head == RD_PAIR_FIFO_LAST) ? 0 : r_ch_rd_resp_fifo_head + 1;
      end
      // Counter
      r_ch_rd_resp_fifo_count <= r_ch_rd_resp_fifo_count + RD_PAIR_FIFO_COUNT_WIDTH'(w_rd_pair_fifo_push) - RD_PAIR_FIFO_COUNT_WIDTH'(w_ch_rd_resp_done);
    end
  end


  //----------- Memory Controllers Modules ------------------------------------------------------------------
  lp_phy_subch_if lp_subch_phy[0:1] ();
  assign lp_phy.subch0.cs = lp_subch_phy[0].cs;
  assign lp_phy.subch0.ca_r = lp_subch_phy[0].ca_r;
  assign lp_phy.subch0.ca_f = lp_subch_phy[0].ca_f;
  assign lp_phy.subch0.write_dq = lp_subch_phy[0].write_dq;
  assign lp_subch_phy[0].read_dq = lp_phy.subch0.read_dq;

  assign lp_phy.subch1.cs = lp_subch_phy[1].cs;
  assign lp_phy.subch1.ca_r = lp_subch_phy[1].ca_r;
  assign lp_phy.subch1.ca_f = lp_subch_phy[1].ca_f;
  assign lp_phy.subch1.write_dq = lp_subch_phy[1].write_dq;
  assign lp_subch_phy[1].read_dq = lp_phy.subch1.read_dq;

  // Subchannel 0 memory controller
  mem_ctrl_subch_top #(
    .READ_DEPTH(READ_DEPTH),
    .WRITE_DEPTH(WRITE_DEPTH),
    .TICKET_NUM(TICKET_NUM),
    .B_PENDING_WIDTH($clog2(`STREAM_NUM * TICKET_NUM + 2))
  ) u_mem_ctrl_subch0 (
    .clk(clk),
    .rstn(rstn),
    .mem_subch(mem_subch[0]),
    .lp_subch_phy(lp_subch_phy[0])
  );

  // Subchannel 1 memory controller
  mem_ctrl_subch_top #(
    .READ_DEPTH(READ_DEPTH),
    .WRITE_DEPTH(WRITE_DEPTH),
    .TICKET_NUM(TICKET_NUM),
    .B_PENDING_WIDTH($clog2(`STREAM_NUM * TICKET_NUM + 2))
  ) u_mem_ctrl_subch1 (
    .clk(clk),
    .rstn(rstn),
    .mem_subch(mem_subch[1]),
    .lp_subch_phy(lp_subch_phy[1])
  );

endmodule
