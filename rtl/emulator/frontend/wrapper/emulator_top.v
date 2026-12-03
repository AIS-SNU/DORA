`timescale 1ns / 1ps

// Emulator Top module
// Target operating frequency: 100MHz

module emulator_top #(
    parameter PS_IDX = 0,  // Pseudo channel offset, [32:28]
    parameter BRAM_BUFF_KB = 2,  // Size of bram buffer
    parameter AXIS_DATA_WIDTH = 72,  // Axis control signal width (9B)
    parameter DATA_WIDTH = 256,  // Data width, 256bit fixed
    parameter BURST_BEATS = 64,
    parameter BRAM_ADDR_WIDTH = $clog2(BURST_BEATS),  // Bram address width
    parameter BURST_LENGTH = 16,  // AXI3 maximum burst length
    parameter BURST_NUM = BURST_BEATS / BURST_LENGTH,  // # of burst request required
    parameter REQ_CNT_WIDTH = $clog2(BURST_NUM),
    parameter BURST_CNT_WIDTH = BRAM_ADDR_WIDTH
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
    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA0_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG0_BA0_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA0_BRAM_low CLK" *)
    output                       BG0_BA0_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA0_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG0_BA0_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA0_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG0_BA0_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA0_BRAM_low WE" *)
    output                       BG0_BA0_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA0_BRAM_low EN" *)
    output                       BG0_BA0_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA1_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG0_BA1_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA1_BRAM_low CLK" *)
    output                       BG0_BA1_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA1_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG0_BA1_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA1_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG0_BA1_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA1_BRAM_low WE" *)
    output                       BG0_BA1_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA1_BRAM_low EN" *)
    output                       BG0_BA1_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA2_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG0_BA2_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA2_BRAM_low CLK" *)
    output                       BG0_BA2_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA2_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG0_BA2_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA2_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG0_BA2_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA2_BRAM_low WE" *)
    output                       BG0_BA2_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA2_BRAM_low EN" *)
    output                       BG0_BA2_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA3_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG0_BA3_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA3_BRAM_low CLK" *)
    output                       BG0_BA3_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA3_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG0_BA3_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA3_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG0_BA3_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA3_BRAM_low WE" *)
    output                       BG0_BA3_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG0_BA3_BRAM_low EN" *)
    output                       BG0_BA3_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA0_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG1_BA0_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA0_BRAM_low CLK" *)
    output                       BG1_BA0_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA0_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG1_BA0_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA0_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG1_BA0_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA0_BRAM_low WE" *)
    output                       BG1_BA0_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA0_BRAM_low EN" *)
    output                       BG1_BA0_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA1_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG1_BA1_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA1_BRAM_low CLK" *)
    output                       BG1_BA1_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA1_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG1_BA1_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA1_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG1_BA1_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA1_BRAM_low WE" *)
    output                       BG1_BA1_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA1_BRAM_low EN" *)
    output                       BG1_BA1_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA2_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG1_BA2_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA2_BRAM_low CLK" *)
    output                       BG1_BA2_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA2_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG1_BA2_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA2_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG1_BA2_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA2_BRAM_low WE" *)
    output                       BG1_BA2_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA2_BRAM_low EN" *)
    output                       BG1_BA2_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA3_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG1_BA3_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA3_BRAM_low CLK" *)
    output                       BG1_BA3_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA3_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG1_BA3_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA3_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG1_BA3_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA3_BRAM_low WE" *)
    output                       BG1_BA3_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG1_BA3_BRAM_low EN" *)
    output                       BG1_BA3_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA0_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG2_BA0_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA0_BRAM_low CLK" *)
    output                       BG2_BA0_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA0_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG2_BA0_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA0_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG2_BA0_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA0_BRAM_low WE" *)
    output                       BG2_BA0_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA0_BRAM_low EN" *)
    output                       BG2_BA0_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA1_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG2_BA1_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA1_BRAM_low CLK" *)
    output                       BG2_BA1_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA1_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG2_BA1_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA1_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG2_BA1_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA1_BRAM_low WE" *)
    output                       BG2_BA1_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA1_BRAM_low EN" *)
    output                       BG2_BA1_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA2_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG2_BA2_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA2_BRAM_low CLK" *)
    output                       BG2_BA2_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA2_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG2_BA2_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA2_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG2_BA2_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA2_BRAM_low WE" *)
    output                       BG2_BA2_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA2_BRAM_low EN" *)
    output                       BG2_BA2_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA3_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG2_BA3_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA3_BRAM_low CLK" *)
    output                       BG2_BA3_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA3_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG2_BA3_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA3_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG2_BA3_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA3_BRAM_low WE" *)
    output                       BG2_BA3_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG2_BA3_BRAM_low EN" *)
    output                       BG2_BA3_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA0_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG3_BA0_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA0_BRAM_low CLK" *)
    output                       BG3_BA0_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA0_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG3_BA0_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA0_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG3_BA0_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA0_BRAM_low WE" *)
    output                       BG3_BA0_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA0_BRAM_low EN" *)
    output                       BG3_BA0_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA1_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG3_BA1_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA1_BRAM_low CLK" *)
    output                       BG3_BA1_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA1_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG3_BA1_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA1_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG3_BA1_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA1_BRAM_low WE" *)
    output                       BG3_BA1_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA1_BRAM_low EN" *)
    output                       BG3_BA1_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA2_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG3_BA2_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA2_BRAM_low CLK" *)
    output                       BG3_BA2_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA2_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG3_BA2_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA2_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG3_BA2_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA2_BRAM_low WE" *)
    output                       BG3_BA2_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA2_BRAM_low EN" *)
    output                       BG3_BA2_BRAM_low_en,

    (* X_INTERFACE_MODE = "Master" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA3_BRAM_low ADDR" *)
    output [BRAM_ADDR_WIDTH-1:0] BG3_BA3_BRAM_low_addr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA3_BRAM_low CLK" *)
    output                       BG3_BA3_BRAM_low_clk,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA3_BRAM_low DIN" *)
    output [DATA_WIDTH-1:0]      BG3_BA3_BRAM_low_dout,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA3_BRAM_low DOUT" *)
    input [DATA_WIDTH-1:0]       BG3_BA3_BRAM_low_din,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA3_BRAM_low WE" *)
    output                       BG3_BA3_BRAM_low_we,
    (* X_INTERFACE_INFO = "xilinx.com:interface:bram:1.0 BG3_BA3_BRAM_low EN" *)
    output                       BG3_BA3_BRAM_low_en,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA0_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG0_BA0_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA0_CTRL_AXIS TREADY" *)
    input                        BG0_BA0_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA0_CTRL_AXIS TVALID" *)
    output                       BG0_BA0_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA1_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG0_BA1_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA1_CTRL_AXIS TREADY" *)
    input                        BG0_BA1_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA1_CTRL_AXIS TVALID" *)
    output                       BG0_BA1_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA2_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG0_BA2_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA2_CTRL_AXIS TREADY" *)
    input                        BG0_BA2_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA2_CTRL_AXIS TVALID" *)
    output                       BG0_BA2_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA3_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG0_BA3_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA3_CTRL_AXIS TREADY" *)
    input                        BG0_BA3_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG0_BA3_CTRL_AXIS TVALID" *)
    output                       BG0_BA3_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA0_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG1_BA0_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA0_CTRL_AXIS TREADY" *)
    input                        BG1_BA0_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA0_CTRL_AXIS TVALID" *)
    output                       BG1_BA0_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA1_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG1_BA1_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA1_CTRL_AXIS TREADY" *)
    input                        BG1_BA1_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA1_CTRL_AXIS TVALID" *)
    output                       BG1_BA1_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA2_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG1_BA2_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA2_CTRL_AXIS TREADY" *)
    input                        BG1_BA2_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA2_CTRL_AXIS TVALID" *)
    output                       BG1_BA2_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA3_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG1_BA3_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA3_CTRL_AXIS TREADY" *)
    input                        BG1_BA3_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG1_BA3_CTRL_AXIS TVALID" *)
    output                       BG1_BA3_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA0_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG2_BA0_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA0_CTRL_AXIS TREADY" *)
    input                        BG2_BA0_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA0_CTRL_AXIS TVALID" *)
    output                       BG2_BA0_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA1_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG2_BA1_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA1_CTRL_AXIS TREADY" *)
    input                        BG2_BA1_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA1_CTRL_AXIS TVALID" *)
    output                       BG2_BA1_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA2_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG2_BA2_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA2_CTRL_AXIS TREADY" *)
    input                        BG2_BA2_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA2_CTRL_AXIS TVALID" *)
    output                       BG2_BA2_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA3_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG2_BA3_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA3_CTRL_AXIS TREADY" *)
    input                        BG2_BA3_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG2_BA3_CTRL_AXIS TVALID" *)
    output                       BG2_BA3_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA0_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG3_BA0_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA0_CTRL_AXIS TREADY" *)
    input                        BG3_BA0_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA0_CTRL_AXIS TVALID" *)
    output                       BG3_BA0_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA1_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG3_BA1_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA1_CTRL_AXIS TREADY" *)
    input                        BG3_BA1_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA1_CTRL_AXIS TVALID" *)
    output                       BG3_BA1_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA2_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG3_BA2_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA2_CTRL_AXIS TREADY" *)
    input                        BG3_BA2_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA2_CTRL_AXIS TVALID" *)
    output                       BG3_BA2_CTRL_AXIS_valid,

    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA3_CTRL_AXIS TDATA" *)
    output [AXIS_DATA_WIDTH-1:0] BG3_BA3_CTRL_AXIS_data,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA3_CTRL_AXIS TREADY" *)
    input                        BG3_BA3_CTRL_AXIS_ready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:axis:1.0 BG3_BA3_CTRL_AXIS TVALID" *)
    output                       BG3_BA3_CTRL_AXIS_valid
  );

  emulator_top_adapter #(
    .AXIS_DATA_WIDTH(AXIS_DATA_WIDTH),
    .DATA_WIDTH(DATA_WIDTH),
    .BRAM_ADDR_WIDTH(BRAM_ADDR_WIDTH)
  ) u_adapter (
    .clk(clk),
    .rstn(rstn),
    .LP_PHY_CS(LP_PHY_CS),
    .LP_PHY_CA_r(LP_PHY_CA_r),
    .LP_PHY_CA_f(LP_PHY_CA_f),
    .LP_PHY_DQ_in_0_r(LP_PHY_DQ_in_0_r),
    .LP_PHY_DQ_in_0_f(LP_PHY_DQ_in_0_f),
    .LP_PHY_DQ_in_1_r(LP_PHY_DQ_in_1_r),
    .LP_PHY_DQ_in_1_f(LP_PHY_DQ_in_1_f),
    .LP_PHY_DQ_out_0_r(LP_PHY_DQ_out_0_r),
    .LP_PHY_DQ_out_0_f(LP_PHY_DQ_out_0_f),
    .LP_PHY_DQ_out_1_r(LP_PHY_DQ_out_1_r),
    .LP_PHY_DQ_out_1_f(LP_PHY_DQ_out_1_f),
    .BG0_BA0_BRAM_low_addr(BG0_BA0_BRAM_low_addr),
    .BG0_BA0_BRAM_low_clk(BG0_BA0_BRAM_low_clk),
    .BG0_BA0_BRAM_low_dout(BG0_BA0_BRAM_low_dout),
    .BG0_BA0_BRAM_low_din(BG0_BA0_BRAM_low_din),
    .BG0_BA0_BRAM_low_we(BG0_BA0_BRAM_low_we),
    .BG0_BA0_BRAM_low_en(BG0_BA0_BRAM_low_en),
    .BG0_BA1_BRAM_low_addr(BG0_BA1_BRAM_low_addr),
    .BG0_BA1_BRAM_low_clk(BG0_BA1_BRAM_low_clk),
    .BG0_BA1_BRAM_low_dout(BG0_BA1_BRAM_low_dout),
    .BG0_BA1_BRAM_low_din(BG0_BA1_BRAM_low_din),
    .BG0_BA1_BRAM_low_we(BG0_BA1_BRAM_low_we),
    .BG0_BA1_BRAM_low_en(BG0_BA1_BRAM_low_en),
    .BG0_BA2_BRAM_low_addr(BG0_BA2_BRAM_low_addr),
    .BG0_BA2_BRAM_low_clk(BG0_BA2_BRAM_low_clk),
    .BG0_BA2_BRAM_low_dout(BG0_BA2_BRAM_low_dout),
    .BG0_BA2_BRAM_low_din(BG0_BA2_BRAM_low_din),
    .BG0_BA2_BRAM_low_we(BG0_BA2_BRAM_low_we),
    .BG0_BA2_BRAM_low_en(BG0_BA2_BRAM_low_en),
    .BG0_BA3_BRAM_low_addr(BG0_BA3_BRAM_low_addr),
    .BG0_BA3_BRAM_low_clk(BG0_BA3_BRAM_low_clk),
    .BG0_BA3_BRAM_low_dout(BG0_BA3_BRAM_low_dout),
    .BG0_BA3_BRAM_low_din(BG0_BA3_BRAM_low_din),
    .BG0_BA3_BRAM_low_we(BG0_BA3_BRAM_low_we),
    .BG0_BA3_BRAM_low_en(BG0_BA3_BRAM_low_en),
    .BG1_BA0_BRAM_low_addr(BG1_BA0_BRAM_low_addr),
    .BG1_BA0_BRAM_low_clk(BG1_BA0_BRAM_low_clk),
    .BG1_BA0_BRAM_low_dout(BG1_BA0_BRAM_low_dout),
    .BG1_BA0_BRAM_low_din(BG1_BA0_BRAM_low_din),
    .BG1_BA0_BRAM_low_we(BG1_BA0_BRAM_low_we),
    .BG1_BA0_BRAM_low_en(BG1_BA0_BRAM_low_en),
    .BG1_BA1_BRAM_low_addr(BG1_BA1_BRAM_low_addr),
    .BG1_BA1_BRAM_low_clk(BG1_BA1_BRAM_low_clk),
    .BG1_BA1_BRAM_low_dout(BG1_BA1_BRAM_low_dout),
    .BG1_BA1_BRAM_low_din(BG1_BA1_BRAM_low_din),
    .BG1_BA1_BRAM_low_we(BG1_BA1_BRAM_low_we),
    .BG1_BA1_BRAM_low_en(BG1_BA1_BRAM_low_en),
    .BG1_BA2_BRAM_low_addr(BG1_BA2_BRAM_low_addr),
    .BG1_BA2_BRAM_low_clk(BG1_BA2_BRAM_low_clk),
    .BG1_BA2_BRAM_low_dout(BG1_BA2_BRAM_low_dout),
    .BG1_BA2_BRAM_low_din(BG1_BA2_BRAM_low_din),
    .BG1_BA2_BRAM_low_we(BG1_BA2_BRAM_low_we),
    .BG1_BA2_BRAM_low_en(BG1_BA2_BRAM_low_en),
    .BG1_BA3_BRAM_low_addr(BG1_BA3_BRAM_low_addr),
    .BG1_BA3_BRAM_low_clk(BG1_BA3_BRAM_low_clk),
    .BG1_BA3_BRAM_low_dout(BG1_BA3_BRAM_low_dout),
    .BG1_BA3_BRAM_low_din(BG1_BA3_BRAM_low_din),
    .BG1_BA3_BRAM_low_we(BG1_BA3_BRAM_low_we),
    .BG1_BA3_BRAM_low_en(BG1_BA3_BRAM_low_en),
    .BG2_BA0_BRAM_low_addr(BG2_BA0_BRAM_low_addr),
    .BG2_BA0_BRAM_low_clk(BG2_BA0_BRAM_low_clk),
    .BG2_BA0_BRAM_low_dout(BG2_BA0_BRAM_low_dout),
    .BG2_BA0_BRAM_low_din(BG2_BA0_BRAM_low_din),
    .BG2_BA0_BRAM_low_we(BG2_BA0_BRAM_low_we),
    .BG2_BA0_BRAM_low_en(BG2_BA0_BRAM_low_en),
    .BG2_BA1_BRAM_low_addr(BG2_BA1_BRAM_low_addr),
    .BG2_BA1_BRAM_low_clk(BG2_BA1_BRAM_low_clk),
    .BG2_BA1_BRAM_low_dout(BG2_BA1_BRAM_low_dout),
    .BG2_BA1_BRAM_low_din(BG2_BA1_BRAM_low_din),
    .BG2_BA1_BRAM_low_we(BG2_BA1_BRAM_low_we),
    .BG2_BA1_BRAM_low_en(BG2_BA1_BRAM_low_en),
    .BG2_BA2_BRAM_low_addr(BG2_BA2_BRAM_low_addr),
    .BG2_BA2_BRAM_low_clk(BG2_BA2_BRAM_low_clk),
    .BG2_BA2_BRAM_low_dout(BG2_BA2_BRAM_low_dout),
    .BG2_BA2_BRAM_low_din(BG2_BA2_BRAM_low_din),
    .BG2_BA2_BRAM_low_we(BG2_BA2_BRAM_low_we),
    .BG2_BA2_BRAM_low_en(BG2_BA2_BRAM_low_en),
    .BG2_BA3_BRAM_low_addr(BG2_BA3_BRAM_low_addr),
    .BG2_BA3_BRAM_low_clk(BG2_BA3_BRAM_low_clk),
    .BG2_BA3_BRAM_low_dout(BG2_BA3_BRAM_low_dout),
    .BG2_BA3_BRAM_low_din(BG2_BA3_BRAM_low_din),
    .BG2_BA3_BRAM_low_we(BG2_BA3_BRAM_low_we),
    .BG2_BA3_BRAM_low_en(BG2_BA3_BRAM_low_en),
    .BG3_BA0_BRAM_low_addr(BG3_BA0_BRAM_low_addr),
    .BG3_BA0_BRAM_low_clk(BG3_BA0_BRAM_low_clk),
    .BG3_BA0_BRAM_low_dout(BG3_BA0_BRAM_low_dout),
    .BG3_BA0_BRAM_low_din(BG3_BA0_BRAM_low_din),
    .BG3_BA0_BRAM_low_we(BG3_BA0_BRAM_low_we),
    .BG3_BA0_BRAM_low_en(BG3_BA0_BRAM_low_en),
    .BG3_BA1_BRAM_low_addr(BG3_BA1_BRAM_low_addr),
    .BG3_BA1_BRAM_low_clk(BG3_BA1_BRAM_low_clk),
    .BG3_BA1_BRAM_low_dout(BG3_BA1_BRAM_low_dout),
    .BG3_BA1_BRAM_low_din(BG3_BA1_BRAM_low_din),
    .BG3_BA1_BRAM_low_we(BG3_BA1_BRAM_low_we),
    .BG3_BA1_BRAM_low_en(BG3_BA1_BRAM_low_en),
    .BG3_BA2_BRAM_low_addr(BG3_BA2_BRAM_low_addr),
    .BG3_BA2_BRAM_low_clk(BG3_BA2_BRAM_low_clk),
    .BG3_BA2_BRAM_low_dout(BG3_BA2_BRAM_low_dout),
    .BG3_BA2_BRAM_low_din(BG3_BA2_BRAM_low_din),
    .BG3_BA2_BRAM_low_we(BG3_BA2_BRAM_low_we),
    .BG3_BA2_BRAM_low_en(BG3_BA2_BRAM_low_en),
    .BG3_BA3_BRAM_low_addr(BG3_BA3_BRAM_low_addr),
    .BG3_BA3_BRAM_low_clk(BG3_BA3_BRAM_low_clk),
    .BG3_BA3_BRAM_low_dout(BG3_BA3_BRAM_low_dout),
    .BG3_BA3_BRAM_low_din(BG3_BA3_BRAM_low_din),
    .BG3_BA3_BRAM_low_we(BG3_BA3_BRAM_low_we),
    .BG3_BA3_BRAM_low_en(BG3_BA3_BRAM_low_en),
    .BG0_BA0_CTRL_AXIS_data(BG0_BA0_CTRL_AXIS_data),
    .BG0_BA0_CTRL_AXIS_ready(BG0_BA0_CTRL_AXIS_ready),
    .BG0_BA0_CTRL_AXIS_valid(BG0_BA0_CTRL_AXIS_valid),
    .BG0_BA1_CTRL_AXIS_data(BG0_BA1_CTRL_AXIS_data),
    .BG0_BA1_CTRL_AXIS_ready(BG0_BA1_CTRL_AXIS_ready),
    .BG0_BA1_CTRL_AXIS_valid(BG0_BA1_CTRL_AXIS_valid),
    .BG0_BA2_CTRL_AXIS_data(BG0_BA2_CTRL_AXIS_data),
    .BG0_BA2_CTRL_AXIS_ready(BG0_BA2_CTRL_AXIS_ready),
    .BG0_BA2_CTRL_AXIS_valid(BG0_BA2_CTRL_AXIS_valid),
    .BG0_BA3_CTRL_AXIS_data(BG0_BA3_CTRL_AXIS_data),
    .BG0_BA3_CTRL_AXIS_ready(BG0_BA3_CTRL_AXIS_ready),
    .BG0_BA3_CTRL_AXIS_valid(BG0_BA3_CTRL_AXIS_valid),
    .BG1_BA0_CTRL_AXIS_data(BG1_BA0_CTRL_AXIS_data),
    .BG1_BA0_CTRL_AXIS_ready(BG1_BA0_CTRL_AXIS_ready),
    .BG1_BA0_CTRL_AXIS_valid(BG1_BA0_CTRL_AXIS_valid),
    .BG1_BA1_CTRL_AXIS_data(BG1_BA1_CTRL_AXIS_data),
    .BG1_BA1_CTRL_AXIS_ready(BG1_BA1_CTRL_AXIS_ready),
    .BG1_BA1_CTRL_AXIS_valid(BG1_BA1_CTRL_AXIS_valid),
    .BG1_BA2_CTRL_AXIS_data(BG1_BA2_CTRL_AXIS_data),
    .BG1_BA2_CTRL_AXIS_ready(BG1_BA2_CTRL_AXIS_ready),
    .BG1_BA2_CTRL_AXIS_valid(BG1_BA2_CTRL_AXIS_valid),
    .BG1_BA3_CTRL_AXIS_data(BG1_BA3_CTRL_AXIS_data),
    .BG1_BA3_CTRL_AXIS_ready(BG1_BA3_CTRL_AXIS_ready),
    .BG1_BA3_CTRL_AXIS_valid(BG1_BA3_CTRL_AXIS_valid),
    .BG2_BA0_CTRL_AXIS_data(BG2_BA0_CTRL_AXIS_data),
    .BG2_BA0_CTRL_AXIS_ready(BG2_BA0_CTRL_AXIS_ready),
    .BG2_BA0_CTRL_AXIS_valid(BG2_BA0_CTRL_AXIS_valid),
    .BG2_BA1_CTRL_AXIS_data(BG2_BA1_CTRL_AXIS_data),
    .BG2_BA1_CTRL_AXIS_ready(BG2_BA1_CTRL_AXIS_ready),
    .BG2_BA1_CTRL_AXIS_valid(BG2_BA1_CTRL_AXIS_valid),
    .BG2_BA2_CTRL_AXIS_data(BG2_BA2_CTRL_AXIS_data),
    .BG2_BA2_CTRL_AXIS_ready(BG2_BA2_CTRL_AXIS_ready),
    .BG2_BA2_CTRL_AXIS_valid(BG2_BA2_CTRL_AXIS_valid),
    .BG2_BA3_CTRL_AXIS_data(BG2_BA3_CTRL_AXIS_data),
    .BG2_BA3_CTRL_AXIS_ready(BG2_BA3_CTRL_AXIS_ready),
    .BG2_BA3_CTRL_AXIS_valid(BG2_BA3_CTRL_AXIS_valid),
    .BG3_BA0_CTRL_AXIS_data(BG3_BA0_CTRL_AXIS_data),
    .BG3_BA0_CTRL_AXIS_ready(BG3_BA0_CTRL_AXIS_ready),
    .BG3_BA0_CTRL_AXIS_valid(BG3_BA0_CTRL_AXIS_valid),
    .BG3_BA1_CTRL_AXIS_data(BG3_BA1_CTRL_AXIS_data),
    .BG3_BA1_CTRL_AXIS_ready(BG3_BA1_CTRL_AXIS_ready),
    .BG3_BA1_CTRL_AXIS_valid(BG3_BA1_CTRL_AXIS_valid),
    .BG3_BA2_CTRL_AXIS_data(BG3_BA2_CTRL_AXIS_data),
    .BG3_BA2_CTRL_AXIS_ready(BG3_BA2_CTRL_AXIS_ready),
    .BG3_BA2_CTRL_AXIS_valid(BG3_BA2_CTRL_AXIS_valid),
    .BG3_BA3_CTRL_AXIS_data(BG3_BA3_CTRL_AXIS_data),
    .BG3_BA3_CTRL_AXIS_ready(BG3_BA3_CTRL_AXIS_ready),
    .BG3_BA3_CTRL_AXIS_valid(BG3_BA3_CTRL_AXIS_valid)
  );
endmodule
