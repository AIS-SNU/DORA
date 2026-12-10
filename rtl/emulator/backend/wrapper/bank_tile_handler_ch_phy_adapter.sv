`timescale 1ns / 1ps

// Connect the Vivado-facing pins to the core interfaces
module bank_tile_handler_ch_phy_adapter #(
    parameter OP_SID = 0,
    parameter WRITE_ADDR_FROM_CTRL = 0,
    parameter BRAM_BUFF_KB = 2,
    parameter SPLIT_RD_WR_BRAM = 0,
    parameter AXIS_DATA_WIDTH = 72,
    parameter DATA_WIDTH_BYTE = 32,
    parameter DATA_WIDTH = 8 * DATA_WIDTH_BYTE,
    parameter BURST_BEATS = BRAM_BUFF_KB * 1024 / DATA_WIDTH_BYTE,
    parameter BRAM_ADDR_WIDTH = $clog2(BURST_BEATS),
    parameter BRAM_PHY_ADDR_WIDTH = BRAM_ADDR_WIDTH + SPLIT_RD_WR_BRAM,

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
    input wire                            clk,
    input wire                            rstn,

    // Pseudo-channel 0
    input wire [AXIS_DATA_WIDTH-1:0]      PC0_CTRL_AXIS_data,
    output wire                           PC0_CTRL_AXIS_ready,
    input wire                            PC0_CTRL_AXIS_valid,

    output wire [BRAM_PHY_ADDR_WIDTH-1:0] PC0_BRAM_addr,
    output wire                           PC0_BRAM_clk,
    output wire [DATA_WIDTH-1:0]          PC0_BRAM_dout,
    input wire [DATA_WIDTH-1:0]           PC0_BRAM_din,
    output wire                           PC0_BRAM_we,
    output wire                           PC0_BRAM_en,

    // Pseudo-channel 1
    input wire [AXIS_DATA_WIDTH-1:0]      PC1_CTRL_AXIS_data,
    output wire                           PC1_CTRL_AXIS_ready,
    input wire                            PC1_CTRL_AXIS_valid,

    output wire [BRAM_PHY_ADDR_WIDTH-1:0] PC1_BRAM_addr,
    output wire                           PC1_BRAM_clk,
    output wire [DATA_WIDTH-1:0]          PC1_BRAM_dout,
    input wire [DATA_WIDTH-1:0]           PC1_BRAM_din,
    output wire                           PC1_BRAM_we,
    output wire                           PC1_BRAM_en,

    // HBM DFI
    input wire                            dfi_init_complete,
    input wire                            dfi_rst_buf_n,
    input wire [255:0]                    dfi_dw_rddata_p0,
    input wire [255:0]                    dfi_dw_rddata_p1,
    input wire [3:0]                      dfi_dw_rddata_valid,

    input wire                            dfi_ctrlupd_req,
    input wire                            dfi_phyupd_ack,
    input wire                            apb_complete_0,
    input wire                            apb_complete_1,
    input wire                            DRAM_0_STAT_CATTRIP,
    input wire [6:0]                      DRAM_0_STAT_TEMP,
    input wire                            DRAM_1_STAT_CATTRIP,
    input wire [6:0]                      DRAM_1_STAT_TEMP,

    output wire                           ready,
    output wire                           dfi_init_start,
    output wire [1:0]                     dfi_aw_ck_p0,
    output wire [1:0]                     dfi_aw_cke_p0,
    output wire [11:0]                    dfi_aw_row_p0,
    output wire [15:0]                    dfi_aw_col_p0,
    output wire [255:0]                   dfi_dw_wrdata_p0,

    output wire [31:0]                    dfi_dw_wrdata_mask_p0,
    output wire [31:0]                    dfi_dw_wrdata_dbi_p0,
    output wire [7:0]                     dfi_dw_wrdata_par_p0,
    output wire [7:0]                     dfi_dw_wrdata_dq_en_p0,
    output wire [7:0]                     dfi_dw_wrdata_par_en_p0,
    output wire [7:0]                     dfi_dw_wrdata_dqs_p0,

    output wire [1:0]                     dfi_aw_ck_p1,
    output wire [1:0]                     dfi_aw_cke_p1,
    output wire [11:0]                    dfi_aw_row_p1,
    output wire [15:0]                    dfi_aw_col_p1,
    output wire [255:0]                   dfi_dw_wrdata_p1,

    output wire [31:0]                    dfi_dw_wrdata_mask_p1,
    output wire [31:0]                    dfi_dw_wrdata_dbi_p1,
    output wire [7:0]                     dfi_dw_wrdata_par_p1,
    output wire [7:0]                     dfi_dw_wrdata_dq_en_p1,
    output wire [7:0]                     dfi_dw_wrdata_par_en_p1,
    output wire [7:0]                     dfi_dw_wrdata_dqs_p1,

    output wire                           dfi_aw_ck_dis,
    output wire                           dfi_lp_pwr_e_req,
    output wire                           dfi_lp_sr_e_req,
    output wire                           dfi_lp_pwr_x_e_req,
    output wire                           dfi_aw_tx_indx_ld,
    output wire                           dfi_dw_tx_indx_ld,
    output wire                           dfi_dw_rx_indx_ld,
    output wire                           dfi_ctrlupd_ack,
    output wire                           dfi_phyupd_req
  );

  ctrl_axis_if #(.DATA_WIDTH(AXIS_DATA_WIDTH)) pc0_ctrl ();
  ctrl_axis_if #(.DATA_WIDTH(AXIS_DATA_WIDTH)) pc1_ctrl ();
  bram_if #(
    .ADDR_WIDTH(BRAM_PHY_ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH)
  ) pc0_bram ();
  bram_if #(
    .ADDR_WIDTH(BRAM_PHY_ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH)
  ) pc1_bram ();
  hbm_dfi_if hbm ();

  assign pc0_ctrl.data = PC0_CTRL_AXIS_data;
  assign PC0_CTRL_AXIS_ready = pc0_ctrl.ready;
  assign pc0_ctrl.valid = PC0_CTRL_AXIS_valid;

  assign PC0_BRAM_addr = pc0_bram.addr;
  assign PC0_BRAM_clk = pc0_bram.clk;
  assign PC0_BRAM_dout = pc0_bram.wdata;
  assign pc0_bram.rdata = PC0_BRAM_din;
  assign PC0_BRAM_we = pc0_bram.we;
  assign PC0_BRAM_en = pc0_bram.en;

  assign pc1_ctrl.data = PC1_CTRL_AXIS_data;
  assign PC1_CTRL_AXIS_ready = pc1_ctrl.ready;
  assign pc1_ctrl.valid = PC1_CTRL_AXIS_valid;

  assign PC1_BRAM_addr = pc1_bram.addr;
  assign PC1_BRAM_clk = pc1_bram.clk;
  assign PC1_BRAM_dout = pc1_bram.wdata;
  assign pc1_bram.rdata = PC1_BRAM_din;
  assign PC1_BRAM_we = pc1_bram.we;
  assign PC1_BRAM_en = pc1_bram.en;

  assign hbm.dfi_init_complete = dfi_init_complete;
  assign hbm.dfi_rst_buf_n = dfi_rst_buf_n;
  assign hbm.dfi_dw_rddata_p0 = dfi_dw_rddata_p0;
  assign hbm.dfi_dw_rddata_p1 = dfi_dw_rddata_p1;
  assign hbm.dfi_dw_rddata_valid = dfi_dw_rddata_valid;
  assign hbm.dfi_ctrlupd_req = dfi_ctrlupd_req;
  assign hbm.dfi_phyupd_ack = dfi_phyupd_ack;
  assign hbm.apb_complete_0 = apb_complete_0;
  assign hbm.apb_complete_1 = apb_complete_1;
  assign hbm.DRAM_0_STAT_CATTRIP = DRAM_0_STAT_CATTRIP;
  assign hbm.DRAM_0_STAT_TEMP = DRAM_0_STAT_TEMP;
  assign hbm.DRAM_1_STAT_CATTRIP = DRAM_1_STAT_CATTRIP;
  assign hbm.DRAM_1_STAT_TEMP = DRAM_1_STAT_TEMP;
  assign dfi_init_start = hbm.dfi_init_start;
  assign dfi_aw_ck_p0 = hbm.dfi_aw_ck_p0;
  assign dfi_aw_cke_p0 = hbm.dfi_aw_cke_p0;
  assign dfi_aw_row_p0 = hbm.dfi_aw_row_p0;
  assign dfi_aw_col_p0 = hbm.dfi_aw_col_p0;
  assign dfi_dw_wrdata_p0 = hbm.dfi_dw_wrdata_p0;
  assign dfi_dw_wrdata_mask_p0 = hbm.dfi_dw_wrdata_mask_p0;
  assign dfi_dw_wrdata_dbi_p0 = hbm.dfi_dw_wrdata_dbi_p0;
  assign dfi_dw_wrdata_par_p0 = hbm.dfi_dw_wrdata_par_p0;
  assign dfi_dw_wrdata_dq_en_p0 = hbm.dfi_dw_wrdata_dq_en_p0;
  assign dfi_dw_wrdata_par_en_p0 = hbm.dfi_dw_wrdata_par_en_p0;
  assign dfi_dw_wrdata_dqs_p0 = hbm.dfi_dw_wrdata_dqs_p0;
  assign dfi_aw_ck_p1 = hbm.dfi_aw_ck_p1;
  assign dfi_aw_cke_p1 = hbm.dfi_aw_cke_p1;
  assign dfi_aw_row_p1 = hbm.dfi_aw_row_p1;
  assign dfi_aw_col_p1 = hbm.dfi_aw_col_p1;
  assign dfi_dw_wrdata_p1 = hbm.dfi_dw_wrdata_p1;
  assign dfi_dw_wrdata_mask_p1 = hbm.dfi_dw_wrdata_mask_p1;
  assign dfi_dw_wrdata_dbi_p1 = hbm.dfi_dw_wrdata_dbi_p1;
  assign dfi_dw_wrdata_par_p1 = hbm.dfi_dw_wrdata_par_p1;
  assign dfi_dw_wrdata_dq_en_p1 = hbm.dfi_dw_wrdata_dq_en_p1;
  assign dfi_dw_wrdata_par_en_p1 = hbm.dfi_dw_wrdata_par_en_p1;
  assign dfi_dw_wrdata_dqs_p1 = hbm.dfi_dw_wrdata_dqs_p1;
  assign dfi_aw_ck_dis = hbm.dfi_aw_ck_dis;
  assign dfi_lp_pwr_e_req = hbm.dfi_lp_pwr_e_req;
  assign dfi_lp_sr_e_req = hbm.dfi_lp_sr_e_req;
  assign dfi_lp_pwr_x_e_req = hbm.dfi_lp_pwr_x_e_req;
  assign dfi_aw_tx_indx_ld = hbm.dfi_aw_tx_indx_ld;
  assign dfi_dw_tx_indx_ld = hbm.dfi_dw_tx_indx_ld;
  assign dfi_dw_rx_indx_ld = hbm.dfi_dw_rx_indx_ld;
  assign dfi_ctrlupd_ack = hbm.dfi_ctrlupd_ack;
  assign dfi_phyupd_req = hbm.dfi_phyupd_req;

  bank_tile_handler_ch_phy_core #(
    .OP_SID(OP_SID),
    .WRITE_ADDR_FROM_CTRL(WRITE_ADDR_FROM_CTRL),
    .BRAM_BUFF_KB(BRAM_BUFF_KB),
    .SPLIT_RD_WR_BRAM(SPLIT_RD_WR_BRAM),
    .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
    .DATA_WIDTH_BYTE(DATA_WIDTH_BYTE),
    .DATA_WIDTH(DATA_WIDTH),
    .BURST_BEATS(BURST_BEATS),
    .BRAM_ADDR_WIDTH(BRAM_ADDR_WIDTH),
    .TRREFD_RR_DFI_CYC(TRREFD_RR_DFI_CYC),
    .TRREFD_RA_DFI_CYC(TRREFD_RA_DFI_CYC),
    .REFSB_INTERVAL_DFI_CYC(REFSB_INTERVAL_DFI_CYC),
    .TRFCSB_DFI_CYC(TRFCSB_DFI_CYC),
    .REF_RELOAD_EXTRA_DFI_CYC(REF_RELOAD_EXTRA_DFI_CYC),
    .TRRD_DFI_CYC(TRRD_DFI_CYC),
    .TRCDWR_DFI_CYC(TRCDWR_DFI_CYC),
    .TRCDRD_DFI_CYC(TRCDRD_DFI_CYC),
    .TWR_DFI_CYC(TWR_DFI_CYC),
    .TRTP_DFI_CYC(TRTP_DFI_CYC),
    .TRP_DFI_CYC(TRP_DFI_CYC),
    .P_DRIVE_PRECHARGE_CMD(P_DRIVE_PRECHARGE_CMD),
    .P_DRIVE_ACT_CMD(P_DRIVE_ACT_CMD),
    .P_MRS_CNT(P_MRS_CNT)
  ) u_core (
    .clk(clk),
    .rstn(rstn),
    .pc0_ctrl(pc0_ctrl),
    .pc1_ctrl(pc1_ctrl),
    .pc0_bram(pc0_bram),
    .pc1_bram(pc1_bram),
    .hbm(hbm),
    .ready(ready)
  );
endmodule
