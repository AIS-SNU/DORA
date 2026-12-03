`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Bank Group Timer module
// Target operating frequency: 100MHz

module bg_timer #(
    parameter TIMER_WIDTH = 32
  )(
    input wire                              clk,
    input wire                              rstn,
    input wire [`BG_INTERNAL_TIME_NUM-1:0]  bank_start [3:0],
    output wire [`BG_INTERNAL_TIME_NUM-1:0] timer_free
  );

  logic [`BG_INTERNAL_TIME_NUM-1:0] timer_start;

  always_comb begin
    timer_start = '0;
    for (int bank = 0; bank < 4; bank++) begin
      timer_start |= bank_start[bank];
    end
  end

  base_timer #(
    .TIME_PARAM(`nCCDL),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_ccdl_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`BG_INTERNAL_CCDL_OFFSET]),
    .o_free(timer_free[`BG_INTERNAL_CCDL_OFFSET])
  );

  base_timer #(
    .TIME_PARAM(`nWTRL_TRANS),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_wtrl_trans_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`BG_INTERNAL_WTRL_TRANS_OFFSET]),
    .o_free(timer_free[`BG_INTERNAL_WTRL_TRANS_OFFSET])
  );

  base_timer #(
    .TIME_PARAM(`nRTWL),
    .TIMER_WIDTH(TIMER_WIDTH)
  ) u_rtwl_timer (
    .clk(clk),
    .rstn(rstn),
    .i_start(timer_start[`BG_INTERNAL_RTWL_OFFSET]),
    .o_free(timer_free[`BG_INTERNAL_RTWL_OFFSET])
  );

endmodule
