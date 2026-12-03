`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Schedule bank requests and refresh commands for one subchannel
// Target operating frequency: 100MHz

module mem_ctrl_core #(
    parameter TIMER_WIDTH = 32,
    parameter int TICKET_NUM = `TICKET_NUM,
    localparam int TICKET_IDX_WIDTH = TICKET_NUM > 1 ? $clog2(TICKET_NUM) : 1
  )(
    // System signals
    input                              clk,
    input                              rstn,

    // Translated subchannel request
    output                             i_ready,
    input                              i_valid,
    input [`STREAM_ID_WIDTH-1:0]       i_stream_id,
    input [`TRNS_MDATA_WIDTH-1:0]      i_trns_mdata,
    input [1:0]                        i_trns_ba,
    input [1:0]                        i_trns_bg,

    // Tickets retired by the data path
    input [`STREAM_NUM-1:0]            i_rd_ticket_pop,
    input [`STREAM_NUM-1:0]            i_wr_ticket_pop,

    // Selected DRAM command
    output [`DRAM_CMD_MDATA_WIDTH-1:0] o_dram_cmd_mdata,
    output                             o_dram_cmd_mdata_valid,
    output [1:0]                       o_dram_cmd_bg,
    output [1:0]                       o_dram_cmd_ba,

    // Stream and ticket for the data transfer
    output [`STREAM_NUM-1:0]           do_wr,
    output [`STREAM_NUM-1:0]           do_rd,
    output [TICKET_IDX_WIDTH-1:0]     o_ticket_idx
  );

  //----------- All-bank refresh ------------------------------------------------------------------
  // Target signal: w_istop - refresh blocks request admission and bank request selection -> u_cmd_issue and bank handlers
  //                w_prea - all-bank precharge request -> bank handlers and u_cmd_arbiter
  //                w_ref - all-bank refresh request -> u_cmd_arbiter
  wire w_istop;
  wire w_prea;
  wire w_ref;
  wire [15:0] w_ref_ready;
  wire [15:0] w_pre_ready;

  ref_handler #(
    .REFI_PARAM(`nREFIab),
    .RFCAB_PARAM(`nRFCab),
    .RPAB_PARAM(`nRPab),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_ref_handler (
    .clk(clk),
    .rstn(rstn),
    .o_istop(w_istop),
    .i_ref_ready(w_ref_ready),
    .i_pre_ready(w_pre_ready),
    .o_preab(w_prea),
    .o_refab(w_ref)
  );

  //----------- Request dispatch ------------------------------------------------------------------
  // Target signal: w_valid - a request is buffered for this bank -> bank handler
  //                w_stream_id, w_trns_mdata, w_ticket_idx - stream, transaction and ticket for each bank -> bank handler
  //                w_ready - bank can accept its buffered request -> u_cmd_issue
  wire w_ready[15:0];
  wire w_valid[15:0];
  wire [`STREAM_ID_WIDTH-1:0] w_stream_id[15:0];
  wire [`TRNS_MDATA_WIDTH-1:0] w_trns_mdata[15:0];
  wire [TICKET_IDX_WIDTH-1:0] w_ticket_idx[15:0];

  cmd_issue #(
    .TICKET_NUM(TICKET_NUM)
  ) u_cmd_issue (
    .clk(clk),
    .rstn(rstn),
    .i_ready(i_ready),
    .i_valid(i_valid),
    .i_stream_id(i_stream_id),
    .i_trns_mdata(i_trns_mdata),
    .i_trns_ba(i_trns_ba),
    .i_trns_bg(i_trns_bg),
    .i_istop_ref(w_istop),
    .i_rd_ticket_pop(i_rd_ticket_pop),
    .i_wr_ticket_pop(i_wr_ticket_pop),
    .o_ready(w_ready),
    .o_valid(w_valid),
    .o_stream_id(w_stream_id),
    .o_trns_mdata(w_trns_mdata),
    .o_ticket_idx(w_ticket_idx)
  );

  //----------- Write activity window -------------------------------------------------------------
  // Target signal: r_write_active - cycles remaining in the full-depth bank queue admission window -> bank handlers
  localparam int WRITE_QUIET_CYCLES = 4096;
  localparam int QUIET_W = $clog2(WRITE_QUIET_CYCLES + 1);
  logic [QUIET_W-1:0] r_write_active;

  // Target signal: r_write_active - countdown reloaded by each accepted write -> bank handler i_write_active
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_write_active <= '0;
    end
    else begin
      if (i_valid && i_ready && i_trns_mdata[`TRNS_MDATA_W_OFFSET]) r_write_active <= QUIET_W'(WRITE_QUIET_CYCLES);
      else if (r_write_active != 0) r_write_active <= r_write_active - 1'b1;
    end
  end

  //----------- Bank command generation -----------------------------------------------------------
  // Target signal: w_nc_cmd_mdata, w_cas_cmd_mdata - non-column and column command candidates per bank -> u_bank_arbiter
  //                w_ref_ready, w_pre_ready - banks ready for refresh and precharge -> u_ref_handler
  //                bg_timer_start, global_timer_start - timing intervals started by each bank -> bank-group and global timers
  wire w_nc_cmd_valid[15:0];
  wire w_nc_cmd_ready[15:0];
  wire [`NC_CMD_MDATA_WIDTH-1:0] w_nc_cmd_mdata[15:0];
  wire w_cas_cmd_valid[15:0];
  wire w_cas_cmd_ready[15:0];
  wire [`CAS_CMD_MDATA_WIDTH-1:0] w_cas_cmd_mdata[15:0];

  wire [`STREAM_ID_WIDTH-1:0] w_o_stream_id[15:0];
  wire [TICKET_IDX_WIDTH-1:0] w_o_ticket_idx[15:0];
  wire [4*16-1:0] w_rd_pressure;
  wire [4*16-1:0] w_wr_pressure;
  wire [15:0] w_cas_write_pending;
  wire w_prefer_write;

  wire [`BG_INTERNAL_TIME_NUM-1:0] bg_timer_free[3:0];
  wire [`BG_INTERNAL_TIME_NUM-1:0] bg_timer_start[15:0];
  wire [`GLOB_TIME_NUM-1:0] global_timer_free;
  wire [`GLOB_TIME_NUM-1:0] global_timer_start[15:0];

  genvar i;
  generate
    for (i = 0; i < 16; i = i + 1) begin
      bank_handler #(
        .TICKET_IDX_WIDTH(TICKET_IDX_WIDTH),
        .TIMER_WIDTH(TIMER_WIDTH),
        .RQBUF_SIZE(4)
      ) u_bank_handler (
        .clk(clk),
        .rstn(rstn),
        .i_write_active(r_write_active != 0),
        .i_prefer_write(w_prefer_write),
        .i_drain_pending(w_istop),
        .i_ready(w_ready[i]),
        .i_valid(w_valid[i]),
        .i_stream_id(w_stream_id[i]),
        .i_trns_mdata(w_trns_mdata[i]),
        .i_ticket_idx(w_ticket_idx[i]),
        .i_prea(w_prea),
        .ref_ready(w_ref_ready[i]),
        .pre_ready(w_pre_ready[i]),
        .o_nc_cmd_valid(w_nc_cmd_valid[i]),
        .o_nc_cmd_ready(w_nc_cmd_ready[i]),
        .o_nc_cmd_mdata(w_nc_cmd_mdata[i]),
        .o_cas_cmd_valid(w_cas_cmd_valid[i]),
        .o_cas_cmd_ready(w_cas_cmd_ready[i]),
        .o_cas_cmd_mdata(w_cas_cmd_mdata[i]),
        .tm_in_bg_internal_timer(bg_timer_free[i/4]),
        .tm_out_bg_internal_timer(bg_timer_start[i]),
        .tm_in_glob_timer(global_timer_free),
        .tm_out_glob_timer(global_timer_start[i]),
        .o_stream_id(w_o_stream_id[i]),
        .o_ticket_idx(w_o_ticket_idx[i]),
        .o_rd_pressure(w_rd_pressure[i*4+:4]),
        .o_wr_pressure(w_wr_pressure[i*4+:4]),
        .o_cas_write_pending(w_cas_write_pending[i])
      );
    end
  endgenerate

  //----------- Bank arbitration ------------------------------------------------------------------
  // Target signal: w_dram_cmd_mdata, w_dram_cmd_mdata_valid - selected bank command and valid flag -> u_cmd_arbiter
  //                w_dram_cmd_bg, w_dram_cmd_ba - bank group and bank address of the selected command -> u_cmd_arbiter
  //                w_prefer_write - current read/write scheduling preference -> bank handlers
  //                do_rd, do_wr, o_ticket_idx - stream enables and ticket for the column command -> subchannel data path
  wire [`DRAM_CMD_MDATA_WIDTH-1:0] w_dram_cmd_mdata;
  wire w_dram_cmd_mdata_valid;
  wire [1:0] w_dram_cmd_bg;
  wire [1:0] w_dram_cmd_ba;
  wire w_dram_cmd_mdata_ready;

  bank_arbiter #(
    .TICKET_IDX_WIDTH(TICKET_IDX_WIDTH)
  ) u_bank_arbiter (
    .i_cas_write_pending(w_cas_write_pending),
    .clk(clk),
    .rstn(rstn),
    .i_cas_cmd_valid(w_cas_cmd_valid),
    .i_cas_cmd_ready(w_cas_cmd_ready),
    .i_cas_cmd_mdata(w_cas_cmd_mdata),
    .i_nc_cmd_valid(w_nc_cmd_valid),
    .i_nc_cmd_ready(w_nc_cmd_ready),
    .i_nc_cmd_mdata(w_nc_cmd_mdata),
    .i_stream_id(w_o_stream_id),
    .i_ticket_idx(w_o_ticket_idx),
    .i_rd_pressure(w_rd_pressure),
    .i_wr_pressure(w_wr_pressure),
    .o_dram_cmd_mdata(w_dram_cmd_mdata),
    .o_dram_cmd_mdata_valid(w_dram_cmd_mdata_valid),
    .o_dram_cmd_mdata_ready(w_dram_cmd_mdata_ready),
    .o_dram_cmd_bg(w_dram_cmd_bg),
    .o_dram_cmd_ba(w_dram_cmd_ba),
    .do_wr(do_wr),
    .do_rd(do_rd),
    .o_ticket_idx(o_ticket_idx),
    .o_prefer_write(w_prefer_write)
  );

  //----------- DRAM command output ---------------------------------------------------------------
  // Target signal: o_dram_cmd_mdata, o_dram_cmd_mdata_valid - selected bank or refresh command and valid flag -> subchannel command translator
  //                o_dram_cmd_bg, o_dram_cmd_ba - bank group and bank address for the command -> subchannel command translator
  cmd_arbiter u_cmd_arbiter (
    .clk(clk),
    .rstn(rstn),
    .i_dram_cmd_mdata(w_dram_cmd_mdata),
    .i_dram_cmd_mdata_valid(w_dram_cmd_mdata_valid),
    .i_dram_cmd_bg(w_dram_cmd_bg),
    .i_dram_cmd_ba(w_dram_cmd_ba),
    .i_dram_cmd_mdata_ready(w_dram_cmd_mdata_ready),
    .i_preab(w_prea),
    .i_refab(w_ref),
    .o_dram_cmd_mdata(o_dram_cmd_mdata),
    .o_dram_cmd_mdata_valid(o_dram_cmd_mdata_valid),
    .o_dram_cmd_bg(o_dram_cmd_bg),
    .o_dram_cmd_ba(o_dram_cmd_ba)
  );

  //----------- Shared timing constraints ---------------------------------------------------------
  // Target signal: global_timer_free - expired timing intervals shared by all banks -> all bank handlers
  //                bg_timer_free - expired timing intervals for each bank group -> the four bank handlers in that group
  glob_timer #(
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_glob_timer (
    .clk(clk),
    .rstn(rstn),
    .bank_start(global_timer_start),
    .timer_free(global_timer_free)
  );

  for (genvar bg = 0; bg < 4; bg++) begin : g_bg_timer
    bg_timer #(
      .TIMER_WIDTH(TIMER_WIDTH)
    ) u_bg_timer (
      .clk(clk),
      .rstn(rstn),
      .bank_start(bg_timer_start[4*bg+:4]),
      .timer_free(bg_timer_free[bg])
    );
  end

endmodule
