`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// addr_translator module
// Queue 32B subchannel requests and decode each selected address
// Target operating frequency: 100MHz

module addr_translator #(
    parameter int READ_DEPTH = `SUBCH_RD_ADDR_DEPTH,                    // 32B read addresses per subchannel
    parameter int WRITE_DEPTH = `SUBCH_WR_ADDR_DEPTH,                   // 32B write addresses per subchannel
    parameter int WRITE_HIGH = WRITE_DEPTH - 1,                         // Queued writes that start a write drain under read pressure
    parameter int WRITE_LOW = 0,                                        // Queued writes at or below which pending reads regain priority
    parameter int READ_IDLE_CYCLES = 160,                               // Idle read cycles before a pending write starts a drain
    parameter int MAX_HEAD_WAIT = 16384,                                // Normal wait limit for a queued read or write
    parameter int MAX_WRITE_WAIT = 32768,                               // Cycles without a write dequeue before writes become overdue under read pressure
    parameter int READ_PRESSURE_CYCLES = 512,                           // Cycles to retain read pressure after the read count falls below its threshold
    parameter int READ_ONLY_DEPTH = 3,                                  // Read entries available without recent, pending writes
    parameter int READ_PRESSURE_LEVEL = 4,                              // Queued reads that renew the read-pressure counter
    parameter int WRITE_ACTIVITY_CYCLES = 24,                           // Cycles a newly accepted write counts as recent
    parameter int WRITE_HIGH_NORMAL = WRITE_HIGH < 72 ? WRITE_HIGH : 72 // Queued writes that start a write drain without read pressure
  )(
    // System signals
    input                          clk,
    input                          rstn,

    // Read and write address channels
    input [31:0]                   rd_addr,
    input                          rd_addr_valid,
    input [`STREAM_ID_WIDTH-1:0]   rd_addr_id,
    output logic                   rd_addr_ready,
    input [31:0]                   wr_addr,
    input                          wr_addr_valid,
    input [`STREAM_ID_WIDTH-1:0]   wr_addr_id,
    output logic                   wr_addr_ready,

    // Internal command
    input                          o_ready,
    output                         o_valid,
    output [`STREAM_ID_WIDTH-1:0]  o_stream_id,
    output [`TRNS_MDATA_WIDTH-1:0] o_trns_mdata,
    output [1:0]                   o_trns_ba,
    output [1:0]                   o_trns_bg
  );

  //----------- Read and write address queues -----------------------------------------------------
  // Target signal: r_rd_addr, r_rd_id - 32B addresses and stream IDs in read arrival order -> Read selection
  //                r_wr_addr, r_wr_id - 32B addresses and stream IDs in write FIFO order -> Command output
  //                r_rd_count, r_wr_count - number of queued requests -> Address inputs and Read/write priority
  localparam bit SINGLE_ENTRY = READ_DEPTH == 1 && WRITE_DEPTH == 1;
  localparam int RD_AW = READ_DEPTH > 1 ? $clog2(READ_DEPTH) : 1;
  localparam int WR_AW = WRITE_DEPTH > 1 ? $clog2(WRITE_DEPTH) : 1;
  localparam int RD_CW = $clog2(READ_DEPTH + 1);
  localparam int WR_CW = $clog2(WRITE_DEPTH + 1);

  logic [26:0] r_rd_addr[0:READ_DEPTH-1];
  logic [`STREAM_ID_WIDTH-1:0] r_rd_id[0:READ_DEPTH-1];
  logic [RD_CW-1:0] r_rd_count;
  wire [RD_AW-1:0] w_rd_index;
  wire w_rd_push, w_rd_pop;

  logic [26:0] r_wr_addr[0:WRITE_DEPTH-1];
  logic [`STREAM_ID_WIDTH-1:0] r_wr_id[0:WRITE_DEPTH-1];
  logic [WRITE_DEPTH-1:0] r_wr_valid;
  logic [WR_AW-1:0] r_wr_head, r_wr_tail;
  logic [WR_CW-1:0] r_wr_count;
  wire w_wr_push, w_wr_pop;

  // Target signal: r_rd_addr, r_rd_id - ordered read entries -> conflict check, read selection and command output
  //                r_rd_count - number of valid entries starting at index 0 -> read admission and scheduling
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_rd_count <= 0;
    end
    else begin
      if (w_rd_pop) begin // Close the gap left by the selected read
        for (int i = 0; i < READ_DEPTH - 1; i++) begin
          if (i >= w_rd_index) begin
            r_rd_addr[i] <= r_rd_addr[i + 1];
            r_rd_id[i] <= r_rd_id[i + 1];
          end
        end
      end
      if (w_rd_push) begin // Append after any pop in this cycle
        r_rd_addr[RD_AW'(r_rd_count - RD_CW'(w_rd_pop))] <= rd_addr[31:5];
        r_rd_id[RD_AW'(r_rd_count - RD_CW'(w_rd_pop))] <= rd_addr_id;
      end
      r_rd_count <= r_rd_count + RD_CW'(w_rd_push) - RD_CW'(w_rd_pop);
    end
  end

  // Target signal: r_wr_addr, r_wr_id - queued write address and stream ID -> command output
  //                r_wr_valid - occupied write slots -> read conflict check
  //                r_wr_head, r_wr_tail - next write to issue and next slot to fill -> write FIFO
  //                r_wr_count - number of queued writes -> write admission and scheduling
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_wr_head <= 0;
      r_wr_tail <= 0;
      r_wr_count <= 0;
      r_wr_valid <= 0;
    end
    else begin
      if (w_wr_pop) begin
        r_wr_valid[r_wr_head] <= 1'b0;
        r_wr_head <= r_wr_head == WR_AW'(WRITE_DEPTH - 1) ? 0 : r_wr_head + 1'b1;
      end
      if (w_wr_push) begin
        r_wr_addr[r_wr_tail] <= wr_addr[31:5];
        r_wr_id[r_wr_tail] <= wr_addr_id;
        r_wr_valid[r_wr_tail] <= 1'b1;
        r_wr_tail <= r_wr_tail == WR_AW'(WRITE_DEPTH - 1) ? 0 : r_wr_tail + 1'b1;
      end
      r_wr_count <= r_wr_count + WR_CW'(w_wr_push) - WR_CW'(w_wr_pop);
    end
  end

  //----------- Address inputs --------------------------------------------------------------------
  // Target signal: rd_addr_ready, wr_addr_ready - address can enter its queue -> subchannel input
  //                w_rd_push, w_wr_push - accepted read or write address -> address queues
  localparam int RD_ONLY_LIMIT = READ_ONLY_DEPTH < READ_DEPTH ? READ_ONLY_DEPTH : READ_DEPTH;
  localparam int ACTIVITY_W = WRITE_ACTIVITY_CYCLES > 0 ? $clog2(WRITE_ACTIVITY_CYCLES + 1) : 1;

  logic w_rd_conflict, w_wr_conflict;
  logic r_tie_write;
  logic [ACTIVITY_W-1:0] r_write_activity;
  wire w_same_input;
  wire [RD_CW-1:0] w_rd_limit;

  // Target signal: w_rd_conflict - a queued write targets the incoming read address -> rd_addr_ready and write priority
  //                w_wr_conflict - a queued read targets the incoming write address -> wr_addr_ready and read priority
  always_comb begin
    w_rd_conflict = 1'b0;
    for (int i = 0; i < WRITE_DEPTH; i++) begin
      if (r_wr_valid[i] && r_wr_addr[i] == rd_addr[31:5]) w_rd_conflict = 1'b1;
    end
    w_wr_conflict = 1'b0;
    for (int i = 0; i < READ_DEPTH; i++) begin
      if (i < r_rd_count && r_rd_addr[i] == wr_addr[31:5]) w_wr_conflict = 1'b1;
    end
  end

  assign w_rd_limit = (r_wr_count != 0 && r_write_activity != 0) ? RD_CW'(READ_DEPTH) : RD_CW'(RD_ONLY_LIMIT);
  assign w_same_input = rd_addr_valid && wr_addr_valid && rd_addr[31:5] == wr_addr[31:5];
  assign rd_addr_ready = (r_rd_count < w_rd_limit || (r_rd_count == w_rd_limit && w_rd_pop)) && !w_rd_conflict && !(w_same_input && r_tie_write);
  assign wr_addr_ready = (r_wr_count < WR_CW'(WRITE_DEPTH) || (SINGLE_ENTRY && w_wr_pop)) && !w_wr_conflict && !(w_same_input && !r_tie_write);
  assign w_rd_push = rd_addr_valid && rd_addr_ready;
  assign w_wr_push = wr_addr_valid && wr_addr_ready;

  // Target signal: r_tie_write - next priority for simultaneous requests to the same address -> address ready signals
  //                r_write_activity - cycles left after the last accepted write -> w_rd_limit
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_tie_write <= 0;
      r_write_activity <= '0;
    end
    else begin
      if (w_same_input && (w_wr_push || w_rd_push)) r_tie_write <= w_rd_push;

      if (w_wr_push) r_write_activity <= ACTIVITY_W'(WRITE_ACTIVITY_CYCLES);
      else if (r_write_activity != 0) r_write_activity <= r_write_activity - 1'b1;
    end
  end

  //----------- Read/write priority ---------------------------------------------------------------
  // Target signal: w_write_mode - preferred direction for the next request (0 = read, 1 = write) -> Command output
  logic w_write_mode;

  if (SINGLE_ENTRY) begin : gen_single_entry_priority
    logic r_write_first;

    assign w_write_mode = r_wr_count != 0 && (r_rd_count == 0 || r_write_first);

    // Target signal: r_write_first - alternate priority each clock unless the selected command is stalled
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_write_first <= 1'b0;
      end
      else begin
        if (!o_valid || o_ready) r_write_first <= !r_write_first;
      end
    end
  end
  else begin : gen_queue_priority
    localparam int WRITE_NORMAL_LEVEL = WRITE_HIGH_NORMAL < WRITE_HIGH ? WRITE_HIGH_NORMAL : WRITE_HIGH;
    localparam int PRESSURE_W = READ_PRESSURE_CYCLES > 0 ? $clog2(READ_PRESSURE_CYCLES + 1) : 1;
    localparam int IDLE_W = READ_IDLE_CYCLES > 0 ? $clog2(READ_IDLE_CYCLES + 1) : 1;
    localparam int WAIT_W = MAX_HEAD_WAIT > 0 ? $clog2(MAX_HEAD_WAIT + 1) : 1;
    localparam int MAX_WAIT = MAX_HEAD_WAIT > MAX_WRITE_WAIT ? MAX_HEAD_WAIT : MAX_WRITE_WAIT;
    localparam int WR_WAIT_W = MAX_WAIT > 0 ? $clog2(MAX_WAIT + 1) : 1;

    logic r_write_mode;
    logic [PRESSURE_W-1:0] r_read_pressure_cycles;
    logic [IDLE_W-1:0] r_read_idle;
    logic [WAIT_W-1:0] r_rd_wait;
    logic [WR_WAIT_W-1:0] r_wr_wait;
    wire [WR_CW-1:0] w_write_drain_level;
    wire w_read_overdue, w_write_overdue;

    // Target signal: r_read_pressure_cycles - cycles left under read pressure -> write drain level and write wait threshold
    //                r_read_idle - cycles without a queued or incoming read -> idle write drain
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_read_pressure_cycles <= '0;
        r_read_idle <= 0;
      end
      else begin
        if (r_rd_count >= RD_CW'(READ_PRESSURE_LEVEL < READ_DEPTH ? READ_PRESSURE_LEVEL : READ_DEPTH)) r_read_pressure_cycles <= PRESSURE_W'(READ_PRESSURE_CYCLES);
        else if (r_read_pressure_cycles != 0) r_read_pressure_cycles <= r_read_pressure_cycles - 1'b1;

        if (r_rd_count != 0 || rd_addr_valid) r_read_idle <= 0;
        else if (r_read_idle < IDLE_W'(READ_IDLE_CYCLES)) r_read_idle <= r_read_idle + 1'b1;
      end
    end

    // Target signal: r_rd_wait - cycles with a queued read since the last read dequeue -> w_read_overdue
    //                r_wr_wait - cycles with a queued write since the last write dequeue -> w_write_overdue
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_rd_wait <= 0;
        r_wr_wait <= 0;
      end
      else begin
        if (w_rd_pop || r_rd_count == 0) r_rd_wait <= 0;
        else if (r_rd_wait < WAIT_W'(MAX_HEAD_WAIT)) r_rd_wait <= r_rd_wait + 1'b1;

        if (w_wr_pop || r_wr_count == 0) r_wr_wait <= 0;
        else if (r_wr_wait < WR_WAIT_W'(MAX_WRITE_WAIT)) r_wr_wait <= r_wr_wait + 1'b1;
      end
    end

    assign w_write_drain_level = r_read_pressure_cycles != 0 ? WR_CW'(WRITE_HIGH) : WR_CW'(WRITE_NORMAL_LEVEL);
    assign w_read_overdue = r_rd_count != 0 && r_rd_wait == WAIT_W'(MAX_HEAD_WAIT);
    assign w_write_overdue = r_wr_wait == WR_WAIT_W'(MAX_WRITE_WAIT) || (r_wr_wait >= WR_WAIT_W'(MAX_HEAD_WAIT) && r_read_pressure_cycles == 0);

    // Target signal: w_write_mode - next preference after wait limits, address conflicts and drain thresholds -> r_write_mode and w_send_write
    always_comb begin
      w_write_mode = r_write_mode;
      if (r_wr_count == 0) w_write_mode = 1'b0;
      else if (w_read_overdue && w_write_overdue) w_write_mode = r_write_mode;
      else if (w_read_overdue) w_write_mode = 1'b0;
      else if (w_write_overdue) w_write_mode = 1'b1;
      else if ((rd_addr_valid && w_rd_conflict) && !(wr_addr_valid && w_wr_conflict)) w_write_mode = 1'b1;
      else if ((wr_addr_valid && w_wr_conflict) && !(rd_addr_valid && w_rd_conflict)) w_write_mode = 1'b0;
      else if (r_wr_count >= w_write_drain_level) w_write_mode = 1'b1;
      else if (r_rd_count == 0 && !rd_addr_valid && r_read_idle >= IDLE_W'(READ_IDLE_CYCLES)) w_write_mode = 1'b1;
      else if (r_wr_count <= WR_CW'(WRITE_LOW) && (r_rd_count != 0 || rd_addr_valid)) w_write_mode = 1'b0;
    end

    // Target signal: r_write_mode - saved direction between drain thresholds -> w_write_mode
    always_ff @(posedge clk) begin
      if (!rstn) begin
        r_write_mode <= 0;
      end
      else begin
        r_write_mode <= w_write_mode;
      end
    end
  end

  //----------- Read selection --------------------------------------------------------------------
  // Target signal: w_rd_index - selected read queue entry -> read dequeue and command output
  localparam int MAX_READ_BYPASS = 4;
  localparam int BYPASS_WIDTH = $clog2(MAX_READ_BYPASS + 1);

  logic [15:0] r_row_known;
  logic [`ROW_ADDR_WIDTH-1:0] r_last_row[0:15];
  logic [BYPASS_WIDTH-1:0] r_bypass_count;
  logic [`STREAM_NUM-1:0] w_seen_stream;
  logic w_found;
  logic [RD_AW-1:0] w_candidate_index, r_held_index;
  logic r_held, r_held_write;
  wire [3:0] w_issue_bank;
  wire w_cmd_handshake, w_send_write;

  // Target signal: w_candidate_index - oldest stream head with a predicted row miss, or 0 -> w_rd_index
  always_comb begin
    logic [3:0] bank;
    logic row_miss;
    w_seen_stream = 0;
    w_found = 0;
    w_candidate_index = 0;
    for (int i = 0; i < READ_DEPTH; i++) begin
      bank = {r_rd_addr[i][9], r_rd_addr[i][0], r_rd_addr[i][8:7]};
      row_miss = !r_row_known[bank] || (r_rd_addr[i][26:10] != r_last_row[bank]);
      if (i < r_rd_count) begin
        if (row_miss && !w_seen_stream[r_rd_id[i]] && !w_found) begin
          w_candidate_index = RD_AW'(i);
          w_found = 1;
        end
        w_seen_stream[r_rd_id[i]] = 1;
      end
    end
  end

  assign w_rd_index = r_held && !r_held_write ? r_held_index : (w_found && r_bypass_count < BYPASS_WIDTH'(MAX_READ_BYPASS) ? w_candidate_index : 0);
  assign w_issue_bank = {o_trns_bg, o_trns_ba};

  // Target signal: r_row_known - bank has issued an address since reset -> row-miss prediction
  //                r_last_row - last row issued to each bank -> row-miss prediction
  //                r_bypass_count - consecutive reads that bypassed the oldest entry -> w_rd_index
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_row_known <= 0;
      r_bypass_count <= 0;
    end
    else begin
      if (w_cmd_handshake) begin
        r_row_known[w_issue_bank] <= 1'b1;
        r_last_row[w_issue_bank] <= o_trns_mdata[`TRNS_MDATA_ROW_OFFSET+:`ROW_ADDR_WIDTH];
      end

      if (w_rd_pop) begin
        if (w_rd_index == 0) r_bypass_count <= 0;
        else r_bypass_count <= r_bypass_count + 1'b1;
      end
    end
  end

  //----------- Command output --------------------------------------------------------------------
  // Target signal: o_valid, o_stream_id - selected request and its stream ID -> cmd_issue
  //                o_trns_mdata, o_trns_ba, o_trns_bg - row, column, direction and bank of the request -> cmd_issue
  //                w_rd_pop, w_wr_pop - accepted read or write command -> address queues and wait counters
  wire [31:0] w_addr;

  assign w_send_write = r_held ? r_held_write : w_write_mode;
  assign o_valid = w_send_write ? r_wr_count != 0 : r_rd_count != 0;
  assign w_cmd_handshake = o_valid && o_ready;
  assign w_wr_pop = w_cmd_handshake && w_send_write;
  assign w_rd_pop = w_cmd_handshake && !w_send_write;
  assign w_addr = w_send_write ? {r_wr_addr[r_wr_head], 5'b0} : {r_rd_addr[w_rd_index], 5'b0};
  assign o_stream_id = w_send_write ? r_wr_id[r_wr_head] : r_rd_id[w_rd_index];
  assign o_trns_mdata[`TRNS_MDATA_ROW_OFFSET+:`ROW_ADDR_WIDTH] = w_addr[15+:`ROW_ADDR_WIDTH];
  assign o_trns_mdata[`TRNS_MDATA_COL_OFFSET+:`COL_ADDR_WIDTH] = w_addr[6+:`COL_ADDR_WIDTH];
  assign o_trns_mdata[`TRNS_MDATA_R_OFFSET] = !w_send_write;
  assign o_trns_mdata[`TRNS_MDATA_W_OFFSET] = w_send_write;
  assign o_trns_ba = w_addr[12+:2];
  assign o_trns_bg = {w_addr[14], w_addr[5]};

  // Target signal: r_held - previous command stalled -> read and direction selection
  //                r_held_write - saved direction while stalled -> w_send_write
  //                r_held_index - saved read entry while stalled -> w_rd_index
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_held <= 0;
      r_held_write <= 0;
      r_held_index <= 0;
    end
    else begin
      r_held <= o_valid && !o_ready;
      r_held_write <= w_send_write;
      if (o_valid && !o_ready && !w_send_write) r_held_index <= w_rd_index;
    end
  end

endmodule
