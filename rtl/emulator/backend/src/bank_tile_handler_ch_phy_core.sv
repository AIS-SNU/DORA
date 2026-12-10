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
    parameter TRREFD_RR_DFI_CYC = 4,  // Minimum REFsb-to-REFsb spacing
    parameter TRREFD_RA_DFI_CYC = 4,  // REFSB to ACT
    parameter REFSB_INTERVAL_DFI_CYC = 10,  // Background sweep spacing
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

  function automatic logic [31:0] bank_pair_mask(input logic sid, input logic [3:0] ba0, ba1);
    return (32'h1 << bank_id(sid, ba0)) | (32'h1 << bank_id(sid, ba1));
  endfunction

  function automatic logic [3:0] alt_bank(input logic [3:0] ba);
    alt_bank = ba ^ 4'h4;
  endfunction

  function automatic logic [3:0] bank_pair_to_ba0(input logic [2:0] pair);
    bank_pair_to_ba0 = {pair[2], 1'b0, pair[1:0]};
  endfunction

  function automatic logic ctrl_targets_pair(input logic [AXIS_DATA_WIDTH-1:0] cmd, input logic [2:0] saved_pair, target_pair);
    logic [2:0] pair_id;
    pair_id = (cmd[AXIS_DATA_WIDTH-1] || WRITE_ADDR_FROM_CTRL != 0) ? cmd[16:14] : saved_pair;
    return (|cmd[AXIS_DATA_WIDTH-1 -: 2]) && (pair_id == target_pair);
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
  // Issue paths cover 2 tRRD cycles, 3 tRCD cycles and 3 from the second ACT to a peer ACT
  localparam integer MIN_OPEN_WAIT = (TRRD_DFI_CYC > 3) ? (TRRD_DFI_CYC - 3) : 0;
  localparam [ROW_TIMER_WIDTH-1:0] TRRD_TIMER_LOAD = ROW_TIMER_WIDTH'((TRRD_DFI_CYC > 2) ? (TRRD_DFI_CYC - 2) : 0);
  localparam [ROW_TIMER_WIDTH-1:0] TRCDWR_TIMER_LOAD = ROW_TIMER_WIDTH'((TRCDWR_DFI_CYC > MIN_OPEN_WAIT + 3) ? TRCDWR_DFI_CYC - 3 : MIN_OPEN_WAIT);
  localparam [ROW_TIMER_WIDTH-1:0] TRCDRD_TIMER_LOAD = ROW_TIMER_WIDTH'((TRCDRD_DFI_CYC > MIN_OPEN_WAIT + 3) ? TRCDRD_DFI_CYC - 3 : MIN_OPEN_WAIT);
  localparam [ROW_TIMER_WIDTH-1:0] TRP_TIMER_LOAD = (TRP_DFI_CYC > 1) ? (TRP_DFI_CYC - 1) : 0;

  localparam integer REFSB_INTERVAL_EFFECTIVE_DFI_CYC = (REFSB_INTERVAL_DFI_CYC > TRREFD_RR_DFI_CYC) ? REFSB_INTERVAL_DFI_CYC : TRREFD_RR_DFI_CYC;
  localparam integer TRREFD_MAX_DFI_CYC = (REFSB_INTERVAL_EFFECTIVE_DFI_CYC > TRREFD_RA_DFI_CYC) ? REFSB_INTERVAL_EFFECTIVE_DFI_CYC : TRREFD_RA_DFI_CYC;
  localparam integer REF_GAP_TIMER_WIDTH = (TRREFD_MAX_DFI_CYC < 2) ? 1 : $clog2(TRREFD_MAX_DFI_CYC + 1);
  /* verilator lint_off WIDTHTRUNC */
  localparam [REF_GAP_TIMER_WIDTH-1:0] TRREFD_TIMER_LOAD = (TRREFD_RA_DFI_CYC > 2) ? (TRREFD_RA_DFI_CYC - 2) : 0;
  // The registered grant, bank scan, row arbitration and DFI output already take five cycles.
  localparam [REF_GAP_TIMER_WIDTH-1:0] REF_NEXT_TIMER_LOAD = (REFSB_INTERVAL_EFFECTIVE_DFI_CYC > 5) ? (REFSB_INTERVAL_EFFECTIVE_DFI_CYC - 5) : 0;

  localparam integer REF_RELOAD_GAP_DFI_CYC = TRFCSB_DFI_CYC + REF_RELOAD_EXTRA_DFI_CYC;
  localparam integer REF_RELOAD_TIMER_WIDTH = (REF_RELOAD_GAP_DFI_CYC < 2) ? 1 : $clog2(REF_RELOAD_GAP_DFI_CYC + 1);
  localparam [REF_RELOAD_TIMER_WIDTH-1:0] REF_RELOAD_TIMER_LOAD = (REF_RELOAD_GAP_DFI_CYC > 1) ? (REF_RELOAD_GAP_DFI_CYC - 1) : 0;
  /* verilator lint_on WIDTHTRUNC */

  wire op_sid;

  assign op_sid = OP_SID[0];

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
  always_comb begin
    init_state_t after_mrs;
    after_mrs = mrs_lat_done ? INIT_READY : INIT_MRS;
    init_state_n = (init_state == INIT_READY) ? INIT_READY : INIT_IDLE;
    init_state_n = (init_state == INIT_MRS) ? after_mrs : init_state_n;
    init_state_n = (init_state == INIT_IDLE) ? INIT_MRS : init_state_n;
    init_state_n = init_rst_b ? init_state_n : INIT_IDLE;
  end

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

  wire pc0_ctrl_rd_flag;
  wire pc0_ctrl_wr_flag;
  wire pc1_ctrl_rd_flag;
  wire pc1_ctrl_wr_flag;

  assign pc0_ctrl_rd_flag = pc_ctrl_stage_data[0][AXIS_DATA_WIDTH-1];
  assign pc0_ctrl_wr_flag = pc_ctrl_stage_data[0][AXIS_DATA_WIDTH-2];
  assign pc1_ctrl_rd_flag = pc_ctrl_stage_data[1][AXIS_DATA_WIDTH-1];
  assign pc1_ctrl_wr_flag = pc_ctrl_stage_data[1][AXIS_DATA_WIDTH-2];

  assign pc0_ctrl.ready = ready && !pc_ctrl_stage_valid[0];
  assign pc1_ctrl.ready = ready && !pc_ctrl_stage_valid[1];

  wire pc0_ctrl_stage_load;
  wire pc1_ctrl_stage_load;
  wire pc0_ctrl_recv;
  wire pc1_ctrl_recv;
  wire pc0_ctrl_cmd_recv;
  wire pc1_ctrl_cmd_recv;
  wire pc0_take_pending_ctrl;
  wire pc1_take_pending_ctrl;
  wire pc0_take_direct_ctrl;
  wire pc1_take_direct_ctrl;
  wire pc0_start_ctrl;
  wire pc1_start_ctrl;
  wire [AXIS_DATA_WIDTH-1:0] pc0_start_ctrl_data;
  wire [AXIS_DATA_WIDTH-1:0] pc1_start_ctrl_data;
  wire pc0_start_rd;
  wire pc0_start_wr;
  wire pc1_start_rd;
  wire pc1_start_wr;
  wire pc0_bitmap_recv;
  wire pc1_bitmap_recv;
  wire [`COL_WIDTH-1:0] pc0_wr_bitmap_next;
  wire [`COL_WIDTH-1:0] pc1_wr_bitmap_next;
  wire pc0_rd_cap_skip;
  wire pc1_rd_cap_skip;

  assign pc0_ctrl_stage_load = pc0_ctrl.valid && pc0_ctrl.ready;
  assign pc1_ctrl_stage_load = pc1_ctrl.valid && pc1_ctrl.ready;
  assign pc0_ctrl_recv = ready && pc_ctrl_stage_valid[0];
  assign pc1_ctrl_recv = ready && pc_ctrl_stage_valid[1];
  assign pc0_ctrl_cmd_recv = pc0_ctrl_recv && (pc0_ctrl_rd_flag || pc0_ctrl_wr_flag);
  assign pc1_ctrl_cmd_recv = pc1_ctrl_recv && (pc1_ctrl_rd_flag || pc1_ctrl_wr_flag);
  assign pc0_take_pending_ctrl = (pc_state[0] == PC_IDLE) && pc_ctrl_pending[0];
  assign pc1_take_pending_ctrl = (pc_state[1] == PC_IDLE) && pc_ctrl_pending[1];
  assign pc0_take_direct_ctrl = (pc_state[0] == PC_IDLE) && !pc_ctrl_pending[0] && pc0_ctrl_cmd_recv;
  assign pc1_take_direct_ctrl = (pc_state[1] == PC_IDLE) && !pc_ctrl_pending[1] && pc1_ctrl_cmd_recv;
  assign pc0_start_ctrl = pc0_take_pending_ctrl || pc0_take_direct_ctrl;
  assign pc1_start_ctrl = pc1_take_pending_ctrl || pc1_take_direct_ctrl;
  assign pc0_start_ctrl_data = pc_ctrl_pending[0] ? pc_ctrl_pending_data[0] : pc_ctrl_stage_data[0];
  assign pc1_start_ctrl_data = pc_ctrl_pending[1] ? pc_ctrl_pending_data[1] : pc_ctrl_stage_data[1];
  assign pc0_start_rd = pc0_start_ctrl && pc0_start_ctrl_data[AXIS_DATA_WIDTH-1];
  assign pc0_start_wr = pc0_start_ctrl && pc0_start_ctrl_data[AXIS_DATA_WIDTH-2];
  assign pc1_start_rd = pc1_start_ctrl && pc1_start_ctrl_data[AXIS_DATA_WIDTH-1];
  assign pc1_start_wr = pc1_start_ctrl && pc1_start_ctrl_data[AXIS_DATA_WIDTH-2];
  assign pc0_bitmap_recv = pc0_ctrl_recv && !pc0_ctrl_rd_flag && !pc0_ctrl_wr_flag;
  assign pc1_bitmap_recv = pc1_ctrl_recv && !pc1_ctrl_rd_flag && !pc1_ctrl_wr_flag;
  assign pc0_wr_bitmap_next = pc0_bitmap_recv ? pc_ctrl_stage_data[0][`COL_WIDTH-1:0] : pc_wr_bitmap[0];
  assign pc1_wr_bitmap_next = pc1_bitmap_recv ? pc_ctrl_stage_data[1][`COL_WIDTH-1:0] : pc_wr_bitmap[1];
  assign pc0_rd_cap_skip = pc_wr_bitmap[0][rd_cap_cnt[0][5:0]];
  assign pc1_rd_cap_skip = pc_wr_bitmap[1][rd_cap_cnt[1][5:0]];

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

  wire selected_rd_valid_pc0;
  wire selected_rd_valid_pc1;
  wire [255:0] rddata_pc0;
  wire [255:0] rddata_pc1;

  assign selected_rd_valid_pc0 = (dfi_dw_rddata_valid_q[1:0] != 2'b00);
  assign selected_rd_valid_pc1 = (dfi_dw_rddata_valid_q[3:2] != 2'b00);
  assign rddata_pc0[127:0]   = {dfi_dw_rddata_p0_q[191:128], dfi_dw_rddata_p0_q[63:0]};
  assign rddata_pc0[255:128] = {dfi_dw_rddata_p1_q[191:128], dfi_dw_rddata_p1_q[63:0]};
  assign rddata_pc1[127:0]   = {dfi_dw_rddata_p0_q[255:192], dfi_dw_rddata_p0_q[127:64]};
  assign rddata_pc1[255:128] = {dfi_dw_rddata_p1_q[255:192], dfi_dw_rddata_p1_q[127:64]};

  wire pc0_wr_issue;
  wire pc1_wr_issue;
  wire pc0_rd_issue;
  wire pc1_rd_issue;

  assign pc0_wr_issue = (pc_state[0] == PC_WR_BURST);
  assign pc1_wr_issue = (pc_state[1] == PC_WR_BURST);
  assign pc0_rd_issue = (pc_state[0] == PC_RD_BURST);
  assign pc1_rd_issue = (pc_state[1] == PC_RD_BURST);

  wire [3:0] pc0_ba0;
  wire [3:0] pc0_ba1;
  wire [3:0] pc1_ba0;
  wire [3:0] pc1_ba1;

  assign pc0_ba0 = bank_pair_to_ba0(pc_bank_pair[0]);
  assign pc0_ba1 = alt_bank(pc0_ba0);
  assign pc1_ba0 = bank_pair_to_ba0(pc_bank_pair[1]);
  assign pc1_ba1 = alt_bank(pc1_ba0);

  assign open_req[0] = (pc_state[0] == PC_WAIT_OPEN);
  assign open_req[1] = (pc_state[1] == PC_WAIT_OPEN);
  assign close_req[0] = (pc_state[0] == PC_WAIT_PRE);
  assign close_req[1] = (pc_state[1] == PC_WAIT_PRE);

  logic [15:0] col_cmd0_n;
  logic [15:0] col_cmd1_n;

  always_comb begin
    logic [3:0] ba0, ba1;
    ba0 = col_cnt[0][0] ? pc0_ba1 : pc0_ba0;
    ba1 = col_cnt[1][0] ? pc1_ba1 : pc1_ba0;

    col_cmd0_n = pc0_rd_issue ? enc_rd(op_sid, 1'b0, ba0, col_cnt[0][5:1]) : COL_NOP;
    col_cmd0_n = pc0_wr_issue ? enc_wr(op_sid, 1'b0, ba0, col_cnt[0][5:1]) : col_cmd0_n;
    col_cmd1_n = pc1_rd_issue ? enc_rd(op_sid, 1'b1, ba1, col_cnt[1][5:1]) : COL_NOP;
    col_cmd1_n = pc1_wr_issue ? enc_wr(op_sid, 1'b1, ba1, col_cnt[1][5:1]) : col_cmd1_n;
  end

  wire [255:0] wrdata_pc0_p0;
  wire [255:0] wrdata_pc0_p1;
  wire [255:0] wrdata_pc1_slot1_p1;
  wire [255:0] wrdata_pc1_slot1_late_p0;

  assign wrdata_pc0_p0 = {64'h0, pc_bram_din[0][127:64], 64'h0, pc_bram_din[0][63:0]};
  assign wrdata_pc0_p1 = {64'h0, pc_bram_din[0][255:192], 64'h0, pc_bram_din[0][191:128]};
  assign wrdata_pc1_slot1_p1 = {pc_bram_din[1][127:64], 64'h0, pc_bram_din[1][63:0], 64'h0};
  assign wrdata_pc1_slot1_late_p0 = {pc_bram_din[1][255:192], 64'h0, pc_bram_din[1][191:128], 64'h0};

  logic [255:0] wrdata_now_p0;
  logic [255:0] wrdata_now_p1;
  logic [255:0] wrdata_now_late_p0;
  wire wrdata_valid_now;
  wire wrdata_late_valid_now;

  always_comb begin
    logic [255:0] pc0_p1, pc1_p1;
    pc0_p1 = wr_bram_rd_valid_d2[0] ? wrdata_pc0_p1 : '0;
    pc1_p1 = wr_bram_rd_valid_d2[1] ? wrdata_pc1_slot1_p1 : '0;
    wrdata_now_p0 = wr_bram_rd_valid_d2[0] ? wrdata_pc0_p0 : '0;
    wrdata_now_p1 = pc0_p1 | pc1_p1;
    wrdata_now_late_p0 = wr_bram_rd_valid_d2[1] ? wrdata_pc1_slot1_late_p0 : '0;
  end
  assign wrdata_valid_now = |wr_bram_rd_valid_d2;
  assign wrdata_late_valid_now = wr_bram_rd_valid_d2[1];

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
  logic ref_req;
  wire ref_grant;
  wire ref_deferred;
  logic ref_fill_fire;
  logic ref_set_done;
  wire [31:0] busy_banks_pc0;
  wire [31:0] busy_banks_pc1;
  logic [31:0] pending_open_banks_pc0;
  logic [31:0] pending_open_banks_pc1;
  logic [63:0] ref_blocked_banks;
  logic [63:0] ref_pending_after_clear;
  logic [63:0] ref_pending_after_fill;

  assign busy_banks_pc0 = open_bank_mask[0];
  assign busy_banks_pc1 = open_bank_mask[1];
  // Exclude bank pairs waiting to open
  always_comb begin
    pending_open_banks_pc0 = open_req[0] ? bank_pair_mask(op_sid, pc0_ba0, pc0_ba1) : '0;
    pending_open_banks_pc1 = open_req[1] ? bank_pair_mask(op_sid, pc1_ba0, pc1_ba1) : '0;
    ref_blocked_banks[31:0] = busy_banks_pc0 | pending_open_banks_pc0 | ref_bank_busy[31:0];
    ref_blocked_banks[63:32] = busy_banks_pc1 | pending_open_banks_pc1 | ref_bank_busy[63:32];
  end
  // Register the blocked-bank mask before scanning
  wire [63:0] ref_scan_safe_mask;
  wire ref_scan_safe;
  wire [63:0] ref_req_safe_mask;
  wire ref_req_safe;

  assign ref_scan_safe_mask = ref_scan_oh & ref_pending & ~r_ref_blocked_banks;
  assign ref_scan_safe = |ref_scan_safe_mask;
  assign ref_req_safe_mask = ref_req_oh & ref_pending & ~r_ref_blocked_banks;
  assign ref_req_safe = |ref_req_safe_mask;
  always_ff @(posedge clk) begin
    if (!rstn) r_ref_blocked_banks <= 64'h0;
    else r_ref_blocked_banks <= ref_blocked_banks;
  end
  wire [63:0] ref_grant_mask;

  assign ref_grant_mask = ref_grant ? (64'h1 << ref_target_latched) : 64'h0;
  logic issue_ref;
  // Keep skipped banks pending until REFsb issues
  logic [63:0] ref_postponed;
  logic [63:0] scan_skip;
  logic [63:0] transfer_skip;
  logic [63:0] postponed_next;

  always_comb begin
    scan_skip = (ref_gap_timer == '0) ? ref_scan_oh : '0;
    scan_skip = ref_req_valid ? ref_req_oh : scan_skip;
    transfer_skip = scan_skip & ref_pending & ~ref_bank_busy & (r_ref_blocked_banks | ref_blocked_banks);
    postponed_next = ref_postponed | transfer_skip | (ref_deferred ? (64'h1 << ref_target_latched) : '0);
    postponed_next = postponed_next & ~ref_grant_mask;
  end
  always_ff @(posedge clk) begin
    if (!rstn || !ready || ref_fill_fire) ref_postponed <= '0;
    else if (ref_state == RF_SWEEP) ref_postponed <= postponed_next;
  end

  // Prioritize deferred refreshes once all due banks in the two pairs are free
  wire [5:0] catchup_bank [0:3];
  assign catchup_bank[0] = {1'b0, op_sid, pc0_ba0};
  assign catchup_bank[1] = {1'b0, op_sid, pc0_ba1};
  assign catchup_bank[2] = {1'b1, op_sid, pc1_ba0};
  assign catchup_bank[3] = {1'b1, op_sid, pc1_ba1};
  wire [3:0] catchup_due, catchup_blocked;
  for (genvar k = 0; k < 4; k++) begin : g_catchup_bank
    assign catchup_due[k] = ref_postponed[catchup_bank[k]];
    assign catchup_blocked[k] = ref_blocked_banks[catchup_bank[k]];
  end
  wire catchup_ready;
  logic [5:0] catchup_target;

  assign catchup_ready = (|catchup_due) && !(|(catchup_due & catchup_blocked));
  always_comb begin
    catchup_target = catchup_bank[3];
    for (int k = 2; k >= 0; k--) begin
      catchup_target = catchup_due[k] ? catchup_bank[k] : catchup_target;
    end
  end
  function automatic logic catchup_member(input logic [5:0] bank);
    return bank[4] == op_sid && {bank[3],bank[1:0]} == pc_bank_pair[bank[5]];
  endfunction
  logic [REF_GAP_TIMER_WIDTH-1:0] catchup_gap;
  logic row_ref_catchup;
  // Selection precedes the pin command by one cycle.
  always_ff @(posedge clk) begin
    if (!rstn || !ready) catchup_gap <= '0;
    else if (issue_ref) catchup_gap <= REF_GAP_TIMER_WIDTH'((TRREFD_RR_DFI_CYC > 2) ? TRREFD_RR_DFI_CYC - 2 : 0);
    else if (catchup_gap != 0) catchup_gap <= catchup_gap - 1'b1;
  end
  wire ref_grant_any;
  wire [63:0] ref_pending_after_grant;
  wire [63:0] ref_exit_mask;

  assign ref_grant_any = ref_grant;
  assign ref_pending_after_grant = ref_pending & ~ref_grant_mask;
  assign ref_exit_mask = ref_busy_valid[REF_BUSY_LAST_TAP] ? (64'h1 << ref_busy_bank_pipe[REF_BUSY_LAST_TAP]) : 64'h0;

  always_comb begin
    logic reload_done;
    reload_done = !ref_reload_wait || (ref_reload_timer == '0);
    ref_req = (ref_state == RF_SWEEP) && (ref_gap_timer == '0) && ref_req_valid && ref_req_safe;
    ref_pending_after_clear = ((ref_state == RF_SWEEP) && ref_grant_any) ? ref_pending_after_grant : ref_pending;
    ref_set_done = (ref_state == RF_SWEEP) && (ref_pending_after_clear == '0);
    ref_fill_fire = (ref_state == RF_IDLE) && (ref_pending == '0) && reload_done;
    ref_pending_after_fill = ref_fill_fire ? '1 : ref_pending_after_clear;
  end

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
              if (!row_ref_catchup) begin
                ref_scan_idx <= ref_target_latched + 6'h1;
                ref_scan_oh <= {ref_grant_mask[62:0], ref_grant_mask[63]};
              end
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
              if (!ref_req_safe || ref_deferred) begin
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

  //----------- Row command arbitration ------------------------------------------------------------
  // In ROW_IDLE the arbiter selects an ACT pair, a PRE pair, or one REFsb.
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
  logic [5:0] row_req_ref_target;

  assign open_done = open_done_r;
  assign close_done = close_done_r;
  assign ref_grant = ref_grant_r;
  // If a bank leaves tRFCsb on this edge its ACT can be scheduled now.
  wire [63:0] banks_in_recovery;
  logic pc0_open_bank_ready;
  logic pc1_open_bank_ready;
  wire [3:0] row_ba0;
  wire [3:0] row_ba1;
  wire [31:0] opened_bank_bits;

  assign banks_in_recovery = ref_bank_busy & ~ref_exit_mask;
  always_comb begin
    logic [1:0] pc0_recovering, pc1_recovering;
    pc0_recovering[0] = banks_in_recovery[{1'b0, bank_id(op_sid, pc0_ba0)}];
    pc0_recovering[1] = banks_in_recovery[{1'b0, bank_id(op_sid, pc0_ba1)}];
    pc1_recovering[0] = banks_in_recovery[{1'b1, bank_id(op_sid, pc1_ba0)}];
    pc1_recovering[1] = banks_in_recovery[{1'b1, bank_id(op_sid, pc1_ba1)}];
    pc0_open_bank_ready = !(|pc0_recovering);
    pc1_open_bank_ready = !(|pc1_recovering);
  end
  assign row_ba0 = row_pc ? pc1_ba0 : pc0_ba0;
  assign row_ba1 = row_pc ? pc1_ba1 : pc0_ba1;
  assign opened_bank_bits = bank_pair_mask(op_sid, row_ba0, row_ba1);
  // Writeback row commands yield to a peer read that is draining or closing
  wire [1:0] allow_write_row;
  for (genvar p = 0; p < 2; p++) begin : g_write_row
    wire peer_closing;
    assign peer_closing = pc_state[1-p] inside {PC_RD_DRAIN, PC_RD_TRTP, PC_WAIT_PRE};
    assign allow_write_row[p] = pc_is_write[1-p] || !pc_row_open[1-p] || !peer_closing;
  end
  // Reserving a read before both banks are ready can delay a peer PRE on an idle bus
  localparam integer ROW_GROUP_CYC = TRRD_DFI_CYC + ROW_TIMER_MAX + 2;
  localparam integer RESERVE_TAP = REF_BUSY_LAST_TAP > ROW_GROUP_CYC ? REF_BUSY_LAST_TAP - ROW_GROUP_CYC : 0;
  wire [5:0] recovering_bank;

  assign recovering_bank = ref_busy_bank_pipe[RESERVE_TAP];
  logic [1:0] reserve_read;
  wire [1:0] priority_row;
  for (genvar p=0; p<2; p++) begin : g_reserve_read
    logic reserve_pending_read;
    assign priority_row[p] = reserve_read[p] && (pc_state[p] inside {PC_WAIT_OPEN, PC_RD_DRAIN, PC_RD_TRTP, PC_WAIT_PRE});
    always_comb begin
      logic same_pc_sid, same_pair;
      same_pc_sid = (recovering_bank[5:4] == {p[0], op_sid});
      same_pair = ({recovering_bank[3], recovering_bank[1:0]} == pc_bank_pair[p]);
      reserve_pending_read = open_req[p] && !pc_is_write[p] && ref_busy_valid[RESERVE_TAP] && same_pc_sid && same_pair;
    end
    always_ff @(posedge clk) begin
      if (!rstn || pc_state[p] == PC_IDLE) reserve_read[p] <= 1'b0;
      else if (reserve_pending_read) reserve_read[p] <= 1'b1;
    end
  end
  logic row_req_next_close0;
  logic row_req_next_close1;
  logic row_req_next_open0;
  logic row_req_next_open1;
  logic row_req_next_ref;

  always_comb begin
    logic [1:0] row_allowed;
    logic gap_done;
    for (int pc = 0; pc < 2; pc++) begin
      row_allowed[pc] = (!priority_row[1-pc] || priority_row[pc]) && (!pc_is_write[pc] || allow_write_row[pc]);
    end
    gap_done = (row_ref_gap == '0);
    row_req_next_close0 = row_allowed[0] && close_req[0] && pc_row_open[0];
    row_req_next_close1 = row_allowed[1] && close_req[1] && pc_row_open[1];
    row_req_next_open0 = row_allowed[0] && open_req[0] && !pc_row_open[0] && pc0_open_bank_ready && gap_done;
    row_req_next_open1 = row_allowed[1] && open_req[1] && !pc_row_open[1] && pc1_open_bank_ready && gap_done;
    row_req_next_ref = !(|(priority_row & open_req)) && ref_req && !ref_grant_r && gap_done;
  end

  // Recheck for a new transfer at REFsb issue and keep skipped banks pending
  wire ref_pc;
  wire [2:0] ref_pair;
  logic ref_ctrl_valid;
  logic [AXIS_DATA_WIDTH-1:0] ref_ctrl;
  logic ref_transfer_pending;
  wire held_for_catchup;

  assign ref_pc = ref_target_latched[5];
  assign ref_pair = {ref_target_latched[3], ref_target_latched[1:0]};
  assign held_for_catchup = ref_postponed[ref_target_latched] && catchup_member(ref_target_latched);
  assign ref_deferred = (row_state == ROW_REF) && !issue_ref && (ref_target_latched == ref_req_bank);

  always_comb begin
    logic current_matches, pending_matches, target_available;
    ref_ctrl_valid = pc_ctrl_stage_valid[ref_pc] || (ref_pc ? pc1_ctrl_stage_load : pc0_ctrl_stage_load);
    ref_ctrl = ref_pc ? pc1_ctrl.data : pc0_ctrl.data;
    ref_ctrl = pc_ctrl_stage_valid[ref_pc] ? pc_ctrl_stage_data[ref_pc] : ref_ctrl;

    current_matches = ref_ctrl_valid && ctrl_targets_pair(ref_ctrl, pc_bank_pair[ref_pc], ref_pair);
    pending_matches = ctrl_targets_pair(pc_ctrl_pending_data[ref_pc], pc_bank_pair[ref_pc], ref_pair);
    ref_transfer_pending = (ref_target_latched[4] == op_sid) && (current_matches || (pc_ctrl_pending[ref_pc] && pending_matches));
    target_available = ref_pending[ref_target_latched] && !ref_blocked_banks[ref_target_latched] && !ref_transfer_pending;
    issue_ref = (row_state == ROW_REF) && (row_ref_catchup || !held_for_catchup) && target_available;
  end

  logic [11:0] row_cmd0_n;
  logic [11:0] row_cmd1_n;

  always_comb begin
    logic [11:0] cmd[0:1];
    logic act0, act1;

    // PRE and REFsb use only the selected pseudo-channel
    for (int pc = 0; pc < 2; pc++) begin
      logic selected, refresh, pre0, pre1;
      selected = (row_pc == pc[0]);
      refresh = selected && issue_ref;
      pre0 = selected && (row_state == ROW_PRE0);
      pre1 = selected && (row_state == ROW_PRE1);

      cmd[pc] = refresh ? enc_refsb(ref_target_latched[4], pc[0], ref_target_latched[3:0]) : ROW_NOP;
      cmd[pc] = pre1 ? enc_pre(op_sid, pc[0], row_ba1) : cmd[pc];
      cmd[pc] = pre0 ? enc_pre(op_sid, pc[0], row_ba0) : cmd[pc];
    end

    // ACT drives both halves of the row bus
    act0 = (row_state == ROW_OPEN_ACT0);
    act1 = (row_state == ROW_OPEN_ACT1);
    row_cmd0_n = act1 ? enc_act_row0(op_sid, row_pc, row_ba1, pc_row[row_pc]) : cmd[0];
    row_cmd0_n = act0 ? enc_act_row0(op_sid, row_pc, row_ba0, pc_row[row_pc]) : row_cmd0_n;
    row_cmd1_n = (act0 || act1) ? enc_act_row1(pc_row[row_pc]) : cmd[1];
  end

  always_ff @(posedge clk) begin
    if (!rstn) begin
      row_state <= ROW_IDLE;
      row_timer <= {ROW_TIMER_WIDTH{1'b0}};
      row_pc <= 1'b0;
      row_is_write <= 1'b0;
      ref_target_latched <= 6'h0;
      row_ref_catchup <= 1'b0;
      open_bank_mask[0] <= 32'h0;
      open_bank_mask[1] <= 32'h0;
      pc_row_open <= 2'b00;
      open_done_r <= 2'b00;
      close_done_r <= 2'b00;
      ref_grant_r <= 1'b0;
      row_ref_gap <= {REF_GAP_TIMER_WIDTH{1'b0}};
      row_req_valid <= 1'b0;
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
          row_req_valid <= 1'b0;
          if (row_req_next_close0 || row_req_next_close1) begin
            row_pc <= !row_req_next_close0;
            row_state <= ROW_PRE0;
          end
          else if (row_req_next_open0 || row_req_next_open1) begin
            row_pc <= !row_req_next_open0;
            row_is_write <= row_req_next_open0 ? pc_is_write[0] : pc_is_write[1];
            row_state <= ROW_OPEN_ACT0;
          end
          else if (catchup_ready && catchup_gap == 0 && !ref_grant_r) begin
            row_pc <= catchup_target[5];
            ref_target_latched <= catchup_target;
            row_ref_catchup <= 1'b1;
            row_state <= ROW_REF;
          end
          else if (row_req_valid) begin
            row_pc <= row_req_ref_target[5];
            ref_target_latched <= row_req_ref_target;
            row_ref_catchup <= 1'b0;
            row_state <= ROW_REF;
          end
          else begin
            row_req_valid <= row_req_next_ref;
            if (row_req_next_ref) row_req_ref_target <= ref_req_bank;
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
          ref_grant_r <= issue_ref;
          if (issue_ref) row_ref_gap <= TRREFD_TIMER_LOAD;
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
