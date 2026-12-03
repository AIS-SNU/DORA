`timescale 1ns / 1ps

`define EMULATOR_CH_BANK_PORTS(BANK) \
    (* X_INTERFACE_MODE = "Master" *) \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:bram:1.0 BANK``_BRAM_low ADDR`" *) \
    output [BRAM_ADDR_WIDTH-1:0] BANK``_BRAM_low_addr, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:bram:1.0 BANK``_BRAM_low CLK`" *) \
    output                       BANK``_BRAM_low_clk, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:bram:1.0 BANK``_BRAM_low DIN`" *) \
    output [DATA_WIDTH-1:0]      BANK``_BRAM_low_dout, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:bram:1.0 BANK``_BRAM_low DOUT`" *) \
    input [DATA_WIDTH-1:0]       BANK``_BRAM_low_din, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:bram:1.0 BANK``_BRAM_low WE`" *) \
    output                       BANK``_BRAM_low_we, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:bram:1.0 BANK``_BRAM_low EN`" *) \
    output                       BANK``_BRAM_low_en, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:axis:1.0 BANK``_CTRL_AXIS TDATA`" *) \
    output [AXIS_DATA_WIDTH-1:0] BANK``_CTRL_AXIS_data, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:axis:1.0 BANK``_CTRL_AXIS TREADY`" *) \
    input                        BANK``_CTRL_AXIS_ready, \
    (* X_INTERFACE_INFO = `"xilinx.com:interface:axis:1.0 BANK``_CTRL_AXIS TVALID`" *) \
    output                       BANK``_CTRL_AXIS_valid

`define EMULATOR_CH_BANK_CONNECTIONS(BANK, CHANNEL_BANK) \
    .BANK``_BRAM_low_addr(CHANNEL_BANK``_BRAM_low_addr), \
    .BANK``_BRAM_low_clk(CHANNEL_BANK``_BRAM_low_clk), \
    .BANK``_BRAM_low_dout(CHANNEL_BANK``_BRAM_low_dout), \
    .BANK``_BRAM_low_din(CHANNEL_BANK``_BRAM_low_din), \
    .BANK``_BRAM_low_we(CHANNEL_BANK``_BRAM_low_we), \
    .BANK``_BRAM_low_en(CHANNEL_BANK``_BRAM_low_en), \
    .BANK``_CTRL_AXIS_data(CHANNEL_BANK``_CTRL_AXIS_data), \
    .BANK``_CTRL_AXIS_ready(CHANNEL_BANK``_CTRL_AXIS_ready), \
    .BANK``_CTRL_AXIS_valid(CHANNEL_BANK``_CTRL_AXIS_valid)

module emulator_ch_top #(
    parameter AXIS_DATA_WIDTH = 72,
    parameter DATA_WIDTH = 256,
    parameter BRAM_ADDR_WIDTH = 6
  )(
    input clk,
    input rstn,

    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CS" *)
    input         LP_CH0_PHY_CS,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CA_R" *)
    input  [3:0]  LP_CH0_PHY_CA_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_CA_F" *)
    input  [3:0]  LP_CH0_PHY_CA_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_0_R" *)
    output [11:0] LP_CH0_PHY_DQ_in_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_0_F" *)
    output [11:0] LP_CH0_PHY_DQ_in_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_1_R" *)
    output [11:0] LP_CH0_PHY_DQ_in_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_IN_1_F" *)
    output [11:0] LP_CH0_PHY_DQ_in_1_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_0_R" *)
    input  [11:0] LP_CH0_PHY_DQ_out_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_0_F" *)
    input  [11:0] LP_CH0_PHY_DQ_out_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_1_R" *)
    input  [11:0] LP_CH0_PHY_DQ_out_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH0_DQ_OUT_1_F" *)
    input  [11:0] LP_CH0_PHY_DQ_out_1_f,

    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CS" *)
    input         LP_CH1_PHY_CS,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CA_R" *)
    input  [3:0]  LP_CH1_PHY_CA_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_CA_F" *)
    input  [3:0]  LP_CH1_PHY_CA_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_0_R" *)
    output [11:0] LP_CH1_PHY_DQ_in_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_0_F" *)
    output [11:0] LP_CH1_PHY_DQ_in_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_1_R" *)
    output [11:0] LP_CH1_PHY_DQ_in_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_IN_1_F" *)
    output [11:0] LP_CH1_PHY_DQ_in_1_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_0_R" *)
    input  [11:0] LP_CH1_PHY_DQ_out_0_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_0_F" *)
    input  [11:0] LP_CH1_PHY_DQ_out_0_f,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_1_R" *)
    input  [11:0] LP_CH1_PHY_DQ_out_1_r,
    (* X_INTERFACE_INFO = "dora.org:interface:lpddr6_phy:1.0 LPDDR6_PHY SUBCH1_DQ_OUT_1_F" *)
    input  [11:0] LP_CH1_PHY_DQ_out_1_f,

    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG0_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG0_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG0_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG0_BA3),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG1_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG1_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG1_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG1_BA3),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG2_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG2_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG2_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG2_BA3),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG3_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG3_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG3_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH0_BG3_BA3),

    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG0_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG0_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG0_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG0_BA3),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG1_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG1_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG1_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG1_BA3),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG2_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG2_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG2_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG2_BA3),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG3_BA0),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG3_BA1),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG3_BA2),
    `EMULATOR_CH_BANK_PORTS(SUBCH1_BG3_BA3)
  );

  emulator_top #(
    .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
    .DATA_WIDTH(DATA_WIDTH),
    .BRAM_ADDR_WIDTH(BRAM_ADDR_WIDTH)
  ) u_subch0 (
    .clk(clk),
    .rstn(rstn),
    .LP_PHY_CS(LP_CH0_PHY_CS),
    .LP_PHY_CA_r(LP_CH0_PHY_CA_r),
    .LP_PHY_CA_f(LP_CH0_PHY_CA_f),
    .LP_PHY_DQ_in_0_r(LP_CH0_PHY_DQ_in_0_r),
    .LP_PHY_DQ_in_0_f(LP_CH0_PHY_DQ_in_0_f),
    .LP_PHY_DQ_in_1_r(LP_CH0_PHY_DQ_in_1_r),
    .LP_PHY_DQ_in_1_f(LP_CH0_PHY_DQ_in_1_f),
    .LP_PHY_DQ_out_0_r(LP_CH0_PHY_DQ_out_0_r),
    .LP_PHY_DQ_out_0_f(LP_CH0_PHY_DQ_out_0_f),
    .LP_PHY_DQ_out_1_r(LP_CH0_PHY_DQ_out_1_r),
    .LP_PHY_DQ_out_1_f(LP_CH0_PHY_DQ_out_1_f),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA0, SUBCH0_BG0_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA1, SUBCH0_BG0_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA2, SUBCH0_BG0_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA3, SUBCH0_BG0_BA3),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA0, SUBCH0_BG1_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA1, SUBCH0_BG1_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA2, SUBCH0_BG1_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA3, SUBCH0_BG1_BA3),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA0, SUBCH0_BG2_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA1, SUBCH0_BG2_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA2, SUBCH0_BG2_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA3, SUBCH0_BG2_BA3),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA0, SUBCH0_BG3_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA1, SUBCH0_BG3_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA2, SUBCH0_BG3_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA3, SUBCH0_BG3_BA3)
  );

  emulator_top #(
    .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
    .DATA_WIDTH(DATA_WIDTH),
    .BRAM_ADDR_WIDTH(BRAM_ADDR_WIDTH)
  ) u_subch1 (
    .clk(clk),
    .rstn(rstn),
    .LP_PHY_CS(LP_CH1_PHY_CS),
    .LP_PHY_CA_r(LP_CH1_PHY_CA_r),
    .LP_PHY_CA_f(LP_CH1_PHY_CA_f),
    .LP_PHY_DQ_in_0_r(LP_CH1_PHY_DQ_in_0_r),
    .LP_PHY_DQ_in_0_f(LP_CH1_PHY_DQ_in_0_f),
    .LP_PHY_DQ_in_1_r(LP_CH1_PHY_DQ_in_1_r),
    .LP_PHY_DQ_in_1_f(LP_CH1_PHY_DQ_in_1_f),
    .LP_PHY_DQ_out_0_r(LP_CH1_PHY_DQ_out_0_r),
    .LP_PHY_DQ_out_0_f(LP_CH1_PHY_DQ_out_0_f),
    .LP_PHY_DQ_out_1_r(LP_CH1_PHY_DQ_out_1_r),
    .LP_PHY_DQ_out_1_f(LP_CH1_PHY_DQ_out_1_f),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA0, SUBCH1_BG0_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA1, SUBCH1_BG0_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA2, SUBCH1_BG0_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG0_BA3, SUBCH1_BG0_BA3),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA0, SUBCH1_BG1_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA1, SUBCH1_BG1_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA2, SUBCH1_BG1_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG1_BA3, SUBCH1_BG1_BA3),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA0, SUBCH1_BG2_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA1, SUBCH1_BG2_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA2, SUBCH1_BG2_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG2_BA3, SUBCH1_BG2_BA3),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA0, SUBCH1_BG3_BA0),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA1, SUBCH1_BG3_BA1),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA2, SUBCH1_BG3_BA2),
    `EMULATOR_CH_BANK_CONNECTIONS(BG3_BA3, SUBCH1_BG3_BA3)
  );
endmodule

`undef EMULATOR_CH_BANK_CONNECTIONS
`undef EMULATOR_CH_BANK_PORTS
