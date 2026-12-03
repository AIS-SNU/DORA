`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Global Timer module
// Target operating frequency: 100MHz

module glob_timer #(
    parameter TIMER_WIDTH = 32
  )(
    input wire                       clk,
    input wire                       rstn,
    input wire [`GLOB_TIME_NUM-1:0]  bank_start [15:0],
    output wire [`GLOB_TIME_NUM-1:0] timer_free
  );

  logic [`GLOB_TIME_NUM-1:0] timer_start;

  always_comb begin
    timer_start = '0;
    for (int bank = 0; bank < 16; bank++) begin
      timer_start |= bank_start[bank];
    end
  end

  base_timer #(
    .TIME_PARAM(`nRRD),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_rrd_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`GLOB_RRD_OFFSET]),
    .o_free(timer_free[`GLOB_RRD_OFFSET])
  );

  base_timer #(
    .TIME_PARAM(`nPPD),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_ppd_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`GLOB_PPD_OFFSET]),
    .o_free(timer_free[`GLOB_PPD_OFFSET])
  );

  base_timer #(
    .TIME_PARAM(`nCCDS),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_ccds_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`GLOB_CCDS_OFFSET]),
    .o_free(timer_free[`GLOB_CCDS_OFFSET])
  );

  base_timer #(
    .TIME_PARAM(`nWTRS_TRANS),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_wtrs_trans_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`GLOB_WTRS_TRANS_OFFSET]),
    .o_free(timer_free[`GLOB_WTRS_TRANS_OFFSET])
  );

  base_timer #(
    .TIME_PARAM(`nRTWS),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_rtws_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`GLOB_RTWS_OFFSET]),
    .o_free(timer_free[`GLOB_RTWS_OFFSET])
  );

  faw_timer #(
    .TIME_PARAM(`nFAW),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_faw_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`GLOB_FAW_OFFSET]),
    .o_free(timer_free[`GLOB_FAW_OFFSET])
  );

endmodule
