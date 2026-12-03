`timescale 1ns / 1ps

// Raw HBM PHY connection. Both DFI phases serve both pseudo-channels
interface hbm_dfi_if;
  logic dfi_init_complete;
  logic dfi_rst_buf_n;
  logic [255:0] dfi_dw_rddata_p0;
  logic [255:0] dfi_dw_rddata_p1;
  logic [3:0] dfi_dw_rddata_valid;
  logic dfi_ctrlupd_req;
  logic dfi_phyupd_ack;
  logic apb_complete_0;
  logic apb_complete_1;
  logic DRAM_0_STAT_CATTRIP;
  logic [6:0] DRAM_0_STAT_TEMP;
  logic DRAM_1_STAT_CATTRIP;
  logic [6:0] DRAM_1_STAT_TEMP;
  logic dfi_init_start;
  logic [1:0] dfi_aw_ck_p0;
  logic [1:0] dfi_aw_cke_p0;
  logic [11:0] dfi_aw_row_p0;
  logic [15:0] dfi_aw_col_p0;
  logic [255:0] dfi_dw_wrdata_p0;
  logic [31:0] dfi_dw_wrdata_mask_p0;
  logic [31:0] dfi_dw_wrdata_dbi_p0;
  logic [7:0] dfi_dw_wrdata_par_p0;
  logic [7:0] dfi_dw_wrdata_dq_en_p0;
  logic [7:0] dfi_dw_wrdata_par_en_p0;
  logic [7:0] dfi_dw_wrdata_dqs_p0;
  logic [1:0] dfi_aw_ck_p1;
  logic [1:0] dfi_aw_cke_p1;
  logic [11:0] dfi_aw_row_p1;
  logic [15:0] dfi_aw_col_p1;
  logic [255:0] dfi_dw_wrdata_p1;
  logic [31:0] dfi_dw_wrdata_mask_p1;
  logic [31:0] dfi_dw_wrdata_dbi_p1;
  logic [7:0] dfi_dw_wrdata_par_p1;
  logic [7:0] dfi_dw_wrdata_dq_en_p1;
  logic [7:0] dfi_dw_wrdata_par_en_p1;
  logic [7:0] dfi_dw_wrdata_dqs_p1;
  logic dfi_aw_ck_dis;
  logic dfi_lp_pwr_e_req;
  logic dfi_lp_sr_e_req;
  logic dfi_lp_pwr_x_e_req;
  logic dfi_aw_tx_indx_ld;
  logic dfi_dw_tx_indx_ld;
  logic dfi_dw_rx_indx_ld;
  logic dfi_ctrlupd_ack;
  logic dfi_phyupd_req;

  modport controller (
    input dfi_init_complete,
    input dfi_rst_buf_n,
    input dfi_dw_rddata_p0,
    input dfi_dw_rddata_p1,
    input dfi_dw_rddata_valid,
    input dfi_ctrlupd_req,
    input dfi_phyupd_ack,
    input apb_complete_0,
    input apb_complete_1,
    input DRAM_0_STAT_CATTRIP,
    input DRAM_0_STAT_TEMP,
    input DRAM_1_STAT_CATTRIP,
    input DRAM_1_STAT_TEMP,
    output dfi_init_start,
    output dfi_aw_ck_p0,
    output dfi_aw_cke_p0,
    output dfi_aw_row_p0,
    output dfi_aw_col_p0,
    output dfi_dw_wrdata_p0,
    output dfi_dw_wrdata_mask_p0,
    output dfi_dw_wrdata_dbi_p0,
    output dfi_dw_wrdata_par_p0,
    output dfi_dw_wrdata_dq_en_p0,
    output dfi_dw_wrdata_par_en_p0,
    output dfi_dw_wrdata_dqs_p0,
    output dfi_aw_ck_p1,
    output dfi_aw_cke_p1,
    output dfi_aw_row_p1,
    output dfi_aw_col_p1,
    output dfi_dw_wrdata_p1,
    output dfi_dw_wrdata_mask_p1,
    output dfi_dw_wrdata_dbi_p1,
    output dfi_dw_wrdata_par_p1,
    output dfi_dw_wrdata_dq_en_p1,
    output dfi_dw_wrdata_par_en_p1,
    output dfi_dw_wrdata_dqs_p1,
    output dfi_aw_ck_dis,
    output dfi_lp_pwr_e_req,
    output dfi_lp_sr_e_req,
    output dfi_lp_pwr_x_e_req,
    output dfi_aw_tx_indx_ld,
    output dfi_dw_tx_indx_ld,
    output dfi_dw_rx_indx_ld,
    output dfi_ctrlupd_ack,
    output dfi_phyupd_req
  );

  modport phy (
    output dfi_init_complete,
    output dfi_rst_buf_n,
    output dfi_dw_rddata_p0,
    output dfi_dw_rddata_p1,
    output dfi_dw_rddata_valid,
    output dfi_ctrlupd_req,
    output dfi_phyupd_ack,
    output apb_complete_0,
    output apb_complete_1,
    output DRAM_0_STAT_CATTRIP,
    output DRAM_0_STAT_TEMP,
    output DRAM_1_STAT_CATTRIP,
    output DRAM_1_STAT_TEMP,
    input dfi_init_start,
    input dfi_aw_ck_p0,
    input dfi_aw_cke_p0,
    input dfi_aw_row_p0,
    input dfi_aw_col_p0,
    input dfi_dw_wrdata_p0,
    input dfi_dw_wrdata_mask_p0,
    input dfi_dw_wrdata_dbi_p0,
    input dfi_dw_wrdata_par_p0,
    input dfi_dw_wrdata_dq_en_p0,
    input dfi_dw_wrdata_par_en_p0,
    input dfi_dw_wrdata_dqs_p0,
    input dfi_aw_ck_p1,
    input dfi_aw_cke_p1,
    input dfi_aw_row_p1,
    input dfi_aw_col_p1,
    input dfi_dw_wrdata_p1,
    input dfi_dw_wrdata_mask_p1,
    input dfi_dw_wrdata_dbi_p1,
    input dfi_dw_wrdata_par_p1,
    input dfi_dw_wrdata_dq_en_p1,
    input dfi_dw_wrdata_par_en_p1,
    input dfi_dw_wrdata_dqs_p1,
    input dfi_aw_ck_dis,
    input dfi_lp_pwr_e_req,
    input dfi_lp_sr_e_req,
    input dfi_lp_pwr_x_e_req,
    input dfi_aw_tx_indx_ld,
    input dfi_dw_tx_indx_ld,
    input dfi_dw_rx_indx_ld,
    input dfi_ctrlupd_ack,
    input dfi_phyupd_req
  );
endinterface
