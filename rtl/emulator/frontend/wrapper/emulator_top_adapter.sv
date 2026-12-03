`timescale 1ns / 1ps

module emulator_top_adapter #(
    parameter AXIS_DATA_WIDTH = 72,
    parameter DATA_WIDTH = 256,
    parameter BRAM_ADDR_WIDTH = 6
  )(
    // System signals
    input                        clk,
    input                        rstn,

    // LPDDR6 PHY
    input                        LP_PHY_CS,
    input [3:0]                  LP_PHY_CA_r,
    input [3:0]                  LP_PHY_CA_f,
    output [11:0]                LP_PHY_DQ_in_0_r,
    output [11:0]                LP_PHY_DQ_in_0_f,
    output [11:0]                LP_PHY_DQ_in_1_r,
    output [11:0]                LP_PHY_DQ_in_1_f,
    input [11:0]                 LP_PHY_DQ_out_0_r,
    input [11:0]                 LP_PHY_DQ_out_0_f,
    input [11:0]                 LP_PHY_DQ_out_1_r,
    input [11:0]                 LP_PHY_DQ_out_1_f,

    // BRAM low freq
    output [BRAM_ADDR_WIDTH-1:0] BG0_BA0_BRAM_low_addr,
    output                       BG0_BA0_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG0_BA0_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG0_BA0_BRAM_low_din,
    output                       BG0_BA0_BRAM_low_we,
    output                       BG0_BA0_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG0_BA1_BRAM_low_addr,
    output                       BG0_BA1_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG0_BA1_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG0_BA1_BRAM_low_din,
    output                       BG0_BA1_BRAM_low_we,
    output                       BG0_BA1_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG0_BA2_BRAM_low_addr,
    output                       BG0_BA2_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG0_BA2_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG0_BA2_BRAM_low_din,
    output                       BG0_BA2_BRAM_low_we,
    output                       BG0_BA2_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG0_BA3_BRAM_low_addr,
    output                       BG0_BA3_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG0_BA3_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG0_BA3_BRAM_low_din,
    output                       BG0_BA3_BRAM_low_we,
    output                       BG0_BA3_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG1_BA0_BRAM_low_addr,
    output                       BG1_BA0_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG1_BA0_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG1_BA0_BRAM_low_din,
    output                       BG1_BA0_BRAM_low_we,
    output                       BG1_BA0_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG1_BA1_BRAM_low_addr,
    output                       BG1_BA1_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG1_BA1_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG1_BA1_BRAM_low_din,
    output                       BG1_BA1_BRAM_low_we,
    output                       BG1_BA1_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG1_BA2_BRAM_low_addr,
    output                       BG1_BA2_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG1_BA2_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG1_BA2_BRAM_low_din,
    output                       BG1_BA2_BRAM_low_we,
    output                       BG1_BA2_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG1_BA3_BRAM_low_addr,
    output                       BG1_BA3_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG1_BA3_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG1_BA3_BRAM_low_din,
    output                       BG1_BA3_BRAM_low_we,
    output                       BG1_BA3_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG2_BA0_BRAM_low_addr,
    output                       BG2_BA0_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG2_BA0_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG2_BA0_BRAM_low_din,
    output                       BG2_BA0_BRAM_low_we,
    output                       BG2_BA0_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG2_BA1_BRAM_low_addr,
    output                       BG2_BA1_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG2_BA1_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG2_BA1_BRAM_low_din,
    output                       BG2_BA1_BRAM_low_we,
    output                       BG2_BA1_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG2_BA2_BRAM_low_addr,
    output                       BG2_BA2_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG2_BA2_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG2_BA2_BRAM_low_din,
    output                       BG2_BA2_BRAM_low_we,
    output                       BG2_BA2_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG2_BA3_BRAM_low_addr,
    output                       BG2_BA3_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG2_BA3_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG2_BA3_BRAM_low_din,
    output                       BG2_BA3_BRAM_low_we,
    output                       BG2_BA3_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG3_BA0_BRAM_low_addr,
    output                       BG3_BA0_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG3_BA0_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG3_BA0_BRAM_low_din,
    output                       BG3_BA0_BRAM_low_we,
    output                       BG3_BA0_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG3_BA1_BRAM_low_addr,
    output                       BG3_BA1_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG3_BA1_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG3_BA1_BRAM_low_din,
    output                       BG3_BA1_BRAM_low_we,
    output                       BG3_BA1_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG3_BA2_BRAM_low_addr,
    output                       BG3_BA2_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG3_BA2_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG3_BA2_BRAM_low_din,
    output                       BG3_BA2_BRAM_low_we,
    output                       BG3_BA2_BRAM_low_en,

    output [BRAM_ADDR_WIDTH-1:0] BG3_BA3_BRAM_low_addr,
    output                       BG3_BA3_BRAM_low_clk,
    output [DATA_WIDTH-1:0]      BG3_BA3_BRAM_low_dout,
    input [DATA_WIDTH-1:0]       BG3_BA3_BRAM_low_din,
    output                       BG3_BA3_BRAM_low_we,
    output                       BG3_BA3_BRAM_low_en,

    output [AXIS_DATA_WIDTH-1:0] BG0_BA0_CTRL_AXIS_data,
    input                        BG0_BA0_CTRL_AXIS_ready,
    output                       BG0_BA0_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG0_BA1_CTRL_AXIS_data,
    input                        BG0_BA1_CTRL_AXIS_ready,
    output                       BG0_BA1_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG0_BA2_CTRL_AXIS_data,
    input                        BG0_BA2_CTRL_AXIS_ready,
    output                       BG0_BA2_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG0_BA3_CTRL_AXIS_data,
    input                        BG0_BA3_CTRL_AXIS_ready,
    output                       BG0_BA3_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG1_BA0_CTRL_AXIS_data,
    input                        BG1_BA0_CTRL_AXIS_ready,
    output                       BG1_BA0_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG1_BA1_CTRL_AXIS_data,
    input                        BG1_BA1_CTRL_AXIS_ready,
    output                       BG1_BA1_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG1_BA2_CTRL_AXIS_data,
    input                        BG1_BA2_CTRL_AXIS_ready,
    output                       BG1_BA2_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG1_BA3_CTRL_AXIS_data,
    input                        BG1_BA3_CTRL_AXIS_ready,
    output                       BG1_BA3_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG2_BA0_CTRL_AXIS_data,
    input                        BG2_BA0_CTRL_AXIS_ready,
    output                       BG2_BA0_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG2_BA1_CTRL_AXIS_data,
    input                        BG2_BA1_CTRL_AXIS_ready,
    output                       BG2_BA1_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG2_BA2_CTRL_AXIS_data,
    input                        BG2_BA2_CTRL_AXIS_ready,
    output                       BG2_BA2_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG2_BA3_CTRL_AXIS_data,
    input                        BG2_BA3_CTRL_AXIS_ready,
    output                       BG2_BA3_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG3_BA0_CTRL_AXIS_data,
    input                        BG3_BA0_CTRL_AXIS_ready,
    output                       BG3_BA0_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG3_BA1_CTRL_AXIS_data,
    input                        BG3_BA1_CTRL_AXIS_ready,
    output                       BG3_BA1_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG3_BA2_CTRL_AXIS_data,
    input                        BG3_BA2_CTRL_AXIS_ready,
    output                       BG3_BA2_CTRL_AXIS_valid,

    output [AXIS_DATA_WIDTH-1:0] BG3_BA3_CTRL_AXIS_data,
    input                        BG3_BA3_CTRL_AXIS_ready,
    output                       BG3_BA3_CTRL_AXIS_valid
  );

  lp_phy_subch_if lp_subch_phy ();
  ctrl_axis_if #(.DATA_WIDTH(AXIS_DATA_WIDTH)) bank_ctrl[0:15] ();
  bram_if #(
    .ADDR_WIDTH(BRAM_ADDR_WIDTH),
    .DATA_WIDTH(DATA_WIDTH)
  ) bank_bram[0:15] ();

  assign lp_subch_phy.cs = LP_PHY_CS;
  assign lp_subch_phy.ca_r = LP_PHY_CA_r;
  assign lp_subch_phy.ca_f = LP_PHY_CA_f;
  assign lp_subch_phy.write_dq = {LP_PHY_DQ_out_1_f, LP_PHY_DQ_out_1_r, LP_PHY_DQ_out_0_f, LP_PHY_DQ_out_0_r};
  assign {LP_PHY_DQ_in_1_f, LP_PHY_DQ_in_1_r, LP_PHY_DQ_in_0_f, LP_PHY_DQ_in_0_r} = lp_subch_phy.read_dq;

  // Each bank uses the same index (4 * BG + BA) on both interfaces
  assign BG0_BA0_CTRL_AXIS_data = bank_ctrl[0].data;
  assign BG0_BA0_CTRL_AXIS_valid = bank_ctrl[0].valid;
  assign bank_ctrl[0].ready = BG0_BA0_CTRL_AXIS_ready;
  assign BG0_BA0_BRAM_low_addr = bank_bram[0].addr;
  assign BG0_BA0_BRAM_low_clk = bank_bram[0].clk;
  assign BG0_BA0_BRAM_low_dout = bank_bram[0].wdata;
  assign bank_bram[0].rdata = BG0_BA0_BRAM_low_din;
  assign BG0_BA0_BRAM_low_we = bank_bram[0].we;
  assign BG0_BA0_BRAM_low_en = bank_bram[0].en;

  assign BG0_BA1_CTRL_AXIS_data = bank_ctrl[1].data;
  assign BG0_BA1_CTRL_AXIS_valid = bank_ctrl[1].valid;
  assign bank_ctrl[1].ready = BG0_BA1_CTRL_AXIS_ready;
  assign BG0_BA1_BRAM_low_addr = bank_bram[1].addr;
  assign BG0_BA1_BRAM_low_clk = bank_bram[1].clk;
  assign BG0_BA1_BRAM_low_dout = bank_bram[1].wdata;
  assign bank_bram[1].rdata = BG0_BA1_BRAM_low_din;
  assign BG0_BA1_BRAM_low_we = bank_bram[1].we;
  assign BG0_BA1_BRAM_low_en = bank_bram[1].en;

  assign BG0_BA2_CTRL_AXIS_data = bank_ctrl[2].data;
  assign BG0_BA2_CTRL_AXIS_valid = bank_ctrl[2].valid;
  assign bank_ctrl[2].ready = BG0_BA2_CTRL_AXIS_ready;
  assign BG0_BA2_BRAM_low_addr = bank_bram[2].addr;
  assign BG0_BA2_BRAM_low_clk = bank_bram[2].clk;
  assign BG0_BA2_BRAM_low_dout = bank_bram[2].wdata;
  assign bank_bram[2].rdata = BG0_BA2_BRAM_low_din;
  assign BG0_BA2_BRAM_low_we = bank_bram[2].we;
  assign BG0_BA2_BRAM_low_en = bank_bram[2].en;

  assign BG0_BA3_CTRL_AXIS_data = bank_ctrl[3].data;
  assign BG0_BA3_CTRL_AXIS_valid = bank_ctrl[3].valid;
  assign bank_ctrl[3].ready = BG0_BA3_CTRL_AXIS_ready;
  assign BG0_BA3_BRAM_low_addr = bank_bram[3].addr;
  assign BG0_BA3_BRAM_low_clk = bank_bram[3].clk;
  assign BG0_BA3_BRAM_low_dout = bank_bram[3].wdata;
  assign bank_bram[3].rdata = BG0_BA3_BRAM_low_din;
  assign BG0_BA3_BRAM_low_we = bank_bram[3].we;
  assign BG0_BA3_BRAM_low_en = bank_bram[3].en;

  assign BG1_BA0_CTRL_AXIS_data = bank_ctrl[4].data;
  assign BG1_BA0_CTRL_AXIS_valid = bank_ctrl[4].valid;
  assign bank_ctrl[4].ready = BG1_BA0_CTRL_AXIS_ready;
  assign BG1_BA0_BRAM_low_addr = bank_bram[4].addr;
  assign BG1_BA0_BRAM_low_clk = bank_bram[4].clk;
  assign BG1_BA0_BRAM_low_dout = bank_bram[4].wdata;
  assign bank_bram[4].rdata = BG1_BA0_BRAM_low_din;
  assign BG1_BA0_BRAM_low_we = bank_bram[4].we;
  assign BG1_BA0_BRAM_low_en = bank_bram[4].en;

  assign BG1_BA1_CTRL_AXIS_data = bank_ctrl[5].data;
  assign BG1_BA1_CTRL_AXIS_valid = bank_ctrl[5].valid;
  assign bank_ctrl[5].ready = BG1_BA1_CTRL_AXIS_ready;
  assign BG1_BA1_BRAM_low_addr = bank_bram[5].addr;
  assign BG1_BA1_BRAM_low_clk = bank_bram[5].clk;
  assign BG1_BA1_BRAM_low_dout = bank_bram[5].wdata;
  assign bank_bram[5].rdata = BG1_BA1_BRAM_low_din;
  assign BG1_BA1_BRAM_low_we = bank_bram[5].we;
  assign BG1_BA1_BRAM_low_en = bank_bram[5].en;

  assign BG1_BA2_CTRL_AXIS_data = bank_ctrl[6].data;
  assign BG1_BA2_CTRL_AXIS_valid = bank_ctrl[6].valid;
  assign bank_ctrl[6].ready = BG1_BA2_CTRL_AXIS_ready;
  assign BG1_BA2_BRAM_low_addr = bank_bram[6].addr;
  assign BG1_BA2_BRAM_low_clk = bank_bram[6].clk;
  assign BG1_BA2_BRAM_low_dout = bank_bram[6].wdata;
  assign bank_bram[6].rdata = BG1_BA2_BRAM_low_din;
  assign BG1_BA2_BRAM_low_we = bank_bram[6].we;
  assign BG1_BA2_BRAM_low_en = bank_bram[6].en;

  assign BG1_BA3_CTRL_AXIS_data = bank_ctrl[7].data;
  assign BG1_BA3_CTRL_AXIS_valid = bank_ctrl[7].valid;
  assign bank_ctrl[7].ready = BG1_BA3_CTRL_AXIS_ready;
  assign BG1_BA3_BRAM_low_addr = bank_bram[7].addr;
  assign BG1_BA3_BRAM_low_clk = bank_bram[7].clk;
  assign BG1_BA3_BRAM_low_dout = bank_bram[7].wdata;
  assign bank_bram[7].rdata = BG1_BA3_BRAM_low_din;
  assign BG1_BA3_BRAM_low_we = bank_bram[7].we;
  assign BG1_BA3_BRAM_low_en = bank_bram[7].en;

  assign BG2_BA0_CTRL_AXIS_data = bank_ctrl[8].data;
  assign BG2_BA0_CTRL_AXIS_valid = bank_ctrl[8].valid;
  assign bank_ctrl[8].ready = BG2_BA0_CTRL_AXIS_ready;
  assign BG2_BA0_BRAM_low_addr = bank_bram[8].addr;
  assign BG2_BA0_BRAM_low_clk = bank_bram[8].clk;
  assign BG2_BA0_BRAM_low_dout = bank_bram[8].wdata;
  assign bank_bram[8].rdata = BG2_BA0_BRAM_low_din;
  assign BG2_BA0_BRAM_low_we = bank_bram[8].we;
  assign BG2_BA0_BRAM_low_en = bank_bram[8].en;

  assign BG2_BA1_CTRL_AXIS_data = bank_ctrl[9].data;
  assign BG2_BA1_CTRL_AXIS_valid = bank_ctrl[9].valid;
  assign bank_ctrl[9].ready = BG2_BA1_CTRL_AXIS_ready;
  assign BG2_BA1_BRAM_low_addr = bank_bram[9].addr;
  assign BG2_BA1_BRAM_low_clk = bank_bram[9].clk;
  assign BG2_BA1_BRAM_low_dout = bank_bram[9].wdata;
  assign bank_bram[9].rdata = BG2_BA1_BRAM_low_din;
  assign BG2_BA1_BRAM_low_we = bank_bram[9].we;
  assign BG2_BA1_BRAM_low_en = bank_bram[9].en;

  assign BG2_BA2_CTRL_AXIS_data = bank_ctrl[10].data;
  assign BG2_BA2_CTRL_AXIS_valid = bank_ctrl[10].valid;
  assign bank_ctrl[10].ready = BG2_BA2_CTRL_AXIS_ready;
  assign BG2_BA2_BRAM_low_addr = bank_bram[10].addr;
  assign BG2_BA2_BRAM_low_clk = bank_bram[10].clk;
  assign BG2_BA2_BRAM_low_dout = bank_bram[10].wdata;
  assign bank_bram[10].rdata = BG2_BA2_BRAM_low_din;
  assign BG2_BA2_BRAM_low_we = bank_bram[10].we;
  assign BG2_BA2_BRAM_low_en = bank_bram[10].en;

  assign BG2_BA3_CTRL_AXIS_data = bank_ctrl[11].data;
  assign BG2_BA3_CTRL_AXIS_valid = bank_ctrl[11].valid;
  assign bank_ctrl[11].ready = BG2_BA3_CTRL_AXIS_ready;
  assign BG2_BA3_BRAM_low_addr = bank_bram[11].addr;
  assign BG2_BA3_BRAM_low_clk = bank_bram[11].clk;
  assign BG2_BA3_BRAM_low_dout = bank_bram[11].wdata;
  assign bank_bram[11].rdata = BG2_BA3_BRAM_low_din;
  assign BG2_BA3_BRAM_low_we = bank_bram[11].we;
  assign BG2_BA3_BRAM_low_en = bank_bram[11].en;

  assign BG3_BA0_CTRL_AXIS_data = bank_ctrl[12].data;
  assign BG3_BA0_CTRL_AXIS_valid = bank_ctrl[12].valid;
  assign bank_ctrl[12].ready = BG3_BA0_CTRL_AXIS_ready;
  assign BG3_BA0_BRAM_low_addr = bank_bram[12].addr;
  assign BG3_BA0_BRAM_low_clk = bank_bram[12].clk;
  assign BG3_BA0_BRAM_low_dout = bank_bram[12].wdata;
  assign bank_bram[12].rdata = BG3_BA0_BRAM_low_din;
  assign BG3_BA0_BRAM_low_we = bank_bram[12].we;
  assign BG3_BA0_BRAM_low_en = bank_bram[12].en;

  assign BG3_BA1_CTRL_AXIS_data = bank_ctrl[13].data;
  assign BG3_BA1_CTRL_AXIS_valid = bank_ctrl[13].valid;
  assign bank_ctrl[13].ready = BG3_BA1_CTRL_AXIS_ready;
  assign BG3_BA1_BRAM_low_addr = bank_bram[13].addr;
  assign BG3_BA1_BRAM_low_clk = bank_bram[13].clk;
  assign BG3_BA1_BRAM_low_dout = bank_bram[13].wdata;
  assign bank_bram[13].rdata = BG3_BA1_BRAM_low_din;
  assign BG3_BA1_BRAM_low_we = bank_bram[13].we;
  assign BG3_BA1_BRAM_low_en = bank_bram[13].en;

  assign BG3_BA2_CTRL_AXIS_data = bank_ctrl[14].data;
  assign BG3_BA2_CTRL_AXIS_valid = bank_ctrl[14].valid;
  assign bank_ctrl[14].ready = BG3_BA2_CTRL_AXIS_ready;
  assign BG3_BA2_BRAM_low_addr = bank_bram[14].addr;
  assign BG3_BA2_BRAM_low_clk = bank_bram[14].clk;
  assign BG3_BA2_BRAM_low_dout = bank_bram[14].wdata;
  assign bank_bram[14].rdata = BG3_BA2_BRAM_low_din;
  assign BG3_BA2_BRAM_low_we = bank_bram[14].we;
  assign BG3_BA2_BRAM_low_en = bank_bram[14].en;

  assign BG3_BA3_CTRL_AXIS_data = bank_ctrl[15].data;
  assign BG3_BA3_CTRL_AXIS_valid = bank_ctrl[15].valid;
  assign bank_ctrl[15].ready = BG3_BA3_CTRL_AXIS_ready;
  assign BG3_BA3_BRAM_low_addr = bank_bram[15].addr;
  assign BG3_BA3_BRAM_low_clk = bank_bram[15].clk;
  assign BG3_BA3_BRAM_low_dout = bank_bram[15].wdata;
  assign bank_bram[15].rdata = BG3_BA3_BRAM_low_din;
  assign BG3_BA3_BRAM_low_we = bank_bram[15].we;
  assign BG3_BA3_BRAM_low_en = bank_bram[15].en;

  emulator_top_core u_core (
    .clk(clk),
    .rstn(rstn),
    .lp_subch_phy(lp_subch_phy),
    .bank_ctrl(bank_ctrl),
    .bank_bram(bank_bram)
  );
endmodule
