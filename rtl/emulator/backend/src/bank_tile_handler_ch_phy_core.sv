`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Dual pseudo-channel bank tile handler for the raw Xilinx HBM PHY
module bank_tile_handler_ch_phy_core #(
    parameter OP_SID = 0,
    parameter WRITE_ADDR_FROM_CTRL = 0,
    parameter BRAM_BUFF_KB = 2,
    parameter SPLIT_RD_WR_BRAM = 0,
    parameter AXIS_DATA_WIDTH = 72,
    parameter DATA_WIDTH_BYTE = 32,
    parameter DATA_WIDTH = 8 * DATA_WIDTH_BYTE,
    parameter BURST_BEATS = BRAM_BUFF_KB * 1024 / DATA_WIDTH_BYTE,
    parameter BRAM_ADDR_WIDTH = $clog2(BURST_BEATS),

    // 400 MHz DFI timing
    parameter TRREFD_RR_DFI_CYC = 8,  // REFSB to REFSB
    parameter TRREFD_RA_DFI_CYC = 4,  // REFSB to ACT
    parameter REFSB_INTERVAL_DFI_CYC = 10,  // Requested refresh spacing
    parameter TRFCSB_DFI_CYC = 64,
    parameter REF_RELOAD_EXTRA_DFI_CYC = 10,  // Extra delay before the next refresh sweep
    parameter TRRD_DFI_CYC = 2,
    parameter TRCDWR_DFI_CYC = 4,
    parameter TRCDRD_DFI_CYC = 6,
    parameter TWR_DFI_CYC = 13,  // MRS: ceil((WL 8 + BL/2 2 + WR 16) / 2)
    parameter TRTP_DFI_CYC = 3,
    parameter TRP_DFI_CYC = 6,

    // HBM initialization
    parameter P_DRIVE_PRECHARGE_CMD = 76,
    parameter P_DRIVE_ACT_CMD = 160,
    parameter P_MRS_CNT = 8'h80
  )(
    input logic           clk,
    input logic           rstn,

    ctrl_axis_if.receiver pc0_ctrl,
    ctrl_axis_if.receiver pc1_ctrl,
    bram_if.master        pc0_bram,
    bram_if.master        pc1_bram,
    hbm_dfi_if.controller hbm,

    output logic          ready
  );

  localparam PAR = 1'b1;

  localparam [3:0] MR0_addr = 4'b0000;
  localparam [3:0] MR1_addr = 4'b0001;
  localparam [3:0] MR2_addr = 4'b0010;
  localparam [3:0] MR3_addr = 4'b0011;
  localparam [3:0] MR4_addr = 4'b0100;
  localparam [3:0] MR5_addr = 4'b0101;
  localparam [3:0] MR6_addr = 4'b0110;
  localparam [3:0] MR7_addr = 4'b0111;
  localparam [3:0] MR15_addr = 4'b1111;

  localparam [11:0] ROW_NOP = {3'b111, PAR, 5'b11111, 3'b111};
  localparam [15:0] COL_NOP = {5'b11111, PAR, 7'b1111111, 3'b111};

  typedef enum logic [1:0] {
    INIT_IDLE = 2'd0,
    INIT_MRS = 2'd1,
    INIT_READY = 2'd2
  } init_state_t;

  typedef enum logic [3:0] {
    PC_IDLE = 4'd0,
    PC_WAIT_OPEN = 4'd1,
    PC_WR_BURST = 4'd4,
    PC_WR_TWR = 4'd5,
    PC_RD_BURST = 4'd6,
    PC_RD_DRAIN = 4'd7,
    PC_RD_TRTP = 4'd8,
    PC_WAIT_PRE = 4'd9
  } pc_state_t;

  typedef enum logic [3:0] {
    ROW_IDLE = 4'd0,
    ROW_OPEN_ACT0 = 4'd1,
    ROW_OPEN_TRRD = 4'd2,
    ROW_OPEN_ACT1 = 4'd3,
    ROW_OPEN_TRCD = 4'd4,
    ROW_PRE0 = 4'd5,
    ROW_PRE1 = 4'd6,
    ROW_TRP = 4'd7,
    ROW_REF = 4'd8
  } row_state_t;

  typedef enum logic [1:0] {
    RF_IDLE = 2'd0,
    RF_SWEEP = 2'd1
  } ref_state_t;

  typedef enum logic [1:0] {
    ROW_REQ_NONE = 2'd0,
    ROW_REQ_CLOSE = 2'd1,
    ROW_REQ_OPEN = 2'd2,
    ROW_REQ_REF = 2'd3
  } row_req_kind_t;

  localparam integer WRDATA_DELAY_CYC = 4;
  localparam integer BRAM_RD_LATENCY_CYC = 2;
  localparam integer BRAM_RD_VISIBLE_CYC = BRAM_RD_LATENCY_CYC + 1;
  localparam integer BRAM_RD_HOLD_CYC = BRAM_RD_VISIBLE_CYC;
  localparam integer WRDATA_CAPTURE_DELAY_CYC = WRDATA_DELAY_CYC - BRAM_RD_VISIBLE_CYC;
  localparam integer WRDATA_CAPTURE_LAST_TAP = WRDATA_CAPTURE_DELAY_CYC - 1;
  localparam integer REF_BUSY_PIPE_CYC = (TRFCSB_DFI_CYC > 1) ? (TRFCSB_DFI_CYC - 1) : 1;
  localparam integer REF_BUSY_LAST_TAP = REF_BUSY_PIPE_CYC - 1;

  /* verilator lint_off WIDTHEXPAND */
  /* verilator lint_off WIDTHTRUNC */
  /* verilator lint_off UNUSEDSIGNAL */
  function automatic logic [6:0] param_to_7(input integer value);
    param_to_7 = value[6:0];
  endfunction

  function automatic logic [4:0] bank_id(input logic sid, input logic [3:0] ba);
    bank_id = {sid, ba};
  endfunction

  function automatic logic [3:0] alt_bank(input logic [3:0] ba);
    alt_bank = ba ^ 4'h4;
  endfunction

  function automatic logic [3:0] bank_pair_to_ba0(input logic [2:0] pair);
    bank_pair_to_ba0 = {pair[2], 1'b0, pair[1:0]};
  endfunction

  function automatic logic [11:0] enc_act_row0(input logic sid, input logic pc, input logic [3:0] ba, input logic [13:0] row);
    enc_act_row0 = {ba[3], row[13], pc, PAR, row[12:11], ba[2:0], sid, 2'b10};
  endfunction

  function automatic logic [11:0] enc_act_row1(input logic [13:0] row);
    enc_act_row1 = {row[4:2], PAR, row[1:0], row[10:5]};
  endfunction

  function automatic logic [11:0] enc_pre(input logic sid, input logic pc, input logic [3:0] ba);
    enc_pre = {ba[3], 1'b0, pc, PAR, sid, 1'b1, ba[2:0], 3'b011};
  endfunction

  function automatic logic [11:0] enc_refsb(input logic sid, input logic pc, input logic [3:0] ba);
    enc_refsb = {ba[3], 1'b0, pc, PAR, sid, 1'b1, ba[2:0], 3'b100};
  endfunction

  function automatic logic [15:0] enc_rd(input logic sid, input logic pc, input logic [3:0] ba, input logic [4:0] col);
    enc_rd = {pc, col[4:1], PAR, col[0], sid, ba[3:0], 4'b0101};
  endfunction

  function automatic logic [15:0] enc_wr(input logic sid, input logic pc, input logic [3:0] ba, input logic [4:0] col);
    enc_wr = {pc, col[4:1], PAR, col[0], sid, ba[3:0], 4'b0001};
  endfunction
  /* verilator lint_on UNUSEDSIGNAL */
  /* verilator lint_on WIDTHTRUNC */
  /* verilator lint_on WIDTHEXPAND */

  localparam [6:0] BURST_BEATS_7 = param_to_7(BURST_BEATS);
  localparam [6:0] BURST_BEATS_LAST_7 = param_to_7(BURST_BEATS - 1);
  localparam integer PC_TIMER_MAX = (TWR_DFI_CYC > TRTP_DFI_CYC) ? TWR_DFI_CYC : TRTP_DFI_CYC;
  localparam integer PC_TIMER_WIDTH = (PC_TIMER_MAX < 2) ? 1 : $clog2(PC_TIMER_MAX + 1);
  localparam [PC_TIMER_WIDTH-1:0] BRAM_RD_HOLD_LOAD = BRAM_RD_HOLD_CYC[PC_TIMER_WIDTH-1:0];
  localparam [PC_TIMER_WIDTH-1:0] TWR_TIMER_LOAD = (TWR_DFI_CYC > 1) ? (TWR_DFI_CYC - 1) : 0;
  localparam [PC_TIMER_WIDTH-1:0] TRTP_TIMER_LOAD = (TRTP_DFI_CYC > 1) ? (TRTP_DFI_CYC - 1) : 0;

  localparam integer ROW_TIMER_MAX = (TRCDRD_DFI_CYC > TRCDWR_DFI_CYC) ? ((TRCDRD_DFI_CYC > TRP_DFI_CYC) ? ((TRCDRD_DFI_CYC > TRRD_DFI_CYC) ? TRCDRD_DFI_CYC : TRRD_DFI_CYC) : ((TRP_DFI_CYC > TRRD_DFI_CYC) ? TRP_DFI_CYC : TRRD_DFI_CYC)) : ((TRCDWR_DFI_CYC > TRP_DFI_CYC) ? ((TRCDWR_DFI_CYC > TRRD_DFI_CYC) ? TRCDWR_DFI_CYC : TRRD_DFI_CYC) : ((TRP_DFI_CYC > TRRD_DFI_CYC) ? TRP_DFI_CYC : TRRD_DFI_CYC));
  localparam integer ROW_TIMER_WIDTH = (ROW_TIMER_MAX < 2) ? 1 : $clog2(ROW_TIMER_MAX + 1);
  localparam [ROW_TIMER_WIDTH-1:0] TRRD_TIMER_LOAD = (TRRD_DFI_CYC > 1) ? (TRRD_DFI_CYC - 1) : 0;
  localparam [ROW_TIMER_WIDTH-1:0] TRCDWR_TIMER_LOAD = (TRCDWR_DFI_CYC > 1) ? (TRCDWR_DFI_CYC - 1) : 0;
  localparam [ROW_TIMER_WIDTH-1:0] TRCDRD_TIMER_LOAD = (TRCDRD_DFI_CYC > 1) ? (TRCDRD_DFI_CYC - 1) : 0;
  localparam [ROW_TIMER_WIDTH-1:0] TRP_TIMER_LOAD = (TRP_DFI_CYC > 1) ? (TRP_DFI_CYC - 1) : 0;

  localparam integer REFSB_INTERVAL_EFFECTIVE_DFI_CYC = (REFSB_INTERVAL_DFI_CYC > TRREFD_RR_DFI_CYC) ? REFSB_INTERVAL_DFI_CYC : TRREFD_RR_DFI_CYC;
  localparam integer TRREFD_MAX_DFI_CYC = (REFSB_INTERVAL_EFFECTIVE_DFI_CYC > TRREFD_RA_DFI_CYC) ? REFSB_INTERVAL_EFFECTIVE_DFI_CYC : TRREFD_RA_DFI_CYC;
  localparam integer REF_GAP_TIMER_WIDTH = (TRREFD_MAX_DFI_CYC < 2) ? 1 : $clog2(TRREFD_MAX_DFI_CYC + 1);
  /* verilator lint_off WIDTHTRUNC */
  localparam [REF_GAP_TIMER_WIDTH-1:0] TRREFD_TIMER_LOAD = (TRREFD_RA_DFI_CYC > 2) ? (TRREFD_RA_DFI_CYC - 2) : 0;
  localparam [REF_GAP_TIMER_WIDTH-1:0] REF_NEXT_TIMER_LOAD = (REFSB_INTERVAL_EFFECTIVE_DFI_CYC > 3) ? (REFSB_INTERVAL_EFFECTIVE_DFI_CYC - 3) : 0;

  localparam integer REF_RELOAD_GAP_DFI_CYC = TRFCSB_DFI_CYC + REF_RELOAD_EXTRA_DFI_CYC;
  localparam integer REF_RELOAD_TIMER_WIDTH = (REF_RELOAD_GAP_DFI_CYC < 2) ? 1 : $clog2(REF_RELOAD_GAP_DFI_CYC + 1);
  localparam [REF_RELOAD_TIMER_WIDTH-1:0] REF_RELOAD_TIMER_LOAD = (REF_RELOAD_GAP_DFI_CYC > 1) ? (REF_RELOAD_GAP_DFI_CYC - 1) : 0;
  /* verilator lint_on WIDTHTRUNC */

  wire op_sid = OP_SID[0];

  assign hbm.dfi_dw_wrdata_mask_p0 = 32'h0000_0000;
  assign hbm.dfi_dw_wrdata_dbi_p0 = 32'h0000_0000;
  assign hbm.dfi_dw_wrdata_par_p0 = 8'h00;
  assign hbm.dfi_dw_wrdata_dq_en_p0 = 8'h00;
  assign hbm.dfi_dw_wrdata_par_en_p0 = 8'h00;
  assign hbm.dfi_dw_wrdata_dqs_p0 = 8'hff;
  assign hbm.dfi_dw_wrdata_mask_p1 = 32'h0000_0000;
  assign hbm.dfi_dw_wrdata_dbi_p1 = 32'h0000_0000;
  assign hbm.dfi_dw_wrdata_par_p1 = 8'h00;
  assign hbm.dfi_dw_wrdata_dq_en_p1 = 8'h00;
  assign hbm.dfi_dw_wrdata_par_en_p1 = 8'h00;
  assign hbm.dfi_dw_wrdata_dqs_p1 = 8'hff;
  assign hbm.dfi_aw_ck_dis = 1'b0;
  assign hbm.dfi_lp_pwr_e_req = 1'b0;
  assign hbm.dfi_lp_sr_e_req = 1'b0;
  assign hbm.dfi_lp_pwr_x_e_req = 1'b0;
  assign hbm.dfi_aw_tx_indx_ld = 1'b0;
  assign hbm.dfi_dw_tx_indx_ld = 1'b0;
  assign hbm.dfi_dw_rx_indx_ld = 1'b0;
  assign hbm.dfi_ctrlupd_ack = 1'b0;
  assign hbm.dfi_phyupd_req = 1'b0;

  assign pc0_bram.clk = clk;
  assign pc1_bram.clk = clk;

  // HBM initialization and mode registers
  logic init_rst_b;
  init_state_t init_state;
  logic [3:0] cke_cnt;
  logic [11:0] precharge_lat_cnt;
  logic precharge_lat_done;
  logic [7:0] mrs_reg_cnt;
  logic [11:0] activate_lat_cnt;
  logic mrs_lat_done;

  init_state_t init_state_n;
  assign init_state_n = (init_state == INIT_IDLE) ? (init_rst_b ? INIT_MRS : INIT_IDLE) : (init_state == INIT_MRS) ? (!init_rst_b ? INIT_IDLE : (mrs_lat_done ? INIT_READY : INIT_MRS)) : (init_state == INIT_READY) ? (!init_rst_b ? INIT_IDLE : INIT_READY) : INIT_IDLE;

  always_ff @(posedge clk) begin
    if (!rstn) begin
      init_state <= INIT_IDLE;
      init_rst_b <= 1'b0;
      ready <= 1'b0;
      hbm.dfi_init_start <= 1'b0;
      cke_cnt <= 4'h0;
      precharge_lat_cnt <= 12'h000;
      precharge_lat_done <= 1'b0;
      mrs_reg_cnt <= 8'h00;
      activate_lat_cnt <= 12'h000;
      mrs_lat_done <= 1'b0;
      hbm.dfi_aw_ck_p0 <= 2'b00;
      hbm.dfi_aw_cke_p0 <= 2'b00;
      hbm.dfi_aw_ck_p1 <= 2'b00;
      hbm.dfi_aw_cke_p1 <= 2'b00;
    end
    else begin
      init_state <= init_state_n;
      init_rst_b <= hbm.dfi_init_complete && precharge_lat_done;
      ready <= (init_state == INIT_READY);
      if (hbm.dfi_rst_buf_n) begin
        hbm.dfi_init_start <= 1'b1;
      end
      if (hbm.dfi_init_complete && cke_cnt != 4'hf) begin
        cke_cnt <= cke_cnt + 1'b1;
      end
      if (cke_cnt == 4'he) begin
        hbm.dfi_aw_ck_p0 <= 2'b01;
        hbm.dfi_aw_cke_p0 <= 2'b11;
        hbm.dfi_aw_ck_p1 <= 2'b01;
        hbm.dfi_aw_cke_p1 <= 2'b11;
      end
      if (init_state == INIT_IDLE && hbm.dfi_init_complete && precharge_lat_cnt != P_DRIVE_PRECHARGE_CMD) begin
        precharge_lat_cnt <= precharge_lat_cnt + 1'b1;
      end
      precharge_lat_done <= (precharge_lat_cnt >= P_DRIVE_PRECHARGE_CMD);
      if (init_state == INIT_MRS && mrs_reg_cnt != P_MRS_CNT) begin
        mrs_reg_cnt <= mrs_reg_cnt + 1'b1;
      end
      if (init_state == INIT_MRS && mrs_reg_cnt == P_MRS_CNT && activate_lat_cnt != P_DRIVE_ACT_CMD) begin
        activate_lat_cnt <= activate_lat_cnt + 1'b1;
      end
      mrs_lat_done <= (activate_lat_cnt >= P_DRIVE_ACT_CMD);
    end
  end

  // One tile request per pseudo-channel
  pc_state_t pc_state[0:1];
  logic pc_is_write[0:1];
  logic [13:0] pc_row[0:1];
  logic [2:0] pc_bank_pair[0:1];
  logic [BRAM_ADDR_WIDTH-1:0] bram_addr_r[0:1];
  logic [DATA_WIDTH-1:0] bram_dout_r[0:1];
  logic bram_we_r[0:1];
  logic bram_en_r[0:1];
  logic [`COL_WIDTH-1:0] pc_wr_bitmap[0:1];
  logic pc_ctrl_pending[0:1];
  logic [AXIS_DATA_WIDTH-1:0] pc_ctrl_pending_data[0:1];
  logic pc_ctrl_stage_valid[0:1];
  logic [AXIS_DATA_WIDTH-1:0] pc_ctrl_stage_data[0:1];
  logic [6:0] col_cnt[0:1];
  logic [6:0] rd_cap_cnt[0:1];
  logic [PC_TIMER_WIDTH-1:0] pc_timer[0:1];
  logic [PC_TIMER_WIDTH-1:0] bram_rd_hold_cnt[0:1];
  logic [1:0] wr_bram_rd_valid_d0;
  logic [1:0] wr_bram_rd_valid_d1;
  logic [1:0] wr_bram_rd_valid_d2;

  wire [1:0] open_req;
  wire [1:0] close_req;
  wire [1:0] open_done;
  wire [1:0] close_done;

  wire pc0_ctrl_rd_flag = pc_ctrl_stage_data[0][AXIS_DATA_WIDTH-1];
  wire pc0_ctrl_wr_flag = pc_ctrl_stage_data[0][AXIS_DATA_WIDTH-2];
  wire pc1_ctrl_rd_flag = pc_ctrl_stage_data[1][AXIS_DATA_WIDTH-1];
  wire pc1_ctrl_wr_flag = pc_ctrl_stage_data[1][AXIS_DATA_WIDTH-2];

  assign pc0_ctrl.ready = ready && !pc_ctrl_stage_valid[0];
  assign pc1_ctrl.ready = ready && !pc_ctrl_stage_valid[1];

  wire pc0_ctrl_stage_load = pc0_ctrl.valid && pc0_ctrl.ready;
  wire pc1_ctrl_stage_load = pc1_ctrl.valid && pc1_ctrl.ready;
  wire pc0_ctrl_recv = ready && pc_ctrl_stage_valid[0];
  wire pc1_ctrl_recv = ready && pc_ctrl_stage_valid[1];
  wire pc0_ctrl_cmd_recv = pc0_ctrl_recv && (pc0_ctrl_rd_flag || pc0_ctrl_wr_flag);
  wire pc1_ctrl_cmd_recv = pc1_ctrl_recv && (pc1_ctrl_rd_flag || pc1_ctrl_wr_flag);
  wire pc0_take_pending_ctrl = (pc_state[0] == PC_IDLE) && pc_ctrl_pending[0];
  wire pc1_take_pending_ctrl = (pc_state[1] == PC_IDLE) && pc_ctrl_pending[1];
  wire pc0_take_direct_ctrl = (pc_state[0] == PC_IDLE) && !pc_ctrl_pending[0] && pc0_ctrl_cmd_recv;
  wire pc1_take_direct_ctrl = (pc_state[1] == PC_IDLE) && !pc_ctrl_pending[1] && pc1_ctrl_cmd_recv;
  wire pc0_start_ctrl = pc0_take_pending_ctrl || pc0_take_direct_ctrl;
  wire pc1_start_ctrl = pc1_take_pending_ctrl || pc1_take_direct_ctrl;
  wire [AXIS_DATA_WIDTH-1:0] pc0_start_ctrl_data = pc_ctrl_pending[0] ? pc_ctrl_pending_data[0] : pc_ctrl_stage_data[0];
  wire [AXIS_DATA_WIDTH-1:0] pc1_start_ctrl_data = pc_ctrl_pending[1] ? pc_ctrl_pending_data[1] : pc_ctrl_stage_data[1];
  wire pc0_start_rd = pc0_start_ctrl && pc0_start_ctrl_data[AXIS_DATA_WIDTH-1];
  wire pc0_start_wr = pc0_start_ctrl && pc0_start_ctrl_data[AXIS_DATA_WIDTH-2];
  wire pc1_start_rd = pc1_start_ctrl && pc1_start_ctrl_data[AXIS_DATA_WIDTH-1];
  wire pc1_start_wr = pc1_start_ctrl && pc1_start_ctrl_data[AXIS_DATA_WIDTH-2];
  wire pc0_bitmap_recv = pc0_ctrl_recv && !pc0_ctrl_rd_flag && !pc0_ctrl_wr_flag;
  wire pc1_bitmap_recv = pc1_ctrl_recv && !pc1_ctrl_rd_flag && !pc1_ctrl_wr_flag;
  wire [`COL_WIDTH-1:0] pc0_wr_bitmap_next = pc0_bitmap_recv ? pc_ctrl_stage_data[0][`COL_WIDTH-1:0] : pc_wr_bitmap[0];
  wire [`COL_WIDTH-1:0] pc1_wr_bitmap_next = pc1_bitmap_recv ? pc_ctrl_stage_data[1][`COL_WIDTH-1:0] : pc_wr_bitmap[1];
  wire pc0_rd_cap_skip = pc_wr_bitmap[0][rd_cap_cnt[0][5:0]];
  wire pc1_rd_cap_skip = pc_wr_bitmap[1][rd_cap_cnt[1][5:0]];

  generate
    if (SPLIT_RD_WR_BRAM != 0) begin : gen_pc0_split_bram_addr
      assign pc0_bram.addr = {~pc_is_write[0], bram_addr_r[0]};
    end
    else begin : gen_pc0_shared_bram_addr
      assign pc0_bram.addr = bram_addr_r[0];
    end
  endgenerate
  assign pc0_bram.wdata = bram_dout_r[0];
  assign pc0_bram.we = bram_we_r[0];
  assign pc0_bram.en = bram_en_r[0];
  generate
    if (SPLIT_RD_WR_BRAM != 0) begin : gen_pc1_split_bram_addr
      assign pc1_bram.addr = {~pc_is_write[1], bram_addr_r[1]};
    end
    else begin : gen_pc1_shared_bram_addr
      assign pc1_bram.addr = bram_addr_r[1];
    end
  endgenerate
  assign pc1_bram.wdata = bram_dout_r[1];
  assign pc1_bram.we = bram_we_r[1];
  assign pc1_bram.en = bram_en_r[1];

  wire [DATA_WIDTH-1:0] pc_bram_din[0:1];
  assign pc_bram_din[0] = pc0_bram.rdata;
  assign pc_bram_din[1] = pc1_bram.rdata;

  // Delay read data and valid together by one DFI clock
  logic [255:0] dfi_dw_rddata_p0_q;
  logic [255:0] dfi_dw_rddata_p1_q;
  logic [3:0] dfi_dw_rddata_valid_q;
  always_ff @(posedge clk) begin
    if (!rstn) begin
      dfi_dw_rddata_p0_q <= 256'h0;
      dfi_dw_rddata_p1_q <= 256'h0;
      dfi_dw_rddata_valid_q <= 4'h0;
    end
    else begin
      dfi_dw_rddata_p0_q <= hbm.dfi_dw_rddata_p0;
      dfi_dw_rddata_p1_q <= hbm.dfi_dw_rddata_p1;
      dfi_dw_rddata_valid_q <= hbm.dfi_dw_rddata_valid;
    end
  end

  wire selected_rd_valid_pc0 = (dfi_dw_rddata_valid_q[1:0] != 2'b00);
  wire selected_rd_valid_pc1 = (dfi_dw_rddata_valid_q[3:2] != 2'b00);
  wire [255:0] rddata_pc0 = {dfi_dw_rddata_p1_q[191:128], dfi_dw_rddata_p1_q[63:0], dfi_dw_rddata_p0_q[191:128], dfi_dw_rddata_p0_q[63:0]};
  wire [255:0] rddata_pc1 = {dfi_dw_rddata_p1_q[255:192], dfi_dw_rddata_p1_q[127:64], dfi_dw_rddata_p0_q[255:192], dfi_dw_rddata_p0_q[127:64]};

  wire pc0_wr_issue = (pc_state[0] == PC_WR_BURST);
  wire pc1_wr_issue = (pc_state[1] == PC_WR_BURST);
  wire pc0_rd_issue = (pc_state[0] == PC_RD_BURST);
  wire pc1_rd_issue = (pc_state[1] == PC_RD_BURST);

  wire [3:0] pc0_ba0 = bank_pair_to_ba0(pc_bank_pair[0]);
  wire [3:0] pc0_ba1 = alt_bank(pc0_ba0);
  wire [3:0] pc1_ba0 = bank_pair_to_ba0(pc_bank_pair[1]);
  wire [3:0] pc1_ba1 = alt_bank(pc1_ba0);

  assign open_req[0] = (pc_state[0] == PC_WAIT_OPEN);
  assign open_req[1] = (pc_state[1] == PC_WAIT_OPEN);
  assign close_req[0] = (pc_state[0] == PC_WAIT_PRE);
  assign close_req[1] = (pc_state[1] == PC_WAIT_PRE);

  wire [15:0] col_cmd0_n = pc0_wr_issue ? enc_wr(op_sid, 1'b0, col_cnt[0][0] ? pc0_ba1 : pc0_ba0, col_cnt[0][5:1]) : pc0_rd_issue ? enc_rd(op_sid, 1'b0, col_cnt[0][0] ? pc0_ba1 : pc0_ba0, col_cnt[0][5:1]) : COL_NOP;
  wire [15:0] col_cmd1_n = pc1_wr_issue ? enc_wr(op_sid, 1'b1, col_cnt[1][0] ? pc1_ba1 : pc1_ba0, col_cnt[1][5:1]) : pc1_rd_issue ? enc_rd(op_sid, 1'b1, col_cnt[1][0] ? pc1_ba1 : pc1_ba0, col_cnt[1][5:1]) : COL_NOP;

  wire [255:0] wrdata_pc0_p0 = {64'h0, pc_bram_din[0][127:64], 64'h0, pc_bram_din[0][63:0]};
  wire [255:0] wrdata_pc0_p1 = {64'h0, pc_bram_din[0][255:192], 64'h0, pc_bram_din[0][191:128]};
  wire [255:0] wrdata_pc1_slot1_p1 = {pc_bram_din[1][127:64], 64'h0, pc_bram_din[1][63:0], 64'h0};
  wire [255:0] wrdata_pc1_slot1_late_p0 = {pc_bram_din[1][255:192], 64'h0, pc_bram_din[1][191:128], 64'h0};

  wire [255:0] wrdata_now_p0 = wr_bram_rd_valid_d2[0] ? wrdata_pc0_p0 : 256'h0;
  wire [255:0] wrdata_now_p1 = (wr_bram_rd_valid_d2[0] ? wrdata_pc0_p1 : 256'h0) | (wr_bram_rd_valid_d2[1] ? wrdata_pc1_slot1_p1 : 256'h0);
  wire [255:0] wrdata_now_late_p0 = wr_bram_rd_valid_d2[1] ? wrdata_pc1_slot1_late_p0 : 256'h0;
  wire wrdata_valid_now = |wr_bram_rd_valid_d2;
  wire wrdata_late_valid_now = wr_bram_rd_valid_d2[1];

  logic [255:0] wrdata_pipe_p0[0:WRDATA_CAPTURE_DELAY_CYC-1];
  logic [255:0] wrdata_pipe_p1[0:WRDATA_CAPTURE_DELAY_CYC-1];
  logic [255:0] wrdata_late_pipe_p0[0:WRDATA_CAPTURE_DELAY_CYC-1];
  logic wrdata_valid_pipe[0:WRDATA_CAPTURE_DELAY_CYC-1];
  logic wrdata_late_valid_pipe[0:WRDATA_CAPTURE_DELAY_CYC-1];
  logic [255:0] wrdata_late_out_p0;
  logic wrdata_late_out_valid;
  always_ff @(posedge clk) begin
    if (!rstn) begin
      for (int pc_i = 0; pc_i < 2; pc_i++) begin
        pc_state[pc_i] <= PC_IDLE;
        pc_is_write[pc_i] <= 1'b0;
        pc_row[pc_i] <= 14'h0;
        pc_bank_pair[pc_i] <= 3'h0;
        bram_addr_r[pc_i] <= {BRAM_ADDR_WIDTH{1'b0}};
        bram_dout_r[pc_i] <= {DATA_WIDTH{1'b0}};
        bram_we_r[pc_i] <= 1'b0;
        bram_en_r[pc_i] <= 1'b0;
        pc_wr_bitmap[pc_i] <= {`COL_WIDTH{1'b0}};
        pc_ctrl_pending[pc_i] <= 1'b0;
        pc_ctrl_pending_data[pc_i] <= {AXIS_DATA_WIDTH{1'b0}};
        pc_ctrl_stage_valid[pc_i] <= 1'b0;
        pc_ctrl_stage_data[pc_i] <= {AXIS_DATA_WIDTH{1'b0}};
        col_cnt[pc_i] <= 7'h0;
        rd_cap_cnt[pc_i] <= 7'h0;
        pc_timer[pc_i] <= {PC_TIMER_WIDTH{1'b0}};
        bram_rd_hold_cnt[pc_i] <= {PC_TIMER_WIDTH{1'b0}};
      end
    end
    else begin
      if (!ready) begin
        pc_ctrl_stage_valid[0] <= 1'b0;
        pc_ctrl_stage_valid[1] <= 1'b0;
      end
      else begin
        if (pc_ctrl_stage_valid[0]) begin
          pc_ctrl_stage_valid[0] <= 1'b0;
        end
        else if (pc0_ctrl_stage_load) begin
          pc_ctrl_stage_valid[0] <= 1'b1;
          pc_ctrl_stage_data[0] <= pc0_ctrl.data;
        end

        if (pc_ctrl_stage_valid[1]) begin
          pc_ctrl_stage_valid[1] <= 1'b0;
        end
        else if (pc1_ctrl_stage_load) begin
          pc_ctrl_stage_valid[1] <= 1'b1;
          pc_ctrl_stage_data[1] <= pc1_ctrl.data;
        end
      end

      if (pc0_take_pending_ctrl) begin
        if (pc0_ctrl_cmd_recv) begin
          pc_ctrl_pending[0] <= 1'b1;
          pc_ctrl_pending_data[0] <= pc_ctrl_stage_data[0];
        end
        else begin
          pc_ctrl_pending[0] <= 1'b0;
          pc_ctrl_pending_data[0] <= {AXIS_DATA_WIDTH{1'b0}};
        end
      end
      else if (!pc_ctrl_pending[0] && pc0_ctrl_cmd_recv && !pc0_take_direct_ctrl) begin
        pc_ctrl_pending[0] <= 1'b1;
        pc_ctrl_pending_data[0] <= pc_ctrl_stage_data[0];
      end

      if (pc1_take_pending_ctrl) begin
        if (pc1_ctrl_cmd_recv) begin
          pc_ctrl_pending[1] <= 1'b1;
          pc_ctrl_pending_data[1] <= pc_ctrl_stage_data[1];
        end
        else begin
          pc_ctrl_pending[1] <= 1'b0;
          pc_ctrl_pending_data[1] <= {AXIS_DATA_WIDTH{1'b0}};
        end
      end
      else if (!pc_ctrl_pending[1] && pc1_ctrl_cmd_recv && !pc1_take_direct_ctrl) begin
        pc_ctrl_pending[1] <= 1'b1;
        pc_ctrl_pending_data[1] <= pc_ctrl_stage_data[1];
      end

      pc_wr_bitmap[0] <= pc0_wr_bitmap_next;
      pc_wr_bitmap[1] <= pc1_wr_bitmap_next;

      case (pc_state[0])
        PC_IDLE: begin
          bram_en_r[0] <= 1'b0;
          bram_we_r[0] <= 1'b0;
          col_cnt[0] <= 7'h0;
          rd_cap_cnt[0] <= 7'h0;
          pc_timer[0] <= {PC_TIMER_WIDTH{1'b0}};
          bram_rd_hold_cnt[0] <= {PC_TIMER_WIDTH{1'b0}};
          if (pc0_start_rd) begin
            pc_is_write[0] <= 1'b0;
            pc_row[0] <= pc0_start_ctrl_data[13:0];
            pc_bank_pair[0] <= pc0_start_ctrl_data[16:14];
            pc_wr_bitmap[0] <= pc0_wr_bitmap_next;
            pc_state[0] <= PC_WAIT_OPEN;
          end
          else if (pc0_start_wr) begin
            pc_is_write[0] <= 1'b1;
            pc_wr_bitmap[0] <= {`COL_WIDTH{1'b0}};
            if (WRITE_ADDR_FROM_CTRL != 0) begin
              pc_row[0] <= pc0_start_ctrl_data[13:0];
              pc_bank_pair[0] <= pc0_start_ctrl_data[16:14];
            end
            pc_state[0] <= PC_WAIT_OPEN;
          end
          else begin
            pc_state[0] <= PC_IDLE;
          end
        end
        PC_WAIT_OPEN: begin
          if (open_done[0]) begin
            col_cnt[0] <= 7'h0;
            rd_cap_cnt[0] <= 7'h0;
            pc_timer[0] <= {PC_TIMER_WIDTH{1'b0}};
            bram_rd_hold_cnt[0] <= {PC_TIMER_WIDTH{1'b0}};
            if (pc_is_write[0]) begin
              bram_en_r[0] <= 1'b0;
              bram_we_r[0] <= 1'b0;
              pc_state[0] <= PC_WR_BURST;
            end
            else begin
              bram_en_r[0] <= 1'b0;
              bram_we_r[0] <= 1'b0;
              pc_state[0] <= PC_RD_BURST;
            end
          end
          else begin
            bram_en_r[0] <= 1'b0;
            bram_we_r[0] <= 1'b0;
          end
        end
        PC_WR_BURST: begin
          bram_en_r[0] <= 1'b1;
          bram_we_r[0] <= 1'b0;
          bram_addr_r[0] <= col_cnt[0][BRAM_ADDR_WIDTH-1:0];
          col_cnt[0] <= col_cnt[0] + 7'h1;
          if (col_cnt[0] == BURST_BEATS_LAST_7) begin
            pc_timer[0] <= TWR_TIMER_LOAD;
            bram_rd_hold_cnt[0] <= BRAM_RD_HOLD_LOAD;
            pc_state[0] <= PC_WR_TWR;
          end
          else begin
            bram_rd_hold_cnt[0] <= {PC_TIMER_WIDTH{1'b0}};
            pc_state[0] <= PC_WR_BURST;
          end
        end
        PC_WR_TWR: begin
          bram_en_r[0] <= (bram_rd_hold_cnt[0] != {PC_TIMER_WIDTH{1'b0}});
          bram_we_r[0] <= 1'b0;
          if (bram_rd_hold_cnt[0] != {PC_TIMER_WIDTH{1'b0}}) begin
            bram_rd_hold_cnt[0] <= bram_rd_hold_cnt[0] - 1'b1;
          end
          if (pc_timer[0] == {PC_TIMER_WIDTH{1'b0}} && bram_rd_hold_cnt[0] == {PC_TIMER_WIDTH{1'b0}}) begin
            pc_timer[0] <= {PC_TIMER_WIDTH{1'b0}};
            pc_state[0] <= PC_WAIT_PRE;
          end
          else begin
            pc_timer[0] <= pc_timer[0] - 1'b1;
          end
        end
        PC_RD_BURST: begin
          if (rd_cap_cnt[0] < BURST_BEATS_7 && selected_rd_valid_pc0) begin
            bram_en_r[0] <= !pc0_rd_cap_skip;
            bram_we_r[0] <= !pc0_rd_cap_skip;
            bram_addr_r[0] <= rd_cap_cnt[0][BRAM_ADDR_WIDTH-1:0];
            bram_dout_r[0] <= rddata_pc0;
            rd_cap_cnt[0] <= rd_cap_cnt[0] + 7'h1;
          end
          else begin
            bram_en_r[0] <= 1'b0;
            bram_we_r[0] <= 1'b0;
          end
          col_cnt[0] <= col_cnt[0] + 7'h1;
          if (col_cnt[0] == BURST_BEATS_LAST_7) begin
            pc_timer[0] <= TRTP_TIMER_LOAD;
            pc_state[0] <= PC_RD_DRAIN;
          end
          else begin
            pc_state[0] <= PC_RD_BURST;
          end
        end
        PC_RD_DRAIN: begin
          if (rd_cap_cnt[0] < BURST_BEATS_7 && selected_rd_valid_pc0) begin
            bram_en_r[0] <= !pc0_rd_cap_skip;
            bram_we_r[0] <= !pc0_rd_cap_skip;
            bram_addr_r[0] <= rd_cap_cnt[0][BRAM_ADDR_WIDTH-1:0];
            bram_dout_r[0] <= rddata_pc0;
            rd_cap_cnt[0] <= rd_cap_cnt[0] + 7'h1;
            if (rd_cap_cnt[0] == BURST_BEATS_LAST_7) begin
              if (pc_timer[0] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[0] <= {PC_TIMER_WIDTH{1'b0}};
                pc_state[0] <= PC_WAIT_PRE;
              end
              else begin
                pc_timer[0] <= pc_timer[0] - 1'b1;
                pc_state[0] <= PC_RD_TRTP;
              end
            end
            else begin
              if (pc_timer[0] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[0] <= pc_timer[0];
              end
              else begin
                pc_timer[0] <= pc_timer[0] - 1'b1;
              end
              pc_state[0] <= PC_RD_DRAIN;
            end
          end
          else begin
            bram_en_r[0] <= 1'b0;
            bram_we_r[0] <= 1'b0;
            if (rd_cap_cnt[0] == BURST_BEATS_7) begin
              if (pc_timer[0] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[0] <= {PC_TIMER_WIDTH{1'b0}};
                pc_state[0] <= PC_WAIT_PRE;
              end
              else begin
                pc_timer[0] <= pc_timer[0] - 1'b1;
                pc_state[0] <= PC_RD_TRTP;
              end
            end
            else begin
              if (pc_timer[0] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[0] <= pc_timer[0];
              end
              else begin
                pc_timer[0] <= pc_timer[0] - 1'b1;
              end
              pc_state[0] <= PC_RD_DRAIN;
            end
          end
        end
        PC_RD_TRTP: begin
          bram_en_r[0] <= 1'b0;
          bram_we_r[0] <= 1'b0;
          if (pc_timer[0] == {PC_TIMER_WIDTH{1'b0}}) begin
            pc_timer[0] <= {PC_TIMER_WIDTH{1'b0}};
            pc_state[0] <= PC_WAIT_PRE;
          end
          else begin
            pc_timer[0] <= pc_timer[0] - 1'b1;
          end
        end
        PC_WAIT_PRE: begin
          bram_en_r[0] <= 1'b0;
          bram_we_r[0] <= 1'b0;
          pc_wr_bitmap[0] <= {`COL_WIDTH{1'b0}};
          bram_rd_hold_cnt[0] <= {PC_TIMER_WIDTH{1'b0}};
          if (close_done[0]) begin
            pc_state[0] <= PC_IDLE;
          end
        end
        default: begin
          bram_en_r[0] <= 1'b0;
          bram_we_r[0] <= 1'b0;
          pc_state[0] <= PC_IDLE;
        end
      endcase

      case (pc_state[1])
        PC_IDLE: begin
          bram_en_r[1] <= 1'b0;
          bram_we_r[1] <= 1'b0;
          col_cnt[1] <= 7'h0;
          rd_cap_cnt[1] <= 7'h0;
          pc_timer[1] <= {PC_TIMER_WIDTH{1'b0}};
          bram_rd_hold_cnt[1] <= {PC_TIMER_WIDTH{1'b0}};
          if (pc1_start_rd) begin
            pc_is_write[1] <= 1'b0;
            pc_row[1] <= pc1_start_ctrl_data[13:0];
            pc_bank_pair[1] <= pc1_start_ctrl_data[16:14];
            pc_wr_bitmap[1] <= pc1_wr_bitmap_next;
            pc_state[1] <= PC_WAIT_OPEN;
          end
          else if (pc1_start_wr) begin
            pc_is_write[1] <= 1'b1;
            pc_wr_bitmap[1] <= {`COL_WIDTH{1'b0}};
            if (WRITE_ADDR_FROM_CTRL != 0) begin
              pc_row[1] <= pc1_start_ctrl_data[13:0];
              pc_bank_pair[1] <= pc1_start_ctrl_data[16:14];
            end
            pc_state[1] <= PC_WAIT_OPEN;
          end
          else begin
            pc_state[1] <= PC_IDLE;
          end
        end
        PC_WAIT_OPEN: begin
          if (open_done[1]) begin
            col_cnt[1] <= 7'h0;
            rd_cap_cnt[1] <= 7'h0;
            pc_timer[1] <= {PC_TIMER_WIDTH{1'b0}};
            bram_rd_hold_cnt[1] <= {PC_TIMER_WIDTH{1'b0}};
            if (pc_is_write[1]) begin
              bram_en_r[1] <= 1'b0;
              bram_we_r[1] <= 1'b0;
              pc_state[1] <= PC_WR_BURST;
            end
            else begin
              bram_en_r[1] <= 1'b0;
              bram_we_r[1] <= 1'b0;
              pc_state[1] <= PC_RD_BURST;
            end
          end
          else begin
            bram_en_r[1] <= 1'b0;
            bram_we_r[1] <= 1'b0;
          end
        end
        PC_WR_BURST: begin
          bram_en_r[1] <= 1'b1;
          bram_we_r[1] <= 1'b0;
          bram_addr_r[1] <= col_cnt[1][BRAM_ADDR_WIDTH-1:0];
          col_cnt[1] <= col_cnt[1] + 7'h1;
          if (col_cnt[1] == BURST_BEATS_LAST_7) begin
            pc_timer[1] <= TWR_TIMER_LOAD;
            bram_rd_hold_cnt[1] <= BRAM_RD_HOLD_LOAD;
            pc_state[1] <= PC_WR_TWR;
          end
          else begin
            bram_rd_hold_cnt[1] <= {PC_TIMER_WIDTH{1'b0}};
            pc_state[1] <= PC_WR_BURST;
          end
        end
        PC_WR_TWR: begin
          bram_en_r[1] <= (bram_rd_hold_cnt[1] != {PC_TIMER_WIDTH{1'b0}});
          bram_we_r[1] <= 1'b0;
          if (bram_rd_hold_cnt[1] != {PC_TIMER_WIDTH{1'b0}}) begin
            bram_rd_hold_cnt[1] <= bram_rd_hold_cnt[1] - 1'b1;
          end
          if (pc_timer[1] == {PC_TIMER_WIDTH{1'b0}} && bram_rd_hold_cnt[1] == {PC_TIMER_WIDTH{1'b0}}) begin
            pc_timer[1] <= {PC_TIMER_WIDTH{1'b0}};
            pc_state[1] <= PC_WAIT_PRE;
          end
          else begin
            pc_timer[1] <= pc_timer[1] - 1'b1;
          end
        end
        PC_RD_BURST: begin
          if (rd_cap_cnt[1] < BURST_BEATS_7 && selected_rd_valid_pc1) begin
            bram_en_r[1] <= !pc1_rd_cap_skip;
            bram_we_r[1] <= !pc1_rd_cap_skip;
            bram_addr_r[1] <= rd_cap_cnt[1][BRAM_ADDR_WIDTH-1:0];
            bram_dout_r[1] <= rddata_pc1;
            rd_cap_cnt[1] <= rd_cap_cnt[1] + 7'h1;
          end
          else begin
            bram_en_r[1] <= 1'b0;
            bram_we_r[1] <= 1'b0;
          end
          col_cnt[1] <= col_cnt[1] + 7'h1;
          if (col_cnt[1] == BURST_BEATS_LAST_7) begin
            pc_timer[1] <= TRTP_TIMER_LOAD;
            pc_state[1] <= PC_RD_DRAIN;
          end
          else begin
            pc_state[1] <= PC_RD_BURST;
          end
        end
        PC_RD_DRAIN: begin
          if (rd_cap_cnt[1] < BURST_BEATS_7 && selected_rd_valid_pc1) begin
            bram_en_r[1] <= !pc1_rd_cap_skip;
            bram_we_r[1] <= !pc1_rd_cap_skip;
            bram_addr_r[1] <= rd_cap_cnt[1][BRAM_ADDR_WIDTH-1:0];
            bram_dout_r[1] <= rddata_pc1;
            rd_cap_cnt[1] <= rd_cap_cnt[1] + 7'h1;
            if (rd_cap_cnt[1] == BURST_BEATS_LAST_7) begin
              if (pc_timer[1] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[1] <= {PC_TIMER_WIDTH{1'b0}};
                pc_state[1] <= PC_WAIT_PRE;
              end
              else begin
                pc_timer[1] <= pc_timer[1] - 1'b1;
                pc_state[1] <= PC_RD_TRTP;
              end
            end
            else begin
              if (pc_timer[1] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[1] <= pc_timer[1];
              end
              else begin
                pc_timer[1] <= pc_timer[1] - 1'b1;
              end
              pc_state[1] <= PC_RD_DRAIN;
            end
          end
          else begin
            bram_en_r[1] <= 1'b0;
            bram_we_r[1] <= 1'b0;
            if (rd_cap_cnt[1] == BURST_BEATS_7) begin
              if (pc_timer[1] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[1] <= {PC_TIMER_WIDTH{1'b0}};
                pc_state[1] <= PC_WAIT_PRE;
              end
              else begin
                pc_timer[1] <= pc_timer[1] - 1'b1;
                pc_state[1] <= PC_RD_TRTP;
              end
            end
            else begin
              if (pc_timer[1] == {PC_TIMER_WIDTH{1'b0}}) begin
                pc_timer[1] <= pc_timer[1];
              end
              else begin
                pc_timer[1] <= pc_timer[1] - 1'b1;
              end
              pc_state[1] <= PC_RD_DRAIN;
            end
          end
        end
        PC_RD_TRTP: begin
          bram_en_r[1] <= 1'b0;
          bram_we_r[1] <= 1'b0;
          if (pc_timer[1] == {PC_TIMER_WIDTH{1'b0}}) begin
            pc_timer[1] <= {PC_TIMER_WIDTH{1'b0}};
            pc_state[1] <= PC_WAIT_PRE;
          end
          else begin
            pc_timer[1] <= pc_timer[1] - 1'b1;
          end
        end
        PC_WAIT_PRE: begin
          bram_en_r[1] <= 1'b0;
          bram_we_r[1] <= 1'b0;
          pc_wr_bitmap[1] <= {`COL_WIDTH{1'b0}};
          bram_rd_hold_cnt[1] <= {PC_TIMER_WIDTH{1'b0}};
          if (close_done[1]) begin
            pc_state[1] <= PC_IDLE;
          end
        end
        default: begin
          bram_en_r[1] <= 1'b0;
          bram_we_r[1] <= 1'b0;
          pc_state[1] <= PC_IDLE;
        end
      endcase
    end
  end

  // Refresh bitmap index = {pc, sid, ba}
  ref_state_t ref_state;
  logic [REF_GAP_TIMER_WIDTH-1:0] ref_gap_timer;
  logic [REF_RELOAD_TIMER_WIDTH-1:0] ref_reload_timer;
  logic [63:0] ref_pending;
  logic [5:0] ref_scan_idx;
  logic [63:0] ref_scan_oh;
  logic ref_req_valid;
  logic [5:0] ref_req_bank;
  logic [63:0] ref_req_oh;
  logic [5:0] ref_target_latched;
  logic ref_reload_wait;
  logic [63:0] ref_bank_busy;  // tRFCSB self-block, one bit per {pc,sid,ba}
  logic [63:0] r_ref_blocked_banks;
  logic [31:0] open_bank_mask[0:1];
  logic [1:0] pc_row_open;
  logic [REF_BUSY_PIPE_CYC-1:0] ref_busy_valid;
  logic [5:0] ref_busy_bank_pipe[0:REF_BUSY_PIPE_CYC-1];
  wire ref_req;
  wire ref_grant;
  wire ref_fill_fire;
  wire ref_set_done;
  wire [31:0] busy_banks_pc0;
  wire [31:0] busy_banks_pc1;
  wire [31:0] pending_open_banks_pc0;
  wire [31:0] pending_open_banks_pc1;
  wire [63:0] ref_pending_after_clear;
  wire [63:0] ref_pending_after_fill;

  assign busy_banks_pc0 = open_bank_mask[0];
  assign busy_banks_pc1 = open_bank_mask[1];
  // Exclude bank pairs waiting to open
  assign pending_open_banks_pc0 = open_req[0] ? ((32'h1 << bank_id(op_sid, pc0_ba0)) | (32'h1 << bank_id(op_sid, pc0_ba1))) : 32'h0;
  assign pending_open_banks_pc1 = open_req[1] ? ((32'h1 << bank_id(op_sid, pc1_ba0)) | (32'h1 << bank_id(op_sid, pc1_ba1))) : 32'h0;
  wire [63:0] ref_blocked_banks = {busy_banks_pc1 | pending_open_banks_pc1, busy_banks_pc0 | pending_open_banks_pc0} | ref_bank_busy;
  // Register the blocked-bank mask before scanning
  wire [63:0] ref_scan_safe_mask = ref_scan_oh & ref_pending & ~r_ref_blocked_banks;
  wire ref_scan_safe = |ref_scan_safe_mask;
  wire [63:0] ref_req_safe_mask = ref_req_oh & ref_pending & ~r_ref_blocked_banks;
  wire ref_req_safe = |ref_req_safe_mask;
  always_ff @(posedge clk) begin
    if (!rstn) r_ref_blocked_banks <= 64'h0;
    else r_ref_blocked_banks <= ref_blocked_banks;
  end
  assign ref_req = (ref_state == RF_SWEEP) && (ref_gap_timer == {REF_GAP_TIMER_WIDTH{1'b0}}) && ref_req_valid && ref_req_safe;
  wire ref_grant_any = ref_grant;
  wire [63:0] ref_grant_mask = ref_grant ? (64'h1 << ref_target_latched) : 64'h0;
  wire [63:0] ref_pending_after_grant = ref_pending & ~ref_grant_mask;
  wire [63:0] ref_exit_mask = ref_busy_valid[REF_BUSY_LAST_TAP] ? (64'h1 << ref_busy_bank_pipe[REF_BUSY_LAST_TAP]) : 64'h0;
  assign ref_pending_after_clear = ((ref_state == RF_SWEEP) && ref_grant_any) ? ref_pending_after_grant : ref_pending;
  assign ref_set_done = (ref_state == RF_SWEEP) && (ref_pending_after_clear == 64'h0);
  assign ref_fill_fire = (ref_state == RF_IDLE) && (ref_pending == 64'h0) && (!ref_reload_wait || (ref_reload_timer == {REF_RELOAD_TIMER_WIDTH{1'b0}}));
  assign ref_pending_after_fill = ref_fill_fire ? 64'hffff_ffff_ffff_ffff : ref_pending_after_clear;

  always_ff @(posedge clk) begin
    if (!rstn) begin
      ref_state <= RF_IDLE;
      ref_gap_timer <= {REF_GAP_TIMER_WIDTH{1'b0}};
      ref_reload_timer <= {REF_RELOAD_TIMER_WIDTH{1'b0}};
      ref_pending <= 64'h0;
      ref_scan_idx <= 6'h0;
      ref_scan_oh <= 64'h1;
      ref_req_valid <= 1'b0;
      ref_req_bank <= 6'h0;
      ref_req_oh <= 64'h0;
      ref_reload_wait <= 1'b0;
      ref_bank_busy <= 64'h0;
      ref_busy_valid <= {REF_BUSY_PIPE_CYC{1'b0}};
      for (int ref_pipe_i = 0; ref_pipe_i < REF_BUSY_PIPE_CYC; ref_pipe_i++) begin
        ref_busy_bank_pipe[ref_pipe_i] <= 6'h0;
      end
    end
    else begin
      if (ready) begin
        ref_bank_busy <= (ref_bank_busy & ~ref_exit_mask) | ref_grant_mask;
        if (ref_gap_timer != {REF_GAP_TIMER_WIDTH{1'b0}}) begin
          ref_gap_timer <= ref_gap_timer - 1'b1;
        end
        if (ref_reload_wait && (ref_reload_timer != {REF_RELOAD_TIMER_WIDTH{1'b0}})) begin
          ref_reload_timer <= ref_reload_timer - 1'b1;
        end
        ref_busy_valid[0] <= ref_grant;
        ref_busy_bank_pipe[0] <= ref_target_latched;
        for (int ref_pipe_i = 1; ref_pipe_i < REF_BUSY_PIPE_CYC; ref_pipe_i++) begin
          ref_busy_valid[ref_pipe_i] <= ref_busy_valid[ref_pipe_i-1];
          ref_busy_bank_pipe[ref_pipe_i] <= ref_busy_bank_pipe[ref_pipe_i-1];
        end

        case (ref_state)
          RF_IDLE: begin
            ref_req_valid <= 1'b0;
          end
          RF_SWEEP: begin
            if (ref_grant_any) begin
              ref_req_valid <= 1'b0;
              ref_req_oh <= 64'h0;
              ref_scan_idx <= ref_target_latched + 6'h1;
              ref_scan_oh <= {ref_grant_mask[62:0], ref_grant_mask[63]};
              if (ref_pending_after_grant == 64'h0) begin
                ref_gap_timer <= {REF_GAP_TIMER_WIDTH{1'b0}};
              end
              else begin
                ref_gap_timer <= REF_NEXT_TIMER_LOAD;
              end
            end
            else if (ref_pending == 64'h0) begin
              ref_req_valid <= 1'b0;
              ref_req_oh <= 64'h0;
              ref_gap_timer <= {REF_GAP_TIMER_WIDTH{1'b0}};
            end
            else if (ref_req_valid) begin
              if (!ref_req_safe) begin
                ref_req_valid <= 1'b0;
                ref_scan_idx <= ref_req_bank + 6'h1;
                ref_scan_oh <= {ref_req_oh[62:0], ref_req_oh[63]};
                ref_req_oh <= 64'h0;
              end
            end
            else if (ref_gap_timer == {REF_GAP_TIMER_WIDTH{1'b0}}) begin
              if (ref_scan_safe) begin
                ref_req_valid <= 1'b1;
                ref_req_bank <= ref_scan_idx;
                ref_req_oh <= ref_scan_oh;
              end
              else begin
                ref_scan_idx <= ref_scan_idx + 6'h1;
                ref_scan_oh <= {ref_scan_oh[62:0], ref_scan_oh[63]};
              end
            end
          end
          default: begin
            ref_req_valid <= 1'b0;
          end
        endcase

        ref_pending <= ref_pending_after_fill;

        if (ref_fill_fire) begin
          ref_reload_wait <= 1'b0;
          ref_reload_timer <= {REF_RELOAD_TIMER_WIDTH{1'b0}};
          ref_scan_idx <= 6'h0;
          ref_scan_oh <= 64'h1;
          ref_req_valid <= 1'b0;
          ref_req_oh <= 64'h0;
        end
        else if (ref_set_done && !ref_reload_wait) begin
          ref_reload_wait <= 1'b1;
          ref_reload_timer <= REF_RELOAD_TIMER_LOAD;
        end

        if (ref_fill_fire) begin
          ref_state <= RF_SWEEP;
        end
        else if (ref_set_done) begin
          ref_state <= RF_IDLE;
        end
        else if ((ref_state != RF_IDLE) && (ref_state != RF_SWEEP)) begin
          ref_state <= RF_IDLE;
        end
      end
      else begin
        ref_state <= RF_IDLE;
        ref_gap_timer <= {REF_GAP_TIMER_WIDTH{1'b0}};
        ref_reload_timer <= {REF_RELOAD_TIMER_WIDTH{1'b0}};
        ref_pending <= 64'h0;
        ref_scan_idx <= 6'h0;
        ref_scan_oh <= 64'h1;
        ref_req_valid <= 1'b0;
        ref_req_bank <= 6'h0;
        ref_req_oh <= 64'h0;
        ref_reload_wait <= 1'b0;
        ref_bank_busy <= 64'h0;
        ref_busy_valid <= {REF_BUSY_PIPE_CYC{1'b0}};
        for (int ref_pipe_i = 0; ref_pipe_i < REF_BUSY_PIPE_CYC; ref_pipe_i++) begin
          ref_busy_bank_pipe[ref_pipe_i] <= 6'h0;
        end
      end
    end
  end

  // Row command arbitration
  row_state_t row_state;
  logic [ROW_TIMER_WIDTH-1:0] row_timer;
  logic row_pc;
  logic row_is_write;
  logic [1:0] open_done_r;
  logic [1:0] close_done_r;
  logic ref_grant_r;
  // REFSB-to-ACT gap
  logic [REF_GAP_TIMER_WIDTH-1:0] row_ref_gap;
  logic row_req_valid;
  row_req_kind_t row_req_kind;
  logic row_req_pc;
  logic row_req_is_write;
  logic [5:0] row_req_ref_target;

  assign open_done = open_done_r;
  assign close_done = close_done_r;
  assign ref_grant = ref_grant_r;
  wire pc0_open_bank_ready = !ref_bank_busy[{1'b0, bank_id(op_sid, pc0_ba0)}] && !ref_bank_busy[{1'b0, bank_id(op_sid, pc0_ba1)}];
  wire pc1_open_bank_ready = !ref_bank_busy[{1'b1, bank_id(op_sid, pc1_ba0)}] && !ref_bank_busy[{1'b1, bank_id(op_sid, pc1_ba1)}];
  wire [3:0] row_ba0 = row_pc ? pc1_ba0 : pc0_ba0;
  wire [3:0] row_ba1 = row_pc ? pc1_ba1 : pc0_ba1;
  wire [31:0] opened_bank_bits = (32'h1 << bank_id(op_sid, row_ba0)) | (32'h1 << bank_id(op_sid, row_ba1));
  wire row_req_next_close0 = close_req[0] && pc_row_open[0];
  wire row_req_next_close1 = close_req[1] && pc_row_open[1];
  wire row_req_next_open0 = open_req[0] && !pc_row_open[0] && pc0_open_bank_ready && (row_ref_gap == {REF_GAP_TIMER_WIDTH{1'b0}});
  wire row_req_next_open1 = open_req[1] && !pc_row_open[1] && pc1_open_bank_ready && (row_ref_gap == {REF_GAP_TIMER_WIDTH{1'b0}});
  // After the gap, opens take priority over refresh
  wire row_req_next_ref = ref_req && !ref_grant_r && (row_ref_gap == {REF_GAP_TIMER_WIDTH{1'b0}});
  wire row_req_next_valid = row_req_next_close0 || row_req_next_close1 || row_req_next_open0 || row_req_next_open1 || row_req_next_ref;
  row_req_kind_t row_req_next_kind;
  assign row_req_next_kind = (row_req_next_close0 || row_req_next_close1) ? ROW_REQ_CLOSE : (row_req_next_open0 || row_req_next_open1) ? ROW_REQ_OPEN : row_req_next_ref ? ROW_REQ_REF : ROW_REQ_NONE;
  wire row_req_next_pc = row_req_next_close0 ? 1'b0 : row_req_next_close1 ? 1'b1 : row_req_next_open0 ? 1'b0 : row_req_next_open1 ? 1'b1 : row_req_next_ref ? ref_req_bank[5] : 1'b0;
  wire row_req_next_is_write = row_req_next_open0 ? pc_is_write[0] : row_req_next_open1 ? pc_is_write[1] : 1'b0;
  wire [5:0] row_req_next_ref_target = row_req_next_ref ? ref_req_bank : 6'h0;
  wire [11:0] row_cmd0_n = (row_state == ROW_OPEN_ACT0) ? enc_act_row0(op_sid, row_pc, row_ba0, pc_row[row_pc]) : (row_state == ROW_OPEN_ACT1) ? enc_act_row0(op_sid, row_pc, row_ba1, pc_row[row_pc]) : (row_state == ROW_PRE0 && row_pc == 1'b0) ? enc_pre(op_sid, 1'b0, row_ba0) : (row_state == ROW_PRE1 && row_pc == 1'b0) ? enc_pre(op_sid, 1'b0, row_ba1) : (row_state == ROW_REF && row_pc == 1'b0) ? enc_refsb(ref_target_latched[4], 1'b0, ref_target_latched[3:0]) : ROW_NOP;
  wire [11:0] row_cmd1_n = (row_state == ROW_OPEN_ACT0) ? enc_act_row1(pc_row[row_pc]) : (row_state == ROW_OPEN_ACT1) ? enc_act_row1(pc_row[row_pc]) : (row_state == ROW_PRE0 && row_pc == 1'b1) ? enc_pre(op_sid, 1'b1, row_ba0) : (row_state == ROW_PRE1 && row_pc == 1'b1) ? enc_pre(op_sid, 1'b1, row_ba1) : (row_state == ROW_REF && row_pc == 1'b1) ? enc_refsb(ref_target_latched[4], 1'b1, ref_target_latched[3:0]) : ROW_NOP;

  always_ff @(posedge clk) begin
    if (!rstn) begin
      row_state <= ROW_IDLE;
      row_timer <= {ROW_TIMER_WIDTH{1'b0}};
      row_pc <= 1'b0;
      row_is_write <= 1'b0;
      ref_target_latched <= 6'h0;
      open_bank_mask[0] <= 32'h0;
      open_bank_mask[1] <= 32'h0;
      pc_row_open <= 2'b00;
      open_done_r <= 2'b00;
      close_done_r <= 2'b00;
      ref_grant_r <= 1'b0;
      row_ref_gap <= {REF_GAP_TIMER_WIDTH{1'b0}};
      row_req_valid <= 1'b0;
      row_req_kind <= ROW_REQ_NONE;
      row_req_pc <= 1'b0;
      row_req_is_write <= 1'b0;
      row_req_ref_target <= 6'h0;
    end
    else begin
      if (row_state != ROW_IDLE) begin
        row_req_valid <= 1'b0;
      end
      if (row_ref_gap != {REF_GAP_TIMER_WIDTH{1'b0}}) begin
        row_ref_gap <= row_ref_gap - 1'b1;
      end
      case (row_state)
        ROW_IDLE: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          if (row_req_valid) begin
            row_pc <= row_req_pc;
            row_timer <= {ROW_TIMER_WIDTH{1'b0}};
            row_req_valid <= 1'b0;
            row_req_kind <= ROW_REQ_NONE;
            case (row_req_kind)
              ROW_REQ_CLOSE: begin
                row_state <= ROW_PRE0;
              end
              ROW_REQ_OPEN: begin
                row_is_write <= row_req_is_write;
                row_state <= ROW_OPEN_ACT0;
              end
              ROW_REQ_REF: begin
                ref_target_latched <= row_req_ref_target;
                row_state <= ROW_REF;
              end
              default: begin
                row_state <= ROW_IDLE;
              end
            endcase
          end
          else begin
            row_req_valid <= row_req_next_valid;
            row_req_kind <= row_req_next_kind;
            row_req_pc <= row_req_next_pc;
            row_req_is_write <= row_req_next_is_write;
            row_req_ref_target <= row_req_next_ref_target;
            row_state <= ROW_IDLE;
          end
        end
        ROW_OPEN_ACT0: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          row_timer <= TRRD_TIMER_LOAD;
          row_state <= ROW_OPEN_TRRD;
        end
        ROW_OPEN_TRRD: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          if (row_timer == {ROW_TIMER_WIDTH{1'b0}}) begin
            row_timer <= {ROW_TIMER_WIDTH{1'b0}};
            row_state <= ROW_OPEN_ACT1;
          end
          else begin
            row_timer <= row_timer - 1'b1;
          end
        end
        ROW_OPEN_ACT1: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          if (row_is_write) begin
            row_timer <= TRCDWR_TIMER_LOAD;
          end
          else begin
            row_timer <= TRCDRD_TIMER_LOAD;
          end
          row_state <= ROW_OPEN_TRCD;
        end
        ROW_OPEN_TRCD: begin
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          if (row_timer == {ROW_TIMER_WIDTH{1'b0}}) begin
            if (row_pc == 1'b0) begin
              open_bank_mask[0] <= open_bank_mask[0] | opened_bank_bits;
              pc_row_open[0] <= 1'b1;
            end
            else begin
              open_bank_mask[1] <= open_bank_mask[1] | opened_bank_bits;
              pc_row_open[1] <= 1'b1;
            end
            open_done_r <= row_pc ? 2'b10 : 2'b01;
            row_timer <= {ROW_TIMER_WIDTH{1'b0}};
            row_state <= ROW_IDLE;
          end
          else begin
            open_done_r <= 2'b00;
            row_timer <= row_timer - 1'b1;
          end
        end
        ROW_PRE0: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          row_state <= ROW_PRE1;
        end
        ROW_PRE1: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          row_timer <= TRP_TIMER_LOAD;
          row_state <= ROW_TRP;
        end
        ROW_TRP: begin
          open_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          if (row_timer == {ROW_TIMER_WIDTH{1'b0}}) begin
            if (row_pc == 1'b0) begin
              open_bank_mask[0] <= 32'h0;
              pc_row_open[0] <= 1'b0;
            end
            else begin
              open_bank_mask[1] <= 32'h0;
              pc_row_open[1] <= 1'b0;
            end
            close_done_r <= row_pc ? 2'b10 : 2'b01;
            row_timer <= {ROW_TIMER_WIDTH{1'b0}};
            row_state <= ROW_IDLE;
          end
          else begin
            close_done_r <= 2'b00;
            row_timer <= row_timer - 1'b1;
          end
        end
        ROW_REF: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b1;
          row_ref_gap <= TRREFD_TIMER_LOAD;
          row_state <= ROW_IDLE;
        end
        default: begin
          open_done_r <= 2'b00;
          close_done_r <= 2'b00;
          ref_grant_r <= 1'b0;
          row_state <= ROW_IDLE;
        end
      endcase
    end
  end

  // DFI output registers
  always_ff @(posedge clk) begin
    if (!rstn) begin
      hbm.dfi_aw_row_p0 <= 12'hfff;
      hbm.dfi_aw_row_p1 <= 12'hfff;
      hbm.dfi_aw_col_p0 <= 16'hffff;
      hbm.dfi_aw_col_p1 <= 16'hffff;
      hbm.dfi_dw_wrdata_p0 <= 256'h0;
      hbm.dfi_dw_wrdata_p1 <= 256'h0;
      wr_bram_rd_valid_d0 <= 2'b00;
      wr_bram_rd_valid_d1 <= 2'b00;
      wr_bram_rd_valid_d2 <= 2'b00;
      wrdata_late_out_p0 <= 256'h0;
      wrdata_late_out_valid <= 1'b0;
      for (int wd_i = 0; wd_i < WRDATA_CAPTURE_DELAY_CYC; wd_i++) begin
        wrdata_pipe_p0[wd_i] <= 256'h0;
        wrdata_pipe_p1[wd_i] <= 256'h0;
        wrdata_late_pipe_p0[wd_i] <= 256'h0;
        wrdata_valid_pipe[wd_i] <= 1'b0;
        wrdata_late_valid_pipe[wd_i] <= 1'b0;
      end
    end
    else begin
      wr_bram_rd_valid_d0 <= {pc1_wr_issue, pc0_wr_issue};
      wr_bram_rd_valid_d1 <= wr_bram_rd_valid_d0;
      wr_bram_rd_valid_d2 <= wr_bram_rd_valid_d1;
      wrdata_pipe_p0[0] <= wrdata_now_p0;
      wrdata_pipe_p1[0] <= wrdata_now_p1;
      wrdata_late_pipe_p0[0] <= wrdata_now_late_p0;
      wrdata_valid_pipe[0] <= wrdata_valid_now;
      wrdata_late_valid_pipe[0] <= wrdata_late_valid_now;
      for (int wd_i = 1; wd_i < WRDATA_CAPTURE_DELAY_CYC; wd_i++) begin
        wrdata_pipe_p0[wd_i] <= wrdata_pipe_p0[wd_i-1];
        wrdata_pipe_p1[wd_i] <= wrdata_pipe_p1[wd_i-1];
        wrdata_late_pipe_p0[wd_i] <= wrdata_late_pipe_p0[wd_i-1];
        wrdata_valid_pipe[wd_i] <= wrdata_valid_pipe[wd_i-1];
        wrdata_late_valid_pipe[wd_i] <= wrdata_late_valid_pipe[wd_i-1];
      end
      wrdata_late_out_p0 <= wrdata_late_pipe_p0[WRDATA_CAPTURE_LAST_TAP];
      wrdata_late_out_valid <= wrdata_late_valid_pipe[WRDATA_CAPTURE_LAST_TAP];

      if (wrdata_valid_pipe[WRDATA_CAPTURE_LAST_TAP] && wrdata_late_out_valid) begin
        hbm.dfi_dw_wrdata_p0 <= wrdata_pipe_p0[WRDATA_CAPTURE_LAST_TAP] | wrdata_late_out_p0;
        hbm.dfi_dw_wrdata_p1 <= wrdata_pipe_p1[WRDATA_CAPTURE_LAST_TAP];
      end
      else if (wrdata_valid_pipe[WRDATA_CAPTURE_LAST_TAP]) begin
        hbm.dfi_dw_wrdata_p0 <= wrdata_pipe_p0[WRDATA_CAPTURE_LAST_TAP];
        hbm.dfi_dw_wrdata_p1 <= wrdata_pipe_p1[WRDATA_CAPTURE_LAST_TAP];
      end
      else if (wrdata_late_out_valid) begin
        hbm.dfi_dw_wrdata_p0 <= wrdata_late_out_p0;
        hbm.dfi_dw_wrdata_p1 <= 256'h0;
      end
      else begin
        hbm.dfi_dw_wrdata_p0 <= 256'h0;
        hbm.dfi_dw_wrdata_p1 <= 256'h0;
      end

      if (init_state == INIT_IDLE) begin
        hbm.dfi_aw_row_p0 <= 12'hfff;
        hbm.dfi_aw_row_p1 <= 12'hfff;
        hbm.dfi_aw_col_p0 <= 16'hffff;
        hbm.dfi_aw_col_p1 <= 16'hffff;
      end
      else if (init_state == INIT_MRS) begin
        hbm.dfi_aw_row_p0 <= 12'hfff;
        hbm.dfi_aw_row_p1 <= 12'hfff;
        case (mrs_reg_cnt)
          8'h00: begin
            hbm.dfi_aw_col_p0 <= {1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, 1'b0, MR0_addr, 1'b0, 3'b000};
            hbm.dfi_aw_col_p1 <= 16'hffff;
          end
          8'h10: begin
            hbm.dfi_aw_col_p0 <= 16'hffff;
            hbm.dfi_aw_col_p1 <= {2'b10, 3'b100, 1'b0, 2'b00, MR1_addr, 1'b0, 3'b000};
          end
          8'h20: begin
            hbm.dfi_aw_col_p0 <= {4'b0010, 1'b1, PAR, 2'b11, MR2_addr, 1'b1, 3'b000};
            hbm.dfi_aw_col_p1 <= 16'hffff;
          end
          8'h30: begin
            hbm.dfi_aw_col_p0 <= 16'hffff;
            hbm.dfi_aw_col_p1 <= {1'b1, 4'b1000, 1'b0, 2'b01, MR3_addr, 1'b1, 3'b000};
          end
          8'h40: begin
            hbm.dfi_aw_col_p0 <= {1'b0, 1'b0, 1'b0, 2'b00, PAR, 2'b00, MR4_addr, 1'b0, 3'b000};
            hbm.dfi_aw_col_p1 <= 16'hffff;
          end
          8'h50: begin
            hbm.dfi_aw_col_p0 <= 16'hffff;
            hbm.dfi_aw_col_p1 <= {1'b0, 2'b00, 2'b00, 1'b0, 2'b00, MR5_addr, 1'b0, 3'b000};
          end
          8'h60: begin
            hbm.dfi_aw_col_p0 <= {1'b1, 3'b100, 1'b0, 1'b0, 2'b00, MR6_addr, 1'b0, 3'b000};
            hbm.dfi_aw_col_p1 <= 16'hffff;
          end
          8'h70: begin
            hbm.dfi_aw_col_p0 <= 16'hffff;
            hbm.dfi_aw_col_p1 <= {1'b0, 3'b000, 1'b0, 1'b0, 1'b1, 1'b0, MR7_addr, 1'b0, 3'b000};
          end
          8'h80: begin
            hbm.dfi_aw_col_p0 <= {4'b0000, 1'b0, 1'b0, 2'b00, MR15_addr, 1'b0, 3'b000};
            hbm.dfi_aw_col_p1 <= 16'hffff;
          end
          default: begin
            hbm.dfi_aw_col_p0 <= 16'hffff;
            hbm.dfi_aw_col_p1 <= 16'hffff;
          end
        endcase
      end
      else begin
        hbm.dfi_aw_row_p0 <= row_cmd0_n;
        hbm.dfi_aw_row_p1 <= row_cmd1_n;
        hbm.dfi_aw_col_p0 <= col_cmd0_n;
        hbm.dfi_aw_col_p1 <= col_cmd1_n;
      end
    end
  end

endmodule
