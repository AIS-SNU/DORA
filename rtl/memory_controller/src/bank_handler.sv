`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Bank request scheduling and timing for a single DRAM bank
// Target operating frequency: 100MHz

module bank_handler #(
    parameter TIMER_WIDTH = 32,
    parameter RQBUF_SIZE = 4,
    parameter ROWHIT_CAP = 8, // Maximum CAS transfers on the open row before a waiting row miss takes priority
    parameter int TICKET_IDX_WIDTH = `TICKET_IDX_WIDTH
  )(
    input                              clk,
    input                              rstn,

    // Bank scheduling
    input                              i_write_active,
    input                              i_prefer_write,
    input                              i_drain_pending,

    // Request from cmd_issue
    output                             i_ready,
    input                              i_valid,
    input [`STREAM_ID_WIDTH-1:0]       i_stream_id,
    input [`TRNS_MDATA_WIDTH-1:0]      i_trns_mdata,
    input [TICKET_IDX_WIDTH-1:0]      i_ticket_idx,

    // All-bank precharge and bank status for ref_handler
    input                              i_prea,
    output                             ref_ready,
    output                             pre_ready,

    // ACT and PRE commands to bank_arbiter
    output                             o_nc_cmd_valid,
    input                              o_nc_cmd_ready,
    output [`NC_CMD_MDATA_WIDTH-1:0]   o_nc_cmd_mdata,

    // Read and write commands to bank_arbiter
    output                             o_cas_cmd_valid,
    input                              o_cas_cmd_ready,
    output [`CAS_CMD_MDATA_WIDTH-1:0]  o_cas_cmd_mdata,

    // Bank group and global timer status and start pulses
    input [`BG_INTERNAL_TIME_NUM-1:0]  tm_in_bg_internal_timer,
    output [`BG_INTERNAL_TIME_NUM-1:0] tm_out_bg_internal_timer,
    input [`GLOB_TIME_NUM-1:0]         tm_in_glob_timer,
    output [`GLOB_TIME_NUM-1:0]        tm_out_glob_timer,

    // Active request tags and bank pressure for bank_arbiter
    output [`STREAM_ID_WIDTH-1:0]      o_stream_id,
    output [TICKET_IDX_WIDTH-1:0]     o_ticket_idx,
    output [3:0]                       o_rd_pressure,
    output                             o_cas_write_pending,
    output [3:0]                       o_wr_pressure
  );

  //----------- Active request ----------------------------------------------------------------------
  // Target signal: ref_ready - bank has no active request -> ref_handler
  //                o_stream_id, o_ticket_idx - stream and ticket of the active request -> bank_arbiter
  //                o_cas_write_pending - active write is waiting to issue CAS -> bank_arbiter
  typedef enum logic [1:0] {
    RQ_IDLE = 2'd0,
    ROW_HIT = 2'd1,
    ROW_MISS_ACT = 2'd2,
    ROW_MISS_PRE = 2'd3
  } request_state_t;

  request_state_t rq_state, n_rq_state;
  logic [`ROW_ADDR_WIDTH-1:0] r_req_row_addr, n_req_row_addr;
  logic [`COL_ADDR_WIDTH-1:0] r_req_col_addr, n_req_col_addr;
  logic [`TRNS_TYPE_NUM-1:0] r_op, n_op;
  logic [`STREAM_ID_WIDTH-1:0] r_o_stream_id, n_o_stream_id;
  logic [TICKET_IDX_WIDTH-1:0] r_o_ticket_idx, n_o_ticket_idx;
  wire w_ref_ready;

  assign w_ref_ready = rq_state == RQ_IDLE;
  assign ref_ready = w_ref_ready;
  assign o_stream_id = r_o_stream_id;
  assign o_ticket_idx = r_o_ticket_idx;
  assign o_cas_write_pending = rq_state == ROW_HIT && r_op[1];

  // Target signal: rq_state - command needed by the active request -> Request FSM and ref_ready
  //                r_req_row_addr, r_req_col_addr, r_op - row, column and operation selected from the buffer -> bank activation, command issue and pressure counts
  //                r_o_stream_id, r_o_ticket_idx - tags saved when the request leaves the buffer -> o_stream_id and o_ticket_idx
  always_ff @(posedge clk) begin
    if (!rstn) begin
      rq_state <= RQ_IDLE;
      r_req_row_addr <= 0;
      r_req_col_addr <= 0;
      r_op <= 0;
      r_o_stream_id <= 0;
      r_o_ticket_idx <= 0;
    end
    else begin
      rq_state <= n_rq_state;
      r_req_row_addr <= n_req_row_addr;
      r_req_col_addr <= n_req_col_addr;
      r_op <= n_op;
      r_o_stream_id <= n_o_stream_id;
      r_o_ticket_idx <= n_o_ticket_idx;
    end
  end

  //----------- Request buffer and admission --------------------------------------------------------
  // Target signal: i_ready - incoming request can enter a free slot this cycle -> cmd_issue
  //                o_rd_pressure, o_wr_pressure - queued and active reads and writes in this bank -> bank_arbiter
  //                r_age_older - relative arrival order of occupied slots -> hazard checks and oldest request selection
  localparam logic [3:0] READ_ACTIVE_LIMIT = 4'd3;

  logic [`TRNS_MDATA_WIDTH-1:0] r_buf_trns_mdata[RQBUF_SIZE-1:0];
  logic [`STREAM_ID_WIDTH-1:0] r_buf_stream_id[RQBUF_SIZE-1:0];
  logic [TICKET_IDX_WIDTH-1:0] r_buf_ticket_idx[RQBUF_SIZE-1:0];
  logic [RQBUF_SIZE-1:0] r_buf_valid;

  logic [`TRNS_MDATA_WIDTH-1:0] n_buf_trns_mdata[RQBUF_SIZE-1:0];
  logic [`STREAM_ID_WIDTH-1:0] n_buf_stream_id[RQBUF_SIZE-1:0];
  logic [TICKET_IDX_WIDTH-1:0] n_buf_ticket_idx[RQBUF_SIZE-1:0];
  logic [RQBUF_SIZE-1:0] n_buf_valid;

  logic [RQBUF_SIZE-1:0] r_age_older[RQBUF_SIZE-1:0];
  logic [RQBUF_SIZE-1:0] n_age_older[RQBUF_SIZE-1:0];
  logic [RQBUF_SIZE-1:0] w_buf_issue;
  logic [3:0] w_rd_pressure, w_wr_pressure;
  wire w_read_space;
  logic w_i_ready;

  wire [`ROW_ADDR_WIDTH-1:0] w_buf_row_addr[RQBUF_SIZE-1:0];
  wire [`COL_ADDR_WIDTH-1:0] w_buf_col_addr[RQBUF_SIZE-1:0];
  wire [`TRNS_TYPE_NUM-1:0] w_buf_op[RQBUF_SIZE-1:0];

  for (genvar slot = 0; slot < RQBUF_SIZE; slot++) begin : gen_buf_fields
    assign w_buf_row_addr[slot] = r_buf_trns_mdata[slot][`TRNS_MDATA_ROW_OFFSET+:`ROW_ADDR_WIDTH];
    assign w_buf_col_addr[slot] = r_buf_trns_mdata[slot][`TRNS_MDATA_COL_OFFSET+:`COL_ADDR_WIDTH];
    assign w_buf_op[slot] = r_buf_trns_mdata[slot][`TRNS_MDATA_R_OFFSET+:`TRNS_TYPE_NUM];
  end

  // Limit reads only while write traffic is absent
  assign w_read_space = i_trns_mdata[`TRNS_MDATA_W_OFFSET] || i_write_active || w_wr_pressure != 0 || w_rd_pressure < READ_ACTIVE_LIMIT;
  assign i_ready = w_i_ready;
  assign o_rd_pressure = w_rd_pressure;
  assign o_wr_pressure = w_wr_pressure;

  // Target signal: w_rd_pressure, w_wr_pressure - counts include the request already removed from the buffer -> w_read_space, o_rd_pressure and o_wr_pressure
  always_comb begin
    w_rd_pressure = 4'd0;
    w_wr_pressure = 4'd0;
    for (int pressure_idx = 0; pressure_idx < RQBUF_SIZE; pressure_idx++) begin
      if (r_buf_valid[pressure_idx] && w_buf_op[pressure_idx][0]) begin
        w_rd_pressure = w_rd_pressure + 4'd1;
      end
      if (r_buf_valid[pressure_idx] && w_buf_op[pressure_idx][1]) begin
        w_wr_pressure = w_wr_pressure + 4'd1;
      end
    end
    if (rq_state != RQ_IDLE) begin
      if (r_op[0]) w_rd_pressure = w_rd_pressure + 4'd1;
      if (r_op[1]) w_wr_pressure = w_wr_pressure + 4'd1;
    end
  end

  // Target signal: w_i_ready - the first free slot accepts the incoming request -> i_ready
  //                n_buf_valid, n_buf_trns_mdata, n_buf_stream_id, n_buf_ticket_idx - slots after issue and admission -> request buffer registers
  //                n_age_older - every occupied slot precedes a new arrival -> r_age_older
  always_comb begin
    w_i_ready = 1'b0;
    for (int i = 0; i < RQBUF_SIZE; i++) begin
      n_buf_valid[i] = r_buf_valid[i];
      n_buf_trns_mdata[i] = r_buf_trns_mdata[i];
      n_buf_stream_id[i] = r_buf_stream_id[i];
      n_buf_ticket_idx[i] = r_buf_ticket_idx[i];
      n_age_older[i] = r_age_older[i];
    end

    // Release the slot selected by the request FSM
    for (int i = 0; i < RQBUF_SIZE; i++) begin
      if (r_buf_valid[i] && w_buf_issue[i]) begin
        n_buf_trns_mdata[i] = 0;
        n_buf_valid[i] = 1'b0;
        n_buf_stream_id[i] = 0;
        n_buf_ticket_idx[i] = 0;
      end
    end

    // Only slots that were free at the start of this cycle can accept a request
    for (int i = 0; i < RQBUF_SIZE; i++) begin
      if (!r_buf_valid[i] && i_valid && w_read_space && !w_i_ready) begin
        w_i_ready = 1'b1;
        n_buf_trns_mdata[i] = i_trns_mdata;
        n_buf_stream_id[i] = i_stream_id;
        n_buf_ticket_idx[i] = i_ticket_idx;
        n_buf_valid[i] = 1'b1;
        // Mark the new slot youngest, including when an old slot issues in the same cycle
        for (int j = 0; j < RQBUF_SIZE; j++) begin
          n_age_older[j][i] = r_buf_valid[j];
          n_age_older[i][j] = 1'b0;
        end
      end
    end
  end

  // Target signal: r_buf_valid, r_buf_trns_mdata - occupied slots and their row, column and operation -> pressure counts and request selection
  //                r_buf_stream_id, r_buf_ticket_idx - tags stored with each slot -> active request tags
  //                r_age_older - bit [j][i] records that slot j arrived before slot i -> hazard checks and oldest request selection
  always_ff @(posedge clk) begin
    if (!rstn) begin
      for (int i = 0; i < RQBUF_SIZE; i++) begin
        r_buf_valid[i] <= 0;
        r_buf_trns_mdata[i] <= 0;
        r_buf_stream_id[i] <= 0;
        r_buf_ticket_idx[i] <= 0;
        r_age_older[i] <= 0;
      end
    end
    else begin
      for (int i = 0; i < RQBUF_SIZE; i++) begin
        r_buf_valid[i] <= n_buf_valid[i];
        r_buf_trns_mdata[i] <= n_buf_trns_mdata[i];
        r_buf_stream_id[i] <= n_buf_stream_id[i];
        r_buf_ticket_idx[i] <= n_buf_ticket_idx[i];
        r_age_older[i] <= n_age_older[i];
      end
    end
  end

  //----------- Command outputs and handshakes ------------------------------------------------------
  // Target signal: o_nc_cmd_valid, o_nc_cmd_mdata - ACT or PRE command and row address -> bank_arbiter
  //                o_cas_cmd_valid, o_cas_cmd_mdata - read or write command and column address -> bank_arbiter
  //                w_act_handshake, w_pre_handshake, w_rd_handshake, w_wr_handshake - command accepted by the arbiter -> request FSM, bank state and timing
  logic r_o_act, n_o_act;
  logic r_o_pre, n_o_pre;
  logic [`ROW_ADDR_WIDTH-1:0] r_o_row_addr, n_o_row_addr;
  logic r_o_nc_cmd_valid, n_o_nc_cmd_valid;
  wire w_nc_cmd_handshake;
  wire w_act_handshake, w_pre_handshake;

  assign o_nc_cmd_valid = r_o_nc_cmd_valid;
  assign o_nc_cmd_mdata[`NC_CMD_MDATA_ROW_OFFSET+:`ROW_ADDR_WIDTH] = r_o_row_addr;
  assign o_nc_cmd_mdata[`NC_CMD_MDATA_ACT_OFFSET+:1] = r_o_act;
  assign o_nc_cmd_mdata[`NC_CMD_MDATA_PRE_OFFSET+:1] = r_o_pre;
  assign w_nc_cmd_handshake = o_nc_cmd_valid & o_nc_cmd_ready;
  assign w_act_handshake = r_o_act & w_nc_cmd_handshake;
  assign w_pre_handshake = r_o_pre & w_nc_cmd_handshake;

  // Target signal: r_o_act, r_o_pre, r_o_row_addr - registered operation and row -> o_nc_cmd_mdata and ACT/PRE handshakes
  //                r_o_nc_cmd_valid - ACT or PRE available for arbitration -> o_nc_cmd_valid
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_o_act <= 0;
      r_o_pre <= 0;
      r_o_row_addr <= 0;
      r_o_nc_cmd_valid <= 0;
    end
    else begin
      r_o_act <= n_o_act;
      r_o_pre <= n_o_pre;
      r_o_row_addr <= n_o_row_addr;
      r_o_nc_cmd_valid <= n_o_nc_cmd_valid;
    end
  end

  logic r_o_wr, n_o_wr;
  logic r_o_rd, n_o_rd;
  logic [`COL_ADDR_WIDTH-1:0] r_o_col_addr, n_o_col_addr;
  logic r_o_cas_cmd_valid, n_o_cas_cmd_valid;
  wire w_cas_cmd_handshake;
  wire w_wr_handshake, w_rd_handshake;

  assign o_cas_cmd_valid = r_o_cas_cmd_valid;
  assign o_cas_cmd_mdata[`CAS_CMD_MDATA_COL_OFFSET+:`COL_ADDR_WIDTH] = r_o_col_addr;
  assign o_cas_cmd_mdata[`CAS_CMD_MDATA_R_OFFSET+:1] = r_o_rd;
  assign o_cas_cmd_mdata[`CAS_CMD_MDATA_W_OFFSET+:1] = r_o_wr;
  assign o_cas_cmd_mdata[`CAS_CMD_MDATA_SYNC_OFFSET+:1] = 1'b0;
  assign w_cas_cmd_handshake = o_cas_cmd_valid & o_cas_cmd_ready;
  assign w_wr_handshake = r_o_wr & w_cas_cmd_handshake;
  assign w_rd_handshake = r_o_rd & w_cas_cmd_handshake;

  // Target signal: r_o_rd, r_o_wr, r_o_col_addr - registered operation and column -> o_cas_cmd_mdata and read/write handshakes
  //                r_o_cas_cmd_valid - read or write available for arbitration -> o_cas_cmd_valid
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_o_rd <= 0;
      r_o_wr <= 0;
      r_o_col_addr <= 0;
      r_o_cas_cmd_valid <= 0;
    end
    else begin
      r_o_rd <= n_o_rd;
      r_o_wr <= n_o_wr;
      r_o_col_addr <= n_o_col_addr;
      r_o_cas_cmd_valid <= n_o_cas_cmd_valid;
    end
  end

  //----------- Bank state FSM ----------------------------------------------------------------------
  // Target signal: bank_state - activation, open row or precharge phase -> command timing and request selection
  //                r_open_row_addr - row opened by the last accepted ACT -> row hit and miss selection
  typedef enum logic [2:0] {
    BANK_IDLE = 3'd0,
    ACT_W = 3'd1,
    ACT_R = 3'd2,
    ROW_OPEN = 3'd3,
    PRECHARGE = 3'd4
  } bank_state_t;

  bank_state_t bank_state, n_bank_state;
  logic [TIMER_WIDTH:0] r_cnt, n_cnt;
  logic [`ROW_ADDR_WIDTH-1:0] r_open_row_addr, n_open_row_addr;

  // Target signal: n_bank_state, n_cnt - next phase and elapsed bank timing cycles -> bank_state and r_cnt
  //                n_open_row_addr - row latched on ACT and cleared on precharge -> r_open_row_addr
  always_comb begin
    n_bank_state = bank_state;
    n_cnt = r_cnt;
    n_open_row_addr = r_open_row_addr;
    case (bank_state)
      BANK_IDLE: begin
        if (w_act_handshake) begin
          n_bank_state = ACT_W;
          n_open_row_addr = r_req_row_addr;
        end
      end
      ACT_W: begin
        if (r_cnt == `nRCDw - 1) begin
          n_bank_state = ACT_R;
        end
        n_cnt = r_cnt + 1;
      end
      ACT_R: begin
        if (r_cnt == `nRCDr - 1) begin
          n_bank_state = ROW_OPEN;
        end
        n_cnt = r_cnt + 1;
      end
      ROW_OPEN: begin
        if (r_cnt < `nRAS - 1) begin
          n_cnt = r_cnt + 1;
        end
        if (w_pre_handshake) begin
          n_bank_state = PRECHARGE;
          n_cnt = 0;
          n_open_row_addr = 0;
        end
        if (i_prea) begin
          n_bank_state = BANK_IDLE;
          n_cnt = 0;
          n_open_row_addr = 0;
        end
      end
      PRECHARGE: begin
        // ACT takes two more command/address words than PRE, so release early to meet physical nRPpb
        if (r_cnt == `nRPpb - 5) begin
          n_bank_state = BANK_IDLE;
          n_cnt = 0;
        end
        else begin
          n_cnt = r_cnt + 1;
        end
      end
      default: n_bank_state = bank_state;
    endcase
  end

  // Target signal: bank_state - current bank phase -> command timing and request selection
  //                r_cnt - cycles since ACT or PRE -> activation, tRAS and precharge timing
  //                r_open_row_addr - currently open row -> row hit and miss selection
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_cnt <= 0;
      bank_state <= BANK_IDLE;
      r_open_row_addr <= 0;
    end
    else begin
      r_cnt <= n_cnt;
      bank_state <= n_bank_state;
      r_open_row_addr <= n_open_row_addr;
    end
  end

  //----------- Command timing ----------------------------------------------------------------------
  // Target signal: w_rd_allowed, w_wr_allowed, w_act_allowed, w_pre_allowed - bank and shared timers permit each command -> Request FSM
  //                pre_ready - bank can accept precharge -> ref_handler
  //                tm_out_bg_internal_timer, tm_out_glob_timer - start pulses for accepted commands -> bg_timer and glob_timer
  wire t_ras, t_rtp, t_wtp_trans;
  wire t_ccdl, t_wtrl_trans, t_rtwl;
  wire t_rrd, t_ppd, t_ccds, t_wtrs_trans, t_rtws, t_faw;
  wire w_rd_allowed, w_wr_allowed, w_act_allowed, w_pre_allowed;
  wire w_bank_open;
  wire w_pre_ready;

  assign t_ras = (r_cnt == `nRAS - 1);

  // Bank group timing
  assign t_ccdl = tm_in_bg_internal_timer[`BG_INTERNAL_CCDL_OFFSET];
  assign t_wtrl_trans = tm_in_bg_internal_timer[`BG_INTERNAL_WTRL_TRANS_OFFSET];
  assign t_rtwl = tm_in_bg_internal_timer[`BG_INTERNAL_RTWL_OFFSET];

  assign tm_out_bg_internal_timer[`BG_INTERNAL_CCDL_OFFSET] = w_rd_handshake | w_wr_handshake;
  assign tm_out_bg_internal_timer[`BG_INTERNAL_WTRL_TRANS_OFFSET] = w_wr_handshake;
  assign tm_out_bg_internal_timer[`BG_INTERNAL_RTWL_OFFSET] = w_rd_handshake;

  // Global timing
  assign t_rrd = tm_in_glob_timer[`GLOB_RRD_OFFSET];
  assign t_ppd = tm_in_glob_timer[`GLOB_PPD_OFFSET];
  assign t_ccds = tm_in_glob_timer[`GLOB_CCDS_OFFSET];
  assign t_wtrs_trans = tm_in_glob_timer[`GLOB_WTRS_TRANS_OFFSET];
  assign t_rtws = tm_in_glob_timer[`GLOB_RTWS_OFFSET];
  assign t_faw = tm_in_glob_timer[`GLOB_FAW_OFFSET];

  assign tm_out_glob_timer[`GLOB_RRD_OFFSET] = w_act_handshake;
  assign tm_out_glob_timer[`GLOB_PPD_OFFSET] = w_pre_handshake;
  assign tm_out_glob_timer[`GLOB_CCDS_OFFSET] = w_rd_handshake | w_wr_handshake;
  assign tm_out_glob_timer[`GLOB_WTRS_TRANS_OFFSET] = w_wr_handshake;
  assign tm_out_glob_timer[`GLOB_RTWS_OFFSET] = w_rd_handshake;
  assign tm_out_glob_timer[`GLOB_FAW_OFFSET] = w_act_handshake;

  assign w_rd_allowed = (bank_state == ROW_OPEN) & t_ccdl & t_ccds & t_wtrl_trans & t_wtrs_trans;
  assign w_wr_allowed = (bank_state == ROW_OPEN | bank_state == ACT_R) & t_ccdl & t_ccds & t_rtwl & t_rtws;
  assign w_act_allowed = (bank_state == BANK_IDLE) & t_rrd & t_faw;
  assign w_pre_allowed = (bank_state == BANK_IDLE) | ((bank_state == ROW_OPEN) & t_ras & t_wtp_trans & t_rtp & t_ppd);
  assign w_bank_open = (bank_state == ROW_OPEN) | (bank_state == ACT_W) | (bank_state == ACT_R);
  assign w_pre_ready = w_pre_allowed;
  assign pre_ready = w_pre_ready;

  base_timer #(
    .TIME_PARAM(`nRTP + 1),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_rtp_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(w_rd_handshake),
    .o_free(t_rtp)
  );

  base_timer #(
    .TIME_PARAM(`nWTP_TRANS + 1),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_wtp_trans_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(w_wr_handshake),
    .o_free(t_wtp_trans)
  );

  //----------- Request eligibility and row hit fairness --------------------------------------------
  // Target signal: w_sched_elig - selectable slots after address hazards, direction preference and read miss priority -> Request FSM
  //                w_sched_hit_cand - selectable slots targeting the open row -> oldest row hit selection
  //                force_miss - row hit cap reached with a selectable row miss waiting -> Request FSM
  localparam logic [7:0] ROW_HITS_BEFORE_READ_MISS = 8'd4;

  logic [RQBUF_SIZE-1:0] w_blocked, w_elig;
  logic [RQBUF_SIZE-1:0] w_read_miss, w_pref_elig;
  logic [RQBUF_SIZE-1:0] w_sched_elig, w_sched_hit_cand;
  logic has_pref_elig, w_advance_read_miss;
  logic has_waiting_miss, force_miss;
  logic [7:0] r_hit_streak, n_hit_streak;

  // Target signal: r_hit_streak - CAS transfers on the current row, counted up to ROWHIT_CAP -> w_advance_read_miss and force_miss
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_hit_streak <= 0;
    end
    else begin
      r_hit_streak <= n_hit_streak;
    end
  end

  // Target signal: w_sched_elig, w_sched_hit_cand - eligible requests and the subset hitting the open row -> oldest request selection
  //                force_miss - a waiting miss takes priority once the hit streak reaches ROWHIT_CAP -> Request FSM
  always_comb begin
    // An older request to the same row and column must issue first if either request writes
    for (int i = 0; i < RQBUF_SIZE; i++) begin
      w_blocked[i] = 1'b0;
      for (int j = 0; j < RQBUF_SIZE; j++) begin
        if (r_buf_valid[j] & r_age_older[j][i] & (w_buf_row_addr[j] == w_buf_row_addr[i]) & (w_buf_col_addr[j] == w_buf_col_addr[i]) & (w_buf_op[i][1] | w_buf_op[j][1])) w_blocked[i] = 1'b1;
      end
    end

    has_pref_elig = 1'b0;
    for (int i = 0; i < RQBUF_SIZE; i++) begin
      w_elig[i] = r_buf_valid[i] & ~w_blocked[i];
      w_read_miss[i] = w_elig[i] && w_buf_op[i][0] && r_open_row_addr != w_buf_row_addr[i];
      w_pref_elig[i] = w_elig[i] & (w_buf_op[i][1] == i_prefer_write);
      if (w_pref_elig[i]) has_pref_elig = 1'b1;
    end

    // After four CAS transfers, prefer eligible read misses even when writes have priority
    w_advance_read_miss = w_bank_open && !i_prea && (|w_read_miss) && r_hit_streak >= ROW_HITS_BEFORE_READ_MISS;
    has_waiting_miss = 1'b0;
    for (int i = 0; i < RQBUF_SIZE; i++) begin
      w_sched_elig[i] = w_advance_read_miss ? w_read_miss[i] : has_pref_elig ? w_pref_elig[i] : (1'b1 && w_elig[i]);
      w_sched_hit_cand[i] = w_sched_elig[i] & w_bank_open & ~i_prea & (r_open_row_addr == w_buf_row_addr[i]);
      if (w_sched_elig[i] & w_bank_open & ~i_prea & (r_open_row_addr != w_buf_row_addr[i])) has_waiting_miss = 1'b1;
    end

    force_miss = (r_hit_streak >= ROWHIT_CAP) & has_waiting_miss;
  end

  //----------- Request FSM -------------------------------------------------------------------------
  // Target signal: w_buf_issue - one selected slot leaves the buffer -> Request buffer and admission
  //                n_rq_state - next command phase of the selected request -> rq_state
  //                n_o_nc_cmd_valid, n_o_cas_cmd_valid - ACT/PRE or CAS command ready for the arbiter -> command output registers
  logic older_exists;
  logic is_row_hit, is_row_act, is_row_pre;

  // Target signal: w_buf_issue, n_req_row_addr, n_req_col_addr, n_op - selected buffer slot and its payload -> request buffer and active request registers
  //                n_o_stream_id, n_o_ticket_idx - tags from the selected slot -> active request registers
  //                n_rq_state, n_hit_streak - next request phase and consecutive CAS count -> rq_state and r_hit_streak
  //                n_o_act, n_o_pre, n_o_row_addr, n_o_nc_cmd_valid - next ACT or PRE command -> non-CAS output registers
  //                n_o_rd, n_o_wr, n_o_col_addr, n_o_cas_cmd_valid - next read or write command -> CAS output registers
  always_comb begin
    n_rq_state = rq_state;
    older_exists = 1'b0;
    w_buf_issue = 0;
    n_req_row_addr = r_req_row_addr;
    n_req_col_addr = r_req_col_addr;
    n_op = r_op;
    n_o_act = 0;
    n_o_wr = 0;
    n_o_rd = 0;
    n_o_pre = 0;
    n_o_row_addr = 0;
    n_o_col_addr = 0;
    n_o_nc_cmd_valid = 0;
    n_o_cas_cmd_valid = 0;
    n_o_stream_id = r_o_stream_id;
    n_o_ticket_idx = r_o_ticket_idx;
    is_row_hit = 0;
    is_row_act = 0;
    is_row_pre = 0;
    n_hit_streak = r_hit_streak;

    case (rq_state)
      RQ_IDLE: begin
        if (!i_drain_pending) begin
          // Choose the oldest eligible hit first, or the oldest eligible miss when the cap forces a row change
          if (~force_miss) begin
            for (int i = 0; i < RQBUF_SIZE; i++) begin
              older_exists = 1'b0;
              for (int j = 0; j < RQBUF_SIZE; j++) begin
                if (w_sched_hit_cand[j] & r_age_older[j][i]) older_exists = 1'b1;
              end
              if (w_sched_hit_cand[i] & ~older_exists & ~is_row_hit) begin
                n_rq_state = ROW_HIT;
                w_buf_issue[i] = 1'b1;
                n_req_row_addr = w_buf_row_addr[i];
                n_req_col_addr = w_buf_col_addr[i];
                n_op = w_buf_op[i];
                n_o_stream_id = r_buf_stream_id[i];
                n_o_ticket_idx = r_buf_ticket_idx[i];
                is_row_hit = 1'b1;
              end
            end
          end
          if (~is_row_hit) begin
            if ((bank_state == BANK_IDLE) | i_prea) begin
              for (int i = 0; i < RQBUF_SIZE; i++) begin
                older_exists = 1'b0;
                for (int j = 0; j < RQBUF_SIZE; j++) begin
                  if (w_sched_elig[j] & r_age_older[j][i]) older_exists = 1'b1;
                end
                if (w_sched_elig[i] & ~older_exists & ~is_row_act) begin
                  n_rq_state = ROW_MISS_ACT;
                  w_buf_issue[i] = 1'b1;
                  n_req_row_addr = w_buf_row_addr[i];
                  n_req_col_addr = w_buf_col_addr[i];
                  n_op = w_buf_op[i];
                  n_o_stream_id = r_buf_stream_id[i];
                  n_o_ticket_idx = r_buf_ticket_idx[i];
                  is_row_act = 1'b1;
                end
              end
            end
            else begin
              for (int i = 0; i < RQBUF_SIZE; i++) begin
                older_exists = 1'b0;
                for (int j = 0; j < RQBUF_SIZE; j++) begin
                  if (w_sched_elig[j] & (r_open_row_addr != w_buf_row_addr[j]) & r_age_older[j][i]) older_exists = 1'b1;
                end
                if (w_sched_elig[i] & (r_open_row_addr != w_buf_row_addr[i]) & ~older_exists & ~is_row_pre) begin
                  n_rq_state = ROW_MISS_PRE;
                  w_buf_issue[i] = 1'b1;
                  n_req_row_addr = w_buf_row_addr[i];
                  n_req_col_addr = w_buf_col_addr[i];
                  n_op = w_buf_op[i];
                  n_o_stream_id = r_buf_stream_id[i];
                  n_o_ticket_idx = r_buf_ticket_idx[i];
                  is_row_pre = 1'b1;
                end
              end
            end
          end
        end
      end
      ROW_HIT: begin
        // An unissued CAS needs another ACT if PREA closes its row
        if (r_op[0]) begin
          if (w_rd_allowed) begin
            n_o_rd = 1'b1;
            n_o_cas_cmd_valid = 1'b1;
            n_o_col_addr = r_req_col_addr;
          end
          if (w_rd_handshake) begin
            n_rq_state = RQ_IDLE;
            n_o_cas_cmd_valid = 1'b0;
            if (r_hit_streak < ROWHIT_CAP) n_hit_streak = r_hit_streak + 1'b1;
          end
          else if (i_prea) begin
            n_rq_state = ROW_MISS_ACT;
            n_o_rd = 1'b0;
            n_o_cas_cmd_valid = 1'b0;
          end
        end
        else if (r_op[1]) begin
          if (w_wr_allowed) begin
            n_o_wr = 1'b1;
            n_o_cas_cmd_valid = 1'b1;
            n_o_col_addr = r_req_col_addr;
          end
          if (w_wr_handshake) begin
            n_rq_state = RQ_IDLE;
            n_o_cas_cmd_valid = 1'b0;
            if (r_hit_streak < ROWHIT_CAP) n_hit_streak = r_hit_streak + 1'b1;
          end
          else if (i_prea) begin
            n_rq_state = ROW_MISS_ACT;
            n_o_wr = 1'b0;
            n_o_cas_cmd_valid = 1'b0;
          end
        end
      end
      ROW_MISS_ACT: begin
        if (w_act_allowed) begin
          n_o_act = 1'b1;
          n_o_row_addr = r_req_row_addr;
          n_o_nc_cmd_valid = 1'b1;
        end
        if (w_act_handshake) begin
          n_rq_state = ROW_HIT;
          n_o_nc_cmd_valid = 1'b0;
          n_hit_streak = 0;
        end
      end
      ROW_MISS_PRE: begin
        if (i_prea) begin
          // PREA already closes the row
          n_rq_state = ROW_MISS_ACT;
        end
        else if (w_pre_allowed) begin
          n_o_pre = 1'b1;
          n_o_nc_cmd_valid = 1'b1;
        end
        if (w_pre_handshake) begin
          n_rq_state = ROW_MISS_ACT;
          n_o_nc_cmd_valid = 1'b0;
        end
      end
    endcase
  end

endmodule
