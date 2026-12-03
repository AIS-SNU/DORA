`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Bank Data module
// Target operating frequency: 100MHz
// Read data 2 cycle delay

module bank_data #(
    parameter int AXIS_DATA_WIDTH = 72,  // Axis control signal width (9B)
    parameter int DATA_WIDTH = 256,  // Data width, 256bit fixed
    parameter int BURST_BEATS = 64,
    parameter int BRAM_ADDR_WIDTH = $clog2(BURST_BEATS)  // Bram address width
  )(
    // System signals
    input                       clk,
    input                       rstn,

    // Bank I/O singals
    input                       i_act,  // Activation
    input [`ROW_ADDR_WIDTH-1:0] i_row_addr,  // Row address
    input                       i_pre,  // Precharge, save data to HBM signal for emulation, r/w means auto precharge
    input                       i_rd,  // Read
    input                       i_wr,  // Write
    input [5:0]                 i_col_addr,  // Column address

    // Data bus
    // 12bitx2*2 data width for single CK
    input [47:0]                i_data,
    output [47:0]               o_data,
    output                      o_data_valid,

    // Control signals to bank_tile_handler modules (send as axis)
    /*
     *
     *  [AXIS_DATA_WIDTH-1:AXIS_DATA_WIDTH-1] : init_hbm2bram
     *  [AXIS_DATA_WIDTH-2:AXIS_DATA_WIDTH-2] : init_bram2hbm
     *  If hbm2bram or bram2hbm:
     *    [ `ROW_ADDR_WIDTH-1:             0] : row_addr
     *  else:
     *    [ `COL_WIDTH-1:                  0] : column write bitmap
     */
    ctrl_axis_if.sender         bank_ctrl,
    bram_if.master              bank_bram
  );

  //----------- Main FSM states ---------------------------------------------------------------------
  typedef enum logic [3:0] {
    IDLE = 4'd0,
    IDLE_OPEN = 4'd1,
    ACT = 4'd2,
    RD_WAIT = 4'd3,  // Read wait
    RD = 4'd4,  // Read, first data out
    RD_BURST = 4'd5,  // Read data out
    WR_BURST = 4'd6,  // Write, supports MWR
    WR = 4'd7,  // Write, supports MWR
    PRE = 4'd8  // Precharge
  } bank_state_t;

  bank_state_t state, n_state;

  // Row address status register
  logic [`ROW_ADDR_WIDTH-1:0] r_row_addr;
  logic [`ROW_ADDR_WIDTH-1:0] n_row_addr;

  // Column address status register
  logic [5:0] r_col_addr;
  logic [5:0] n_col_addr;

  // Precharge status register
  logic r_pre;
  logic n_pre;

  // Burst counter
  logic [3:0] r_burst_cnt;
  logic [3:0] n_burst_cnt;

  //----------- Command Delay ---------------------------------------------------------------------
  // Read latency is applied at the channel DQ pipeline. bank_data does not
  // use a second read-delay parameter
  localparam WR_DELAY = `WL - 2;

  logic w_wr;
  logic [5:0] w_wr_col_addr;
  logic [WR_DELAY-1:0] r_delay_wr;
  logic [WR_DELAY*6-1:0] r_delay_wr_col_addr;

  assign w_wr = r_delay_wr[WR_DELAY-1];
  assign w_wr_col_addr = r_delay_wr_col_addr[(WR_DELAY-1)*6+:6];

  always_ff @(posedge clk) begin
    if (~rstn) begin
      r_delay_wr <= 0;
      r_delay_wr_col_addr <= 0;
    end
    else begin
      r_delay_wr <= {r_delay_wr[WR_DELAY-2:0], i_wr};
      r_delay_wr_col_addr <= {r_delay_wr_col_addr[(WR_DELAY-1)*6-1:0], i_col_addr};
    end
  end

  //----------- Data buffer ---------------------------------------------------------------------
  logic [DATA_WIDTH-1:0] r_data;
  logic [DATA_WIDTH-1:0] n_data;

  //----------- Write Status bitmap ---------------------------------------------------------------------
  logic [`COL_WIDTH-1:0] r_wr_bit_stat;
  logic [`COL_WIDTH-1:0] n_wr_bit_stat;
  logic r_do_bit_send;
  logic n_do_bit_send;

  //----------- Output buffer ---------------------------------------------------------------------
  logic [47:0] r_o_data;
  logic [47:0] n_o_data;
  logic r_o_data_valid;
  logic n_o_data_valid;

  assign o_data = r_o_data;
  assign o_data_valid = r_o_data_valid;

  //----------- Bank Tile CTRL signals ---------------------------------------------------------------------
  logic [AXIS_DATA_WIDTH-1:0] r_ba_ctrl_axis_data;
  logic r_ba_ctrl_axis_valid;
  logic [AXIS_DATA_WIDTH-1:0] n_ba_ctrl_axis_data;
  logic n_ba_ctrl_axis_valid;
  logic w_ctrl_axis_handshake;
  logic w_ctrl_axis_slot_open;

  assign w_ctrl_axis_handshake = bank_ctrl.valid & bank_ctrl.ready;
  assign w_ctrl_axis_slot_open = !r_ba_ctrl_axis_valid | w_ctrl_axis_handshake;
  assign bank_ctrl.data = r_ba_ctrl_axis_data;
  assign bank_ctrl.valid = r_ba_ctrl_axis_valid;

  //----------- BRAM signals ---------------------------------------------------------------------
  logic [BRAM_ADDR_WIDTH-1:0] r_ba_bram_addr;
  logic [DATA_WIDTH-1:0] r_ba_bram_dout;
  logic r_ba_bram_we;
  logic r_ba_bram_en;
  logic [BRAM_ADDR_WIDTH-1:0] n_ba_bram_addr;
  logic [DATA_WIDTH-1:0] n_ba_bram_dout;
  logic n_ba_bram_we;
  logic n_ba_bram_en;
  logic [DATA_WIDTH-1:0] w_ba_bram_din;

  assign bank_bram.addr = r_ba_bram_addr;
  assign bank_bram.clk = clk;
  assign bank_bram.wdata = r_ba_bram_dout;
  assign bank_bram.we = r_ba_bram_we;
  assign bank_bram.en = r_ba_bram_en;
  assign w_ba_bram_din = bank_bram.rdata;

  //----------- Main FSM ---------------------------------------------------------------------
  always_comb begin
    n_state = state;
    n_data = r_data;
    n_col_addr = r_col_addr;
    n_row_addr = r_row_addr;
    n_pre = r_pre;
    n_o_data = 0;
    n_ba_ctrl_axis_data = r_ba_ctrl_axis_data;
    n_ba_ctrl_axis_valid = r_ba_ctrl_axis_valid;
    if (w_ctrl_axis_handshake) begin
      n_ba_ctrl_axis_data = 0;
      n_ba_ctrl_axis_valid = 1'b0;
    end
    n_ba_bram_addr = 0;
    n_ba_bram_dout = 0;
    n_ba_bram_we = 0;
    n_ba_bram_en = 0;
    n_o_data_valid = 0;
    n_burst_cnt = 0;
    n_do_bit_send = r_do_bit_send;
    n_wr_bit_stat = r_wr_bit_stat;
    // Handling the short tRCDw
    if (i_wr) begin
      n_wr_bit_stat = n_wr_bit_stat | (`COL_WIDTH'h1 << i_col_addr);
      n_do_bit_send = 1'b1;
    end
    case (state)
      IDLE: begin
        n_row_addr = i_row_addr;
        if (i_act) begin  // Row activation
          n_state = ACT;
          if (w_ctrl_axis_slot_open) begin
            n_ba_ctrl_axis_data = '0;
            n_ba_ctrl_axis_data[`ROW_ADDR_WIDTH-1:0] = n_row_addr;
            n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-1] = 1'b1;
            n_ba_ctrl_axis_valid = 1'b1;
          end
        end
      end
      IDLE_OPEN: begin
        if (i_rd) begin
          n_pre = i_pre;
          n_state = RD_WAIT;
          n_ba_bram_addr = i_col_addr;
          n_ba_bram_en = 1'b1;
          n_col_addr = i_col_addr;
        end
        else if (w_wr) begin
          n_state = WR_BURST;
          n_burst_cnt = 1;
          n_data[0+:48] = i_data;
          n_col_addr = w_wr_col_addr;
        end
        else if (i_pre) begin  // Precharge (which is saving to HBM)
          n_state = PRE;
          if (w_ctrl_axis_slot_open) begin
            n_ba_ctrl_axis_data = '0;
            n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-2] = 1'b1;
            n_ba_ctrl_axis_valid = 1'b1;
          end
          n_wr_bit_stat = 0;
          n_do_bit_send = 1'b0;
        end
      end
      ACT: begin
        if (w_ctrl_axis_handshake && r_ba_ctrl_axis_data[AXIS_DATA_WIDTH-1]) begin
          n_state = IDLE_OPEN;
          n_ba_ctrl_axis_data[`ROW_ADDR_WIDTH-1:0] = 0;
          n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-1] = 0;
          n_ba_ctrl_axis_valid = 0;
        end
        else begin
          if (w_ctrl_axis_slot_open) begin
            n_ba_ctrl_axis_data = '0;
            n_ba_ctrl_axis_data[`ROW_ADDR_WIDTH-1:0] = r_row_addr;
            n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-1] = 1'b1;
            n_ba_ctrl_axis_valid = 1'b1;
          end
        end
      end
      RD_WAIT: begin
        n_state = RD;
      end
      RD: begin
        n_data = w_ba_bram_din;
        n_o_data = n_data[0+:48];  // First data out
        n_o_data_valid = 1'b1;
        n_state = RD_BURST;
        n_burst_cnt = 4'd1;
      end
      RD_BURST: begin
        if (r_burst_cnt == 4'h1) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_o_data = r_data[48+:48];
          n_o_data_valid = 1'b1;
        end
        else if (r_burst_cnt == 4'h2) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_o_data[5:0] = {2'b0, r_data[96+:4]};
          n_o_data[11:6] = {2'b0, r_data[100+:4]};
          n_o_data[17:12] = {2'b0, r_data[104+:4]};
          n_o_data[23:18] = {2'b0, r_data[108+:4]};
          n_o_data[29:24] = {2'b0, r_data[112+:4]};
          n_o_data[35:30] = {2'b0, r_data[116+:4]};
          n_o_data[41:36] = {2'b0, r_data[120+:4]};
          n_o_data[47:42] = {2'b0, r_data[124+:4]};
          n_o_data_valid = 1'b1;
        end
        else if (r_burst_cnt == 4'h3) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_o_data = r_data[128+:48];
          n_o_data_valid = 1'b1;
        end
        else if (r_burst_cnt == 4'h4) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_o_data = r_data[176+:48];
          n_o_data_valid = 1'b1;
        end
        else if (r_burst_cnt == 4'h5) begin
          n_burst_cnt = 0;
          n_o_data[5:0] = {2'b0, r_data[224+:4]};
          n_o_data[11:6] = {2'b0, r_data[228+:4]};
          n_o_data[17:12] = {2'b0, r_data[232+:4]};
          n_o_data[23:18] = {2'b0, r_data[236+:4]};
          n_o_data[29:24] = {2'b0, r_data[240+:4]};
          n_o_data[35:30] = {2'b0, r_data[244+:4]};
          n_o_data[41:36] = {2'b0, r_data[248+:4]};
          n_o_data[47:42] = {2'b0, r_data[252+:4]};
          n_o_data_valid = 1'b1;
          if (r_pre) begin  // For auto prcharge
            n_state = PRE;
            if (w_ctrl_axis_slot_open) begin
              n_ba_ctrl_axis_data = '0;
              n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-2] = 1'b1;
              n_ba_ctrl_axis_valid = 1'b1;
            end
            n_wr_bit_stat = 0;
            n_do_bit_send = 1'b0;
          end
          else begin
            n_state = IDLE_OPEN;
          end
        end
      end
      WR_BURST: begin
        if (r_burst_cnt == 4'h1) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_data[48+:48] = i_data;
        end
        else if (r_burst_cnt == 4'h2) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_data[96+:4] = i_data[3:0];
          n_data[100+:4] = i_data[9:6];
          n_data[104+:4] = i_data[15:12];
          n_data[108+:4] = i_data[21:18];
          n_data[112+:4] = i_data[27:24];
          n_data[116+:4] = i_data[33:30];
          n_data[120+:4] = i_data[39:36];
          n_data[124+:4] = i_data[45:42];
        end
        else if (r_burst_cnt == 4'h3) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_data[128+:48] = i_data;
        end
        else if (r_burst_cnt == 4'h4) begin
          n_burst_cnt = r_burst_cnt + 1;
          n_data[176+:48] = i_data;
        end
        else if (r_burst_cnt == 4'h5) begin
          n_state = WR;
          n_burst_cnt = 0;
          n_data[224+:4] = i_data[3:0];
          n_data[228+:4] = i_data[9:6];
          n_data[232+:4] = i_data[15:12];
          n_data[236+:4] = i_data[21:18];
          n_data[240+:4] = i_data[27:24];
          n_data[244+:4] = i_data[33:30];
          n_data[248+:4] = i_data[39:36];
          n_data[252+:4] = i_data[45:42];
        end
      end
      WR: begin
        n_ba_bram_addr = r_col_addr;
        n_ba_bram_dout = r_data;
        n_ba_bram_we = 1'b1;
        n_ba_bram_en = 1'b1;
        if (r_pre) begin
          n_state = PRE;
          if (w_ctrl_axis_slot_open) begin
            n_ba_ctrl_axis_data = '0;
            n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-2] = 1'b1;
            n_ba_ctrl_axis_valid = 1'b1;
          end
          n_wr_bit_stat = 0;
          n_do_bit_send = 1'b0;
        end
        else begin
          n_state = IDLE_OPEN;
        end
      end
      PRE: begin
        n_wr_bit_stat = 0;
        n_do_bit_send = 1'b0;
        if (w_ctrl_axis_handshake && r_ba_ctrl_axis_data[AXIS_DATA_WIDTH-2]) begin
          n_state = IDLE;
          n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-2] = 0;
          n_ba_ctrl_axis_valid = 0;
        end
        else begin
          if (w_ctrl_axis_slot_open) begin
            n_ba_ctrl_axis_data = '0;
            n_ba_ctrl_axis_data[AXIS_DATA_WIDTH-2] = 1'b1;
            n_ba_ctrl_axis_valid = 1'b1;
          end
        end
      end
      default: begin
        n_state = IDLE;
      end
    endcase
    if (!n_ba_ctrl_axis_valid && n_do_bit_send) begin
      n_ba_ctrl_axis_data = '0;
      n_ba_ctrl_axis_data[`COL_WIDTH-1:0] = n_wr_bit_stat;
      n_ba_ctrl_axis_valid = 1'b1;
      n_do_bit_send = 1'b0;
    end
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      state <= IDLE;
      r_ba_ctrl_axis_data <= 0;
      r_ba_ctrl_axis_valid <= 0;
      r_ba_bram_addr <= 0;
      r_ba_bram_dout <= 0;
      r_ba_bram_we <= 0;
      r_ba_bram_en <= 0;
      r_row_addr <= 0;
      r_data <= 0;
      r_o_data <= 0;
      r_col_addr <= 0;
      r_pre <= 0;
      r_o_data_valid <= 0;
      r_burst_cnt <= 0;
      r_wr_bit_stat <= 0;
      r_do_bit_send <= 0;
    end
    else begin
      state <= n_state;
      r_ba_ctrl_axis_data <= n_ba_ctrl_axis_data;
      r_ba_ctrl_axis_valid <= n_ba_ctrl_axis_valid;
      r_ba_bram_addr <= n_ba_bram_addr;
      r_ba_bram_dout <= n_ba_bram_dout;
      r_ba_bram_we <= n_ba_bram_we;
      r_ba_bram_en <= n_ba_bram_en;
      r_row_addr <= n_row_addr;
      r_data <= n_data;
      r_o_data <= n_o_data;
      r_col_addr <= n_col_addr;
      r_pre <= n_pre;
      r_o_data_valid <= n_o_data_valid;
      r_burst_cnt <= n_burst_cnt;
      r_wr_bit_stat <= n_wr_bit_stat;
      r_do_bit_send <= n_do_bit_send;
    end
  end

endmodule
