`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Subchannel memory controller
// Target operating frequency: 100MHz

module mem_ctrl_subch_top #(
    parameter B_PENDING_WIDTH = $clog2(`STREAM_NUM * `TICKET_NUM + 2), // Width of each per-stream write response counter
    parameter int READ_DEPTH = `SUBCH_RD_ADDR_DEPTH,
    parameter int WRITE_DEPTH = `SUBCH_WR_ADDR_DEPTH,
    parameter int TICKET_NUM = `TICKET_NUM,
    localparam int TICKET_IDX_WIDTH = TICKET_NUM > 1 ? $clog2(TICKET_NUM) : 1
  )(
    input logic                clk,
    input logic                rstn,
    mem_subch_if.slave         mem_subch,
    lp_phy_subch_if.controller lp_subch_phy
  );

  //----------- Address translation ---------------------------------------------------------------
  // Target signal: w_valid - a translated read or write is ready -> u_mem_ctrl_core
  //                w_stream_id, w_trns_mdata, w_trns_bg, w_trns_ba - stream, transaction, bank group and bank address -> u_mem_ctrl_core
  //                w_ready - core accepts the translated request -> u_addr_translator
  wire w_ready;
  wire w_valid;
  wire [`STREAM_ID_WIDTH-1:0] w_stream_id;
  wire [`TRNS_MDATA_WIDTH-1:0] w_trns_mdata;
  wire [1:0] w_trns_ba;
  wire [1:0] w_trns_bg;

  addr_translator #(
    .READ_DEPTH(READ_DEPTH),
    .WRITE_DEPTH(WRITE_DEPTH)
  ) u_addr_translator (
    .clk(clk),
    .rstn(rstn),
    .rd_addr(mem_subch.araddr),
    .rd_addr_valid(mem_subch.arvalid),
    .rd_addr_id(mem_subch.arid),
    .rd_addr_ready(mem_subch.arready),
    .wr_addr(mem_subch.awaddr),
    .wr_addr_valid(mem_subch.awvalid),
    .wr_addr_id(mem_subch.awid),
    .wr_addr_ready(mem_subch.awready),
    .o_ready(w_ready),
    .o_valid(w_valid),
    .o_stream_id(w_stream_id),
    .o_trns_mdata(w_trns_mdata),
    .o_trns_ba(w_trns_ba),
    .o_trns_bg(w_trns_bg)
  );

  //----------- Command scheduling ----------------------------------------------------------------
  // Target signal: w_dram_cmd_mdata, w_dram_cmd_mdata_valid - scheduled DRAM command and valid flag -> u_cmd_translator
  //                w_dram_cmd_bg, w_dram_cmd_ba - bank group and bank address of the command -> u_cmd_translator
  //                w_do_rd, w_do_wr, w_ticket_idx - read/write stream enables and ticket for the scheduled transfer -> u_data_path
  wire [`DRAM_CMD_MDATA_WIDTH-1:0] w_dram_cmd_mdata;
  wire w_dram_cmd_mdata_valid;
  wire [1:0] w_dram_cmd_bg;
  wire [1:0] w_dram_cmd_ba;

  wire [`STREAM_NUM-1:0] w_do_wr;
  wire [`STREAM_NUM-1:0] w_do_rd;
  wire [TICKET_IDX_WIDTH-1:0] w_ticket_idx;
  wire [`STREAM_NUM-1:0] w_rd_ticket_pop;
  wire [`STREAM_NUM-1:0] w_wr_ticket_pop;

  mem_ctrl_core #(
    .TICKET_NUM(TICKET_NUM)
  ) u_mem_ctrl_core (
    .clk(clk),
    .rstn(rstn),
    .i_ready(w_ready),
    .i_valid(w_valid),
    .i_stream_id(w_stream_id),
    .i_trns_mdata(w_trns_mdata),
    .i_trns_ba(w_trns_ba),
    .i_trns_bg(w_trns_bg),
    .i_rd_ticket_pop(w_rd_ticket_pop),
    .i_wr_ticket_pop(w_wr_ticket_pop),
    .o_dram_cmd_mdata(w_dram_cmd_mdata),
    .o_dram_cmd_mdata_valid(w_dram_cmd_mdata_valid),
    .o_dram_cmd_bg(w_dram_cmd_bg),
    .o_dram_cmd_ba(w_dram_cmd_ba),
    .do_wr(w_do_wr),
    .do_rd(w_do_rd),
    .o_ticket_idx(w_ticket_idx)
  );

  //----------- PHY command encoding --------------------------------------------------------------
  // Target signal: lp_subch_phy.cs - chip-select bits for the encoded command -> subchannel PHY
  //                lp_subch_phy.ca_r, lp_subch_phy.ca_f - rising- and falling-edge command/address bits -> subchannel PHY
  cmd_translator u_cmd_translator (
    .clk(clk),
    .rstn(rstn),
    .i_dram_cmd_mdata(w_dram_cmd_mdata),
    .i_dram_cmd_mdata_valid(w_dram_cmd_mdata_valid),
    .i_dram_cmd_bg(w_dram_cmd_bg),
    .i_dram_cmd_ba(w_dram_cmd_ba),
    .PHY_CS(lp_subch_phy.cs),
    .PHY_CA_r(lp_subch_phy.ca_r),
    .PHY_CA_f(lp_subch_phy.ca_f)
  );

  //----------- Read and write data ---------------------------------------------------------------
  // Target signal: w_rd_ticket_pop - per-stream read ticket retired after data transfer -> u_mem_ctrl_core
  //                w_wr_ticket_pop - per-stream write ticket retired -> u_mem_ctrl_core and write response counters
  //                mem_subch.rdata - selected read data beat -> channel read response logic
  //                lp_subch_phy.write_dq - write data for the scheduled transfer -> subchannel PHY
  data_path #(
    .TICKET_NUM(TICKET_NUM)
  ) u_data_path (
    .clk(clk),
    .rstn(rstn),
    .wr_data(mem_subch.wdata),
    .wr_data_valid(mem_subch.wvalid),
    .wr_data_id(mem_subch.wid),
    .wr_data_ready(mem_subch.wready),
    .rd_data(mem_subch.rdata),
    .rd_data_valid(mem_subch.rvalid),
    .rd_data_id(mem_subch.rid),
    .rd_data_ready(mem_subch.rready),
    .rd_resp_en(mem_subch.rd_resp_en),
    .do_wr(w_do_wr),
    .do_rd(w_do_rd),
    .i_ticket_idx(w_ticket_idx),
    .o_rd_ticket_pop(w_rd_ticket_pop),
    .o_wr_ticket_pop(w_wr_ticket_pop),
    .DQ_in(lp_subch_phy.read_dq),
    .DQ_out(lp_subch_phy.write_dq)
  );

  //----------- Write response selection ----------------------------------------------------------
  // Target signal: mem_subch.bvalid, mem_subch.bid - one completed write and its stream ID each cycle a response is available -> channel write response counters
  logic [B_PENDING_WIDTH-1:0] r_b_pending[`STREAM_NUM-1:0];
  logic [`STREAM_ID_WIDTH-1:0] r_b_rr_start;
  logic w_b_selected_valid;
  logic [`STREAM_ID_WIDTH-1:0] w_b_selected_id;
  logic [`STREAM_ID_WIDTH-1:0] w_b_scan_id;

  // Target signal: w_b_selected_valid - a stream has a pending write completion -> mem_subch.bvalid and write response counters
  //                w_b_selected_id - first stream with a completion in round-robin order -> mem_subch.bid, write response counters and r_b_rr_start
  always_comb begin
    w_b_selected_valid = 1'b0;
    w_b_selected_id = 0;
    w_b_scan_id = 0;
    for (int b_scan_idx = 0; b_scan_idx < `STREAM_NUM; b_scan_idx++) begin
      w_b_scan_id = r_b_rr_start + b_scan_idx[`STREAM_ID_WIDTH-1:0];
      if (!w_b_selected_valid && (r_b_pending[w_b_scan_id] != 0)) begin
        w_b_selected_valid = 1'b1;
        w_b_selected_id = w_b_scan_id;
      end
    end
  end

  assign mem_subch.bvalid = w_b_selected_valid;
  assign mem_subch.bid = {{(8 - `STREAM_ID_WIDTH) {1'b0}}, w_b_selected_id};

  // Target signal: r_b_pending - write completions per stream awaiting a B pulse -> write response selection
  //                r_b_rr_start - first stream checked after the last B pulse -> w_b_scan_id
  always_ff @(posedge clk) begin
    if (!rstn) begin
      r_b_rr_start <= 0;
      for (int bi = 0; bi < `STREAM_NUM; bi++) begin
        r_b_pending[bi] <= 0;
      end
    end
    else begin
      if (w_b_selected_valid) r_b_rr_start <= w_b_selected_id + 1'b1;

      for (int bi = 0; bi < `STREAM_NUM; bi++) begin
        case ({w_wr_ticket_pop[bi], (w_b_selected_valid && (w_b_selected_id == bi[`STREAM_ID_WIDTH-1:0]))})
          2'b10: r_b_pending[bi] <= r_b_pending[bi] + 1'b1;
          2'b01: r_b_pending[bi] <= r_b_pending[bi] - 1'b1;
          default: r_b_pending[bi] <= r_b_pending[bi];
        endcase
      end
    end
  end

endmodule
