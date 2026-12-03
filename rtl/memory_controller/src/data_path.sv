`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Data Path module
// Target operating frequency: 100MHz

module data_path #(
    parameter int TICKET_NUM = `TICKET_NUM,
    localparam int TICKET_IDX_WIDTH = TICKET_NUM > 1 ? $clog2(TICKET_NUM) : 1
  )(
    // System signals
    input                               clk,
    input                               rstn,

    // Read and write data channels
    input [255:0]                       wr_data,
    input                               wr_data_valid,
    input [`STREAM_ID_WIDTH-1:0]        wr_data_id,
    output logic                        wr_data_ready,
    output logic [255:0]                rd_data,
    output logic                        rd_data_valid,
    output logic [`STREAM_ID_WIDTH-1:0] rd_data_id,
    input                               rd_data_ready,
    input [`STREAM_NUM-1:0]             rd_resp_en,

    // mem_ctrl_core signals
    input [`STREAM_NUM-1:0]             do_wr,
    input [`STREAM_NUM-1:0]             do_rd,
    input [TICKET_IDX_WIDTH-1:0]       i_ticket_idx,
    output [`STREAM_NUM-1:0]            o_rd_ticket_pop,
    output [`STREAM_NUM-1:0]            o_wr_ticket_pop,

    // LPDDR6 PHY
    input [47:0]                        DQ_in,
    output logic [47:0]                 DQ_out
  );

  //----------- Wires ---------------------------------------------------------------------
  wire [255:0] w_rd_data[`STREAM_NUM-1:0];
  wire w_rd_data_valid[`STREAM_NUM-1:0];
  logic w_rd_data_ready[`STREAM_NUM-1:0];
  logic [`STREAM_NUM-1:0] w_rd_data_grant;
  wire [`STREAM_NUM-1:0] w_istop;
  wire [`STREAM_NUM-1:0] w_DQ_valid;
  wire [47:0] w_DQ_out[`STREAM_NUM-1:0];
  (* max_fanout = 32 *) logic [`STREAM_NUM-1:0] w_wr_data_valid;
  wire [`STREAM_NUM-1:0] w_wr_data_ready;

  //----------- Read data arbitrate ---------------------------------------------------------------------

  //should issue ready for "single" data handler
  logic stream_selected;
  logic r_rd_stall_hold;
  logic [`STREAM_ID_WIDTH-1:0] r_rd_stall_id;
  logic [`STREAM_ID_WIDTH-1:0] r_rd_rr_start;

  always_comb begin
    stream_selected = 0;
    w_rd_data_grant = 0;
    rd_data = 0;
    rd_data_valid = 0;
    rd_data_id = 0;
    if (r_rd_stall_hold) begin
      w_rd_data_grant[r_rd_stall_id] = 1'b1;
      rd_data = w_rd_data[r_rd_stall_id];
      rd_data_valid = w_rd_data_valid[r_rd_stall_id];
      rd_data_id = r_rd_stall_id;
    end
    else begin
      for (int rd_sel_idx = 0; rd_sel_idx < `STREAM_NUM; rd_sel_idx++) begin
        if ((rd_sel_idx >= r_rd_rr_start) && w_rd_data_valid[rd_sel_idx] && rd_resp_en[rd_sel_idx] && !stream_selected) begin
          w_rd_data_grant[rd_sel_idx] = 1'b1;
          rd_data = w_rd_data[rd_sel_idx];
          rd_data_valid = 1'b1;
          rd_data_id = rd_sel_idx[`STREAM_ID_WIDTH-1:0];
          stream_selected = 1;
        end
      end
      for (int rd_sel_idx = 0; rd_sel_idx < `STREAM_NUM; rd_sel_idx++) begin
        if ((rd_sel_idx < r_rd_rr_start) && w_rd_data_valid[rd_sel_idx] && rd_resp_en[rd_sel_idx] && !stream_selected) begin
          w_rd_data_grant[rd_sel_idx] = 1'b1;
          rd_data = w_rd_data[rd_sel_idx];
          rd_data_valid = 1'b1;
          rd_data_id = rd_sel_idx[`STREAM_ID_WIDTH-1:0];
          stream_selected = 1;
        end
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_rd_stall_hold <= 1'b0;
      r_rd_stall_id <= 0;
      r_rd_rr_start <= 0;
    end
    else begin
      if (rd_data_valid && rd_data_ready) r_rd_rr_start <= rd_data_id + 1'b1;
      if (r_rd_stall_hold) begin
        if (rd_data_valid && rd_data_ready) r_rd_stall_hold <= 1'b0;
      end
      else if (rd_data_valid && !rd_data_ready) begin
        r_rd_stall_hold <= 1'b1;
        r_rd_stall_id <= rd_data_id;
      end
    end
  end

  always_comb begin
    for (int rd_ready_idx = 0; rd_ready_idx < `STREAM_NUM; rd_ready_idx++) begin
      w_rd_data_ready[rd_ready_idx] = w_rd_data_grant[rd_ready_idx] & rd_data_ready;
    end
  end

  //----------- Write data arbitrate ---------------------------------------------------------------------
  always_comb begin
    w_wr_data_valid = 0;
    wr_data_ready = 0;
    DQ_out = 0;
    // Switch
    for (int i = `STREAM_NUM - 1; i >= 0; i--) begin
      if (wr_data_id == i[`STREAM_ID_WIDTH-1:0]) begin
        w_wr_data_valid[i] = wr_data_valid;
        wr_data_ready = w_wr_data_ready[i];
      end
    end
    // DQ out
    for (int i = `STREAM_NUM - 1; i >= 0; i--) begin
      if (w_DQ_valid[i]) begin
        DQ_out = w_DQ_out[i];
      end
    end
  end
  //----------- Modules ---------------------------------------------------------------------

  genvar j;
  generate
    for (j = 0; j < `STREAM_NUM; j = j + 1) begin : GEN_RD_HANDLER
      rd_data_handler #(
        .TICKET_NUM(TICKET_NUM),
        .RL(`RL)
      ) u_rd_data_handler (
        .clk(clk),
        .rstn(rstn),
        .rd_data(w_rd_data[j]),
        .rd_data_valid(w_rd_data_valid[j]),
        .rd_data_ready(w_rd_data_ready[j]),
        .do_rd(do_rd[j]),
        .i_ticket_idx(i_ticket_idx),
        .o_ticket_pop(o_rd_ticket_pop[j]),
        .DQ_in(DQ_in)
      );
    end
  endgenerate

  generate
    for (j = 0; j < `STREAM_NUM; j = j + 1) begin : GEN_WR_HANDLER
      wr_data_handler #(
        .TICKET_NUM(TICKET_NUM),
        .WL(`WL)
      ) u_wr_data_handler (
        .clk(clk),
        .rstn(rstn),
        .wr_data(wr_data),
        .wr_data_valid(w_wr_data_valid[j]),
        .wr_data_ready(w_wr_data_ready[j]),
        .do_wr(do_wr[j]),
        .i_ticket_idx(i_ticket_idx),
        .o_ticket_pop(o_wr_ticket_pop[j]),
        .DQ_out(w_DQ_out[j]),
        .DQ_valid(w_DQ_valid[j])
      );
    end
  endgenerate
endmodule
