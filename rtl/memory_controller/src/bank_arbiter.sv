`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Arbitrate CAS and non-CAS commands from the 16 banks in one subchannel
// Code owner: Jun Sung (junsung3737@snu.ac.kr)

module bank_arbiter #(
    parameter [7:0] CAS_WR_HIGH_WM = 8'd8,  // Write pressure that starts a drain
    parameter [7:0] CAS_WR_LOW_WM = 8'd0,   // Write pressure at which a drain may end
    parameter [7:0] CAS_MAX_SAME_DIR = 8'd0, // Nonzero limit on same-direction grants when both directions have demand
    parameter int READ_IDLE_CYCLES = 16,
    parameter int WRITE_TURN_WAIT_CYCLES = 48,
    parameter logic [7:0] WRITE_TURN_MAX_PENDING_READS = 8'd12,
    parameter int MAX_WAIT_CYCLES = 768,
    parameter int TICKET_IDX_WIDTH = `TICKET_IDX_WIDTH
  )(
    // System signals
    input                                 clk,
    input                                 rstn,

    // Bank command I/O signals
    input wire                            i_cas_cmd_valid [15:0],
    output wire                           i_cas_cmd_ready [15:0],
    input wire [`CAS_CMD_MDATA_WIDTH-1:0] i_cas_cmd_mdata [15:0],
    input wire                            i_nc_cmd_valid [15:0],
    output wire                           i_nc_cmd_ready [15:0],
    input wire [`NC_CMD_MDATA_WIDTH-1:0]  i_nc_cmd_mdata [15:0],
    input wire [`STREAM_ID_WIDTH-1:0]     i_stream_id [15:0],
    input wire [TICKET_IDX_WIDTH-1:0]    i_ticket_idx [15:0],

    input [15:0]                          i_cas_write_pending,
    input [4*16-1:0]                      i_rd_pressure,
    input [4*16-1:0]                      i_wr_pressure,

    // Command and stream outputs
    output [`DRAM_CMD_MDATA_WIDTH-1:0]    o_dram_cmd_mdata,
    output                                o_dram_cmd_mdata_valid,
    input                                 o_dram_cmd_mdata_ready,
    output [1:0]                          o_dram_cmd_bg,
    output [1:0]                          o_dram_cmd_ba,
    output [`STREAM_NUM-1:0]              do_wr,
    output [`STREAM_NUM-1:0]              do_rd,
    output [TICKET_IDX_WIDTH-1:0]        o_ticket_idx,
    output                                o_prefer_write
  );

  //----------- Bank command ports -----------------------------------------------------------------
  // Target signal: w_cas_cmd_valid, w_nc_cmd_valid - one request bit per bank -> CAS selection and command grant FSM
  //                i_cas_cmd_ready, i_nc_cmd_ready - grant for the selected bank -> bank_handler
  logic [15:0] w_cas_cmd_valid;
  logic [15:0] w_cas_cmd_ready;
  logic [15:0] w_nc_cmd_valid;
  logic [15:0] w_nc_cmd_ready;
  logic [`CAS_CMD_MDATA_WIDTH*16-1:0] w_cas_cmd_mdata;
  logic [`NC_CMD_MDATA_WIDTH*16-1:0] w_nc_cmd_mdata;
  logic [`STREAM_ID_WIDTH*16-1:0] w_i_stream_id;
  logic [TICKET_IDX_WIDTH*16-1:0] w_i_ticket_idx;

  for (genvar bank = 0; bank < 16; bank++) begin : g_bank_ports
    assign w_cas_cmd_valid[bank] = i_cas_cmd_valid[bank];
    assign i_cas_cmd_ready[bank] = w_cas_cmd_ready[bank];
    assign w_nc_cmd_valid[bank] = i_nc_cmd_valid[bank];
    assign i_nc_cmd_ready[bank] = w_nc_cmd_ready[bank];
    assign w_cas_cmd_mdata[bank*`CAS_CMD_MDATA_WIDTH+:`CAS_CMD_MDATA_WIDTH] = i_cas_cmd_mdata[bank];
    assign w_nc_cmd_mdata[bank*`NC_CMD_MDATA_WIDTH+:`NC_CMD_MDATA_WIDTH] = i_nc_cmd_mdata[bank];
    assign w_i_stream_id[bank*`STREAM_ID_WIDTH+:`STREAM_ID_WIDTH] = i_stream_id[bank];
    assign w_i_ticket_idx[bank*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH] = i_ticket_idx[bank];
  end

  //----------- CAS request pressure ---------------------------------------------------------------
  // Target signal: w_cas_read_mode_pressure, w_cas_write_mode_pressure - demand in each direction -> wait counters and CAS direction preference
  //                w_cas_read_pressure - summed read pressure across the banks -> w_hold_read_cas
  logic [4:0] w_cas_read_count;
  logic [4:0] w_cas_write_count;
  logic [7:0] w_cas_read_pressure;
  logic [7:0] w_cas_write_pressure;
  logic [7:0] w_cas_read_mode_pressure;
  logic [7:0] w_cas_write_mode_pressure;

  // Target signal: w_cas_read_mode_pressure, w_cas_write_mode_pressure - bank pressure totals, or valid CAS counts when both totals are zero -> wait counters and CAS direction preference
  always_comb begin
    w_cas_read_count = 5'd0;
    w_cas_write_count = 5'd0;
    w_cas_read_pressure = 8'd0;
    w_cas_write_pressure = 8'd0;
    for (int cas_count_idx = 0; cas_count_idx < 16; cas_count_idx++) begin
      if (w_cas_cmd_valid[cas_count_idx] && w_cas_cmd_mdata[cas_count_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_W_OFFSET]) begin
        w_cas_write_count = w_cas_write_count + 5'd1;
      end
      else if (w_cas_cmd_valid[cas_count_idx] && w_cas_cmd_mdata[cas_count_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_R_OFFSET]) begin
        w_cas_read_count = w_cas_read_count + 5'd1;
      end
    end
    for (int cas_pressure_idx = 0; cas_pressure_idx < 16; cas_pressure_idx++) begin
      w_cas_read_pressure = w_cas_read_pressure + {4'd0, i_rd_pressure[cas_pressure_idx*4+:4]};
      w_cas_write_pressure = w_cas_write_pressure + {4'd0, i_wr_pressure[cas_pressure_idx*4+:4]};
    end

    if ((w_cas_read_pressure != 8'd0) || (w_cas_write_pressure != 8'd0)) begin
      w_cas_read_mode_pressure = w_cas_read_pressure;
      w_cas_write_mode_pressure = w_cas_write_pressure;
    end
    else begin
      w_cas_read_mode_pressure = {3'd0, w_cas_read_count};
      w_cas_write_mode_pressure = {3'd0, w_cas_write_count};
    end
  end

  //----------- CAS wait counters ------------------------------------------------------------------
  // Target signal: r_read_wait, r_write_wait - cycles with demand since the last issue in each direction -> w_read_overdue and w_write_overdue
  //                r_read_idle - cycles without read demand -> w_cas_prefer_write
  localparam int IDLE_W = READ_IDLE_CYCLES > 0 ? $clog2(READ_IDLE_CYCLES + 1) : 1;
  localparam int WAIT_W = MAX_WAIT_CYCLES > 0 ? $clog2(MAX_WAIT_CYCLES + 1) : 1;
  logic [WAIT_W-1:0] r_write_wait, r_read_wait;
  logic [IDLE_W-1:0] r_read_idle;

  // Target signal: r_read_wait, r_write_wait - cycles with demand since the last issue in each direction -> overdue checks
  //                r_read_idle - consecutive cycles without read pressure -> w_cas_prefer_write
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_write_wait <= 0;
      r_read_wait <= 0;
      r_read_idle <= 0;
    end
    else begin
      if ((|do_wr) || w_cas_write_mode_pressure == 0) r_write_wait <= 0;
      else if (r_write_wait < WAIT_W'(MAX_WAIT_CYCLES)) r_write_wait <= r_write_wait + 1'b1;

      if ((|do_rd) || w_cas_read_mode_pressure == 0) r_read_wait <= 0;
      else if (r_read_wait < WAIT_W'(MAX_WAIT_CYCLES)) r_read_wait <= r_read_wait + 1'b1;

      if (w_cas_read_mode_pressure != 0) r_read_idle <= 0;
      else if (r_read_idle < IDLE_W'(READ_IDLE_CYCLES)) r_read_idle <= r_read_idle + 1'b1;
    end
  end

  //----------- CAS direction preference -----------------------------------------------------------
  // Target signal: w_cas_prefer_write - direction to favor on the next CAS grant -> preferred CAS selection and bank_handler through o_prefer_write
  logic r_cas_write_mode, n_cas_write_mode;
  logic [7:0] r_cas_same_dir_count, n_cas_same_dir_count;
  logic r_drain_writes, r_write_issued;
  logic w_read_overdue, w_write_overdue;
  logic w_cas_prefer_write;

  assign w_read_overdue = w_cas_read_mode_pressure != 0 && r_read_wait >= WAIT_W'(MAX_WAIT_CYCLES);
  assign w_write_overdue = w_cas_write_mode_pressure != 0 && r_write_wait >= WAIT_W'(MAX_WAIT_CYCLES);
  assign o_prefer_write = w_cas_prefer_write;

  // Target signal: w_cas_prefer_write - read or write preference from demand, wait times and recent CAS grants -> w_cas_selected_valid, r_drain_writes and o_prefer_write
  always_comb begin
    w_cas_prefer_write = r_drain_writes;
    if (w_cas_write_mode_pressure == 0) w_cas_prefer_write = 1'b0;
    else if (w_read_overdue && w_write_overdue) w_cas_prefer_write = !r_cas_write_mode;
    else if (w_read_overdue) w_cas_prefer_write = 1'b0;
    else if (w_write_overdue) w_cas_prefer_write = 1'b1;
    else if (r_drain_writes) begin
      if (w_cas_read_mode_pressure != 0 && r_write_issued && w_cas_write_mode_pressure <= CAS_WR_LOW_WM) w_cas_prefer_write = 1'b0;
    end
    else if (w_cas_write_mode_pressure >= CAS_WR_HIGH_WM || (w_cas_read_mode_pressure == 0 && r_read_idle >= IDLE_W'(READ_IDLE_CYCLES))) w_cas_prefer_write = 1'b1;

    if (CAS_MAX_SAME_DIR != 0 && r_cas_same_dir_count >= CAS_MAX_SAME_DIR && w_cas_read_mode_pressure != 0 && w_cas_write_mode_pressure != 0) w_cas_prefer_write = !r_cas_write_mode;
  end

  // Target signal: r_drain_writes - previous write preference -> w_cas_prefer_write
  //                r_write_issued - a write has issued during the current drain -> low watermark check
  //                r_cas_write_mode, r_cas_same_dir_count - last CAS direction and consecutive grants -> w_cas_prefer_write
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_drain_writes <= 1'b0;
      r_write_issued <= 1'b0;
      r_cas_write_mode <= 1'b0;
      r_cas_same_dir_count <= 8'd0;
    end
    else begin
      r_drain_writes <= w_cas_prefer_write;
      if (!w_cas_prefer_write) r_write_issued <= 1'b0;
      else if (|do_wr) r_write_issued <= 1'b1;

      r_cas_write_mode <= n_cas_write_mode;
      r_cas_same_dir_count <= n_cas_same_dir_count;
    end
  end

  //----------- Write turnaround -------------------------------------------------------------------
  // Target signal: w_cas_issue_valid - per-bank CAS eligibility while reads yield to a waiting write -> preferred CAS selection and command grant FSM
  localparam int TURN_WAIT_W = WRITE_TURN_WAIT_CYCLES > 0 ? $clog2(WRITE_TURN_WAIT_CYCLES + 1) : 1;
  logic [TURN_WAIT_W-1:0] r_write_turn_wait;
  wire w_hold_read_cas;
  wire [15:0] w_cas_issue_valid;

  // Target signal: r_write_turn_wait - cycles with a pending bank write since the last write issue -> w_hold_read_cas
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_write_turn_wait <= '0;
    end
    else begin
      if (i_cas_write_pending == 0 || (|do_wr)) r_write_turn_wait <= '0;
      else if (r_write_turn_wait < TURN_WAIT_W'(WRITE_TURN_WAIT_CYCLES)) r_write_turn_wait <= r_write_turn_wait + 1'b1;
    end
  end

  assign w_hold_read_cas = i_cas_write_pending != 0 && r_write_turn_wait == TURN_WAIT_W'(WRITE_TURN_WAIT_CYCLES) && r_read_wait < WAIT_W'(MAX_WAIT_CYCLES) && w_cas_read_pressure <= WRITE_TURN_MAX_PENDING_READS;
  for (genvar bank = 0; bank < 16; bank++) begin : g_cas_issue
    assign w_cas_issue_valid[bank] = w_cas_cmd_valid[bank] && (!w_hold_read_cas || w_cas_cmd_mdata[bank*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_W_OFFSET]);
  end

  //----------- Preferred CAS selection ------------------------------------------------------------
  // Target signal: w_cas_selected_idx, w_cas_selected_valid, w_cas_selected_is_write - first eligible bank in the preferred direction and its command type -> command grant FSM
  logic [3:0] r_rr_start, n_rr_start;
  logic w_cas_selected_valid;
  logic w_cas_selected_is_write;
  logic [3:0] w_cas_selected_idx;
  logic [3:0] w_cas_scan_bank;

  // Target signal: r_rr_start - first position in the next bank-group-first scan -> CAS and non-CAS bank selection
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_rr_start <= 0;
    end
    else begin
      r_rr_start <= n_rr_start;
    end
  end

  // Target signal: w_cas_selected_idx, w_cas_selected_valid, w_cas_selected_is_write - bank, valid flag and write flag of the first preferred CAS -> command grant FSM
  //                candidate_read, candidate_write - read and write bits for the bank being scanned -> preferred CAS match
  always_comb begin
    w_cas_selected_valid = 1'b0;
    w_cas_selected_is_write = 1'b0;
    w_cas_selected_idx = 4'd0;
    w_cas_scan_bank = 4'd0;
    for (int cas_scan_idx = 0; cas_scan_idx < 16; cas_scan_idx++) begin
      logic candidate_read, candidate_write;

      w_cas_scan_bank = r_rr_start + cas_scan_idx[3:0];
      w_cas_scan_bank = {w_cas_scan_bank[1:0], w_cas_scan_bank[3:2]};
      candidate_read = w_cas_cmd_mdata[w_cas_scan_bank*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_R_OFFSET];
      candidate_write = w_cas_cmd_mdata[w_cas_scan_bank*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_W_OFFSET];
      if (!w_cas_selected_valid && w_cas_issue_valid[w_cas_scan_bank] && (candidate_write == w_cas_prefer_write) && (candidate_read | candidate_write)) begin
        w_cas_selected_valid = 1'b1;
        w_cas_selected_is_write = w_cas_prefer_write;
        w_cas_selected_idx = w_cas_scan_bank;
      end
    end
  end

  //----------- Command grant FSM ------------------------------------------------------------------
  // Target signal: w_cas_cmd_ready, w_nc_cmd_ready - one grant on phase zero when cmd_arbiter is ready -> bank_handler
  typedef enum logic [7:0] {
    CMD_SELECT = 8'd0,
    DELAY = 8'd1,
    ACT1_DELAY = 8'd2,
    ACT2_DELAY = 8'd3
  } arb_state_t;

  arb_state_t state, n_state;
  logic r_cmd_phase;
  logic cas_issued, nc_issued;
  logic [3:0] arb_idx;
  logic [`DRAM_CMD_MDATA_WIDTH-1:0] n_o_dram_cmd_mdata;
  logic n_o_dram_cmd_mdata_valid;
  logic [1:0] n_o_dram_bg, n_o_dram_ba;
  logic [`STREAM_NUM-1:0] n_do_wr, n_do_rd;
  logic [TICKET_IDX_WIDTH-1:0] n_o_ticket_idx;

  // Target signal: state - command selection or delay after a grant -> command grant FSM
  //                r_cmd_phase - selects bank commands on phase zero -> CMD_SELECT
  always_ff @(posedge clk) begin
    if (!rstn) begin
      state <= CMD_SELECT;
      r_cmd_phase <= 1'b0;
    end
    else begin
      state <= n_state;
      r_cmd_phase <= ~r_cmd_phase;
    end
  end

  // Target signal: n_state - delay required after the selected command -> state
  //                w_cas_cmd_ready, w_nc_cmd_ready - grants to the bank supplying the command -> bank_handler
  //                n_rr_start, n_cas_write_mode, n_cas_same_dir_count - next scan position and CAS history -> arbitration registers
  //                n_o_dram_cmd_mdata, n_o_dram_cmd_mdata_valid, n_o_dram_bg, n_o_dram_ba - granted command and bank -> command output registers
  //                n_do_wr, n_do_rd, n_o_ticket_idx - stream issue pulses and ticket for the granted CAS -> data path output registers
  always_comb begin
    n_state = state;
    n_rr_start = r_rr_start;
    n_cas_write_mode = r_cas_write_mode;
    n_cas_same_dir_count = r_cas_same_dir_count;
    w_cas_cmd_ready = 16'b0;
    w_nc_cmd_ready = 16'b0;
    n_o_dram_cmd_mdata = 0;
    n_o_dram_cmd_mdata_valid = 0;
    n_o_dram_bg = 0;
    n_o_dram_ba = 0;
    n_do_wr = 0;
    n_do_rd = 0;
    n_o_ticket_idx = 0;
    cas_issued = 0;
    nc_issued = 0;
    arb_idx = 0;
    case (state)
      CMD_SELECT: begin
        if (o_dram_cmd_mdata_ready && (r_cmd_phase == 1'b0)) begin
          // A preferred CAS can issue when no bank requests ACT or PRE
          if (w_cas_selected_valid && !(|w_nc_cmd_valid)) begin
            arb_idx = w_cas_selected_idx;
            n_state = DELAY;
            w_cas_cmd_ready[arb_idx] = 1'b1;
            n_o_dram_cmd_mdata[0+:`COL_ADDR_WIDTH] = w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+:`COL_ADDR_WIDTH];
            n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET+:3] = w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_R_OFFSET+:3];
            n_o_dram_cmd_mdata_valid = 1'b1;
            {n_o_dram_bg, n_o_dram_ba} = arb_idx;
            n_do_wr[w_i_stream_id[arb_idx*`STREAM_ID_WIDTH+:`STREAM_ID_WIDTH]] = n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_W_OFFSET];
            n_do_rd[w_i_stream_id[arb_idx*`STREAM_ID_WIDTH+:`STREAM_ID_WIDTH]] = n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET];
            n_o_ticket_idx = w_i_ticket_idx[arb_idx*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH];
            n_rr_start = {arb_idx[1:0], arb_idx[3:2]} + 4'h1;
            n_cas_write_mode = w_cas_selected_is_write;
            if (w_cas_selected_is_write == r_cas_write_mode && r_cas_same_dir_count != 8'hff) begin
              n_cas_same_dir_count = r_cas_same_dir_count + 8'd1;
            end
            else begin
              n_cas_same_dir_count = 8'd1;
            end
            cas_issued = 1;
          end
          // An ACT or PRE request takes priority over every CAS request
          if (~cas_issued) begin
            for (int i = 0; i < 16; i++) begin
              arb_idx = r_rr_start + i[3:0];
              arb_idx = {arb_idx[1:0], arb_idx[3:2]};
              if (w_nc_cmd_valid[arb_idx] & (~nc_issued)) begin
                if (w_nc_cmd_mdata[arb_idx*`NC_CMD_MDATA_WIDTH+`NC_CMD_MDATA_ACT_OFFSET]) n_state = ACT1_DELAY;
                else n_state = DELAY;
                w_nc_cmd_ready[arb_idx] = 1'b1;
                n_o_dram_cmd_mdata[0+:`ROW_ADDR_WIDTH] = w_nc_cmd_mdata[arb_idx*`NC_CMD_MDATA_WIDTH+:`ROW_ADDR_WIDTH];
                n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_ACT_OFFSET+:2] = w_nc_cmd_mdata[arb_idx*`NC_CMD_MDATA_WIDTH+`NC_CMD_MDATA_ACT_OFFSET+:2];
                n_o_dram_cmd_mdata_valid = 1'b1;
                {n_o_dram_bg, n_o_dram_ba} = arb_idx;
                n_rr_start = {arb_idx[1:0], arb_idx[3:2]} + 4'h1;
                nc_issued = 1;
              end
            end
          end
          // Fall back to the first eligible CAS in either direction
          if (~cas_issued & ~nc_issued) begin
            for (int i = 0; i < 16; i++) begin
              arb_idx = r_rr_start + i[3:0];
              arb_idx = {arb_idx[1:0], arb_idx[3:2]};
              if (w_cas_issue_valid[arb_idx] & (~cas_issued) & (w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_R_OFFSET] | w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_W_OFFSET])) begin
                n_state = DELAY;
                w_cas_cmd_ready[arb_idx] = 1'b1;
                n_o_dram_cmd_mdata[0+:`COL_ADDR_WIDTH] = w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+:`COL_ADDR_WIDTH];
                n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET+:3] = w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_R_OFFSET+:3];
                n_o_dram_cmd_mdata_valid = 1'b1;
                {n_o_dram_bg, n_o_dram_ba} = arb_idx;
                n_do_wr[w_i_stream_id[arb_idx*`STREAM_ID_WIDTH+:`STREAM_ID_WIDTH]] = n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_W_OFFSET];
                n_do_rd[w_i_stream_id[arb_idx*`STREAM_ID_WIDTH+:`STREAM_ID_WIDTH]] = n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET];
                n_o_ticket_idx = w_i_ticket_idx[arb_idx*TICKET_IDX_WIDTH+:TICKET_IDX_WIDTH];
                n_rr_start = {arb_idx[1:0], arb_idx[3:2]} + 4'h1;
                n_cas_write_mode = w_cas_cmd_mdata[arb_idx*`CAS_CMD_MDATA_WIDTH+`CAS_CMD_MDATA_W_OFFSET];
                if (n_cas_write_mode == r_cas_write_mode && r_cas_same_dir_count != 8'hff) begin
                  n_cas_same_dir_count = r_cas_same_dir_count + 8'd1;
                end
                else begin
                  n_cas_same_dir_count = 8'd1;
                end
                cas_issued = 1;
              end
            end
          end
        end
      end
      DELAY: begin
        n_state = CMD_SELECT;
      end
      ACT1_DELAY: begin
        n_state = ACT2_DELAY;
      end
      ACT2_DELAY: begin
        n_state = DELAY;
      end
      default: begin
        n_state = CMD_SELECT;
      end
    endcase
  end

  //----------- Registered command and stream outputs ----------------------------------------------
  // Target signal: o_dram_cmd_mdata, o_dram_cmd_mdata_valid, o_dram_cmd_bg, o_dram_cmd_ba - registered command and bank -> cmd_arbiter
  //                do_wr, do_rd, o_ticket_idx - registered CAS issue pulses by stream and ticket index -> data_path
  logic [`DRAM_CMD_MDATA_WIDTH-1:0] r_o_dram_cmd_mdata;
  logic r_o_dram_cmd_mdata_valid;
  logic [1:0] r_o_dram_bg, r_o_dram_ba;
  logic [`STREAM_NUM-1:0] r_do_wr, r_do_rd;
  logic [TICKET_IDX_WIDTH-1:0] r_o_ticket_idx;

  assign o_dram_cmd_mdata_valid = r_o_dram_cmd_mdata_valid;
  assign o_dram_cmd_mdata = r_o_dram_cmd_mdata;
  assign o_dram_cmd_bg = r_o_dram_bg;
  assign o_dram_cmd_ba = r_o_dram_ba;
  assign do_wr = r_do_wr;
  assign do_rd = r_do_rd;
  assign o_ticket_idx = r_o_ticket_idx;

  // Target signal: r_o_dram_cmd_mdata, r_o_dram_cmd_mdata_valid, r_o_dram_bg, r_o_dram_ba - command fields captured together -> cmd_arbiter
  //                r_do_wr, r_do_rd, r_o_ticket_idx - CAS stream issue pulses and ticket captured with the command -> data_path
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_o_dram_cmd_mdata <= 0;
      r_o_dram_cmd_mdata_valid <= 0;
      r_o_dram_bg <= 0;
      r_o_dram_ba <= 0;
      r_do_wr <= 0;
      r_do_rd <= 0;
      r_o_ticket_idx <= 0;
    end
    else begin
      r_o_dram_cmd_mdata <= n_o_dram_cmd_mdata;
      r_o_dram_cmd_mdata_valid <= n_o_dram_cmd_mdata_valid;
      r_o_dram_bg <= n_o_dram_bg;
      r_o_dram_ba <= n_o_dram_ba;
      r_do_wr <= n_do_wr;
      r_do_rd <= n_do_rd;
      r_o_ticket_idx <= n_o_ticket_idx;
    end
  end

endmodule
