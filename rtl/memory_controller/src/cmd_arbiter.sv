`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Command Arbiter module
// Target operating frequency: 100MHz
/* Explanation: This module selects the command between bank_arbiter and ref_handler
 *              It is ensured that when the ref_handler issues a command,
 *              bank_arbiter never issues a command the cycle before.
 */

module cmd_arbiter (
    // System signals
    input                              clk,
    input                              rstn,

    // Bank command signals
    input [`DRAM_CMD_MDATA_WIDTH-1:0]  i_dram_cmd_mdata,
    input                              i_dram_cmd_mdata_valid,
    input [1:0]                        i_dram_cmd_bg,
    input [1:0]                        i_dram_cmd_ba,
    output                             i_dram_cmd_mdata_ready,

    // Refresh command signals
    input                              i_preab,
    input                              i_refab,

    // Output signals
    output [`DRAM_CMD_MDATA_WIDTH-1:0] o_dram_cmd_mdata,
    output                             o_dram_cmd_mdata_valid,
    output [1:0]                       o_dram_cmd_bg,
    output [1:0]                       o_dram_cmd_ba
  );

  //----------- Output registers ---------------------------------------------------------------------
  logic [`DRAM_CMD_MDATA_WIDTH-1:0] r_o_dram_cmd_mdata;
  logic r_o_dram_cmd_mdata_valid;
  logic [`DRAM_CMD_MDATA_WIDTH-1:0] n_o_dram_cmd_mdata;
  logic n_o_dram_cmd_mdata_valid;
  logic [1:0] r_o_dram_cmd_bg;
  logic [1:0] r_o_dram_cmd_ba;
  logic [1:0] n_o_dram_cmd_bg;
  logic [1:0] n_o_dram_cmd_ba;

  assign o_dram_cmd_mdata = r_o_dram_cmd_mdata;
  assign o_dram_cmd_mdata_valid = r_o_dram_cmd_mdata_valid;
  assign o_dram_cmd_bg = r_o_dram_cmd_bg;
  assign o_dram_cmd_ba = r_o_dram_cmd_ba;

  logic r_i_dram_cmd_mdata_ready;
  logic n_i_dram_cmd_mdata_ready;

  assign i_dram_cmd_mdata_ready = r_i_dram_cmd_mdata_ready;

  //----------- FSM states ---------------------------------------------------------------------
  typedef enum logic [1:0] {
    NO_REF = 2'd0,
    PRE_PENDING = 2'd1,
    WAIT_REF = 2'd2,
    REF = 2'd3
  } arb_state_t;

  arb_state_t state, n_state;

  // For command phase matching (commadns are two cycles lone in lp6)
  logic r_cmd_phase;

  logic [31:0] r_refresh_guard_count;
  logic [31:0] n_refresh_guard_count;

  // One rolling WCK window per subchannel, renewed by each issued RD/WR
  localparam WCK_GAP_MAX = (`nRDS_WS_GAP_MAX > `nWRS_WS_GAP_MAX) ? `nRDS_WS_GAP_MAX : `nWRS_WS_GAP_MAX;
  localparam WCK_COUNT_WIDTH = (WCK_GAP_MAX > 0) ? $clog2(WCK_GAP_MAX + 1) : 1;
  logic [WCK_COUNT_WIDTH-1:0] r_wck_remaining;
  logic [WCK_COUNT_WIDTH-1:0] n_wck_remaining;

  //----------- Main logics ----------------------------------------------------------------------
  always_comb begin
    n_state = state;
    n_o_dram_cmd_mdata = 0;
    n_o_dram_cmd_mdata_valid = 0;
    n_o_dram_cmd_bg = 0;
    n_o_dram_cmd_ba = 0;
    n_i_dram_cmd_mdata_ready = r_i_dram_cmd_mdata_ready;
    n_refresh_guard_count = r_refresh_guard_count;
    n_wck_remaining = (r_wck_remaining != 0) ? r_wck_remaining - 1'b1 : 0;
    case (state)
      NO_REF: begin
        if (i_preab) begin
          n_i_dram_cmd_mdata_ready = 0;
          n_refresh_guard_count = 0;
          if (r_cmd_phase == 1'b1) begin
            n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_PREAB_OFFSET] = 1'b1;
            n_o_dram_cmd_mdata_valid = 1'b1;
            n_state = WAIT_REF;
          end
          else begin
            n_state = PRE_PENDING;
          end
        end
        else if (i_refab) begin
          n_i_dram_cmd_mdata_ready = 0;
          if (r_cmd_phase == 1'b1) begin
            n_state = REF;
            n_refresh_guard_count = 0;
            n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_REFAB_OFFSET] = 1'b1;
            n_o_dram_cmd_mdata_valid = 1'b1;
          end
        end
        else if (i_dram_cmd_mdata_valid) begin
          n_o_dram_cmd_mdata = i_dram_cmd_mdata;
          n_o_dram_cmd_mdata_valid = 1'b1;
          n_o_dram_cmd_bg = i_dram_cmd_bg;
          n_o_dram_cmd_ba = i_dram_cmd_ba;
        end
      end
      PRE_PENDING: begin
        n_i_dram_cmd_mdata_ready = 0;
        if (r_cmd_phase == 1'b1) begin
          n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_PREAB_OFFSET] = 1'b1;
          n_o_dram_cmd_mdata_valid = 1'b1;
          n_refresh_guard_count = 0;
          n_state = WAIT_REF;
        end
      end
      WAIT_REF: begin
        n_i_dram_cmd_mdata_ready = 0;
        if (r_refresh_guard_count < `nRPab) begin
          n_refresh_guard_count = r_refresh_guard_count + 1'b1;
        end
        if (i_refab && (r_cmd_phase == 1'b1) && (r_refresh_guard_count >= (`nRPab - 1))) begin
          n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_REFAB_OFFSET] = 1'b1;
          n_o_dram_cmd_mdata_valid = 1'b1;
          n_refresh_guard_count = 0;
          n_state = REF;
        end
      end
      REF: begin
        n_i_dram_cmd_mdata_ready = 0;
        if (r_refresh_guard_count < `nRFCab) begin
          n_refresh_guard_count = r_refresh_guard_count + 1'b1;
        end
        if ((~i_refab) && (r_refresh_guard_count >= (`nRFCab - 1))) begin
          n_state = NO_REF;
          n_i_dram_cmd_mdata_ready = 1'b1;
          n_refresh_guard_count = 0;
        end
      end
      default: begin
        n_state = NO_REF;
        n_i_dram_cmd_mdata_ready = 1'b1;
        n_refresh_guard_count = 0;
      end
    endcase

    n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_SYNC_OFFSET] = 1'b0;
    if (n_o_dram_cmd_mdata_valid && (n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET] || n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_W_OFFSET])) begin
      n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_SYNC_OFFSET] = (r_wck_remaining == 0);
      n_wck_remaining = n_o_dram_cmd_mdata[`DRAM_CMD_MDATA_R_OFFSET] ? `nRDS_WS_GAP_MAX : `nWRS_WS_GAP_MAX;
    end
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      state <= NO_REF;
      r_o_dram_cmd_mdata <= 0;
      r_o_dram_cmd_mdata_valid <= 0;
      r_i_dram_cmd_mdata_ready <= 1'b1;
      r_o_dram_cmd_bg <= 0;
      r_o_dram_cmd_ba <= 0;
      r_cmd_phase <= 1'b0;
      r_refresh_guard_count <= 0;
      r_wck_remaining <= 0;
    end
    else begin
      state <= n_state;
      r_o_dram_cmd_mdata <= n_o_dram_cmd_mdata;
      r_o_dram_cmd_mdata_valid <= n_o_dram_cmd_mdata_valid;
      r_i_dram_cmd_mdata_ready <= n_i_dram_cmd_mdata_ready;
      r_o_dram_cmd_bg <= n_o_dram_cmd_bg;
      r_o_dram_cmd_ba <= n_o_dram_cmd_ba;
      r_cmd_phase <= ~r_cmd_phase;
      r_refresh_guard_count <= n_refresh_guard_count;
      r_wck_remaining <= n_wck_remaining;
    end
  end

endmodule
