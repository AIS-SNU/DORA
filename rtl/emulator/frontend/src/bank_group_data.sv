`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Bank Group Data module
// Target operating frequency: 100MHz
// Read data 2 cycle delay

module bank_group_data (
    // System signals
    input                       clk,
    input                       rstn,

    // Bank group singe byte I/O singals
    input [1:0]                 i_ba,  // Bank address
    input                       i_act,  // Activation
    input [`ROW_ADDR_WIDTH-1:0] i_row_addr,  // Row address
    input                       i_pre,  // Precharge, save data to HBM signal for emulation, r/w means auto precharge
    input                       i_prea,  // Precharge all banks
    input                       i_rd,  // Read
    input                       i_wr,  // Write
    input [5:0]                 i_col_addr,  // Column address

    // Data bus
    // 12bitx2*2 data width for single CK
    input [47:0]                i_data,
    output [47:0]               o_data,
    output                      o_data_valid,

    ctrl_axis_if.sender         bank_ctrl [0:3],
    bram_if.master              bank_bram [0:3]
  );

  //----------- Wires ---------------------------------------------------------------------
  logic w_act[3:0];
  logic [`ROW_ADDR_WIDTH-1:0] w_row_addr[3:0];
  logic w_pre[3:0];
  logic w_rd[3:0];
  logic w_wr[3:0];
  logic [5:0] w_col_addr[3:0];
  logic [47:0] w_o_data[3:0];
  logic w_o_data_valid[3:0];

  logic [47:0] r_o_data;
  logic r_o_data_valid;

  assign o_data = r_o_data;
  assign o_data_valid = r_o_data_valid;

  // Command switch (combinational)
  logic n_act[3:0];
  logic [`ROW_ADDR_WIDTH-1:0] n_row_addr[3:0];
  logic n_pre[3:0];
  logic n_rd[3:0];
  logic n_wr[3:0];
  logic [5:0] n_col_addr[3:0];
  logic n_prea;
  logic [47:0] n_i_data;

  always_comb begin
    n_prea = i_prea;
    n_i_data = i_data;
    for (int i = 0; i < 4; i++) begin
      n_row_addr[i] = i_row_addr;
      n_col_addr[i] = i_col_addr;
      if (i[1:0] == i_ba) begin
        n_act[i] = i_act;
        n_pre[i] = i_pre;
        n_rd[i] = i_rd;
        n_wr[i] = i_wr;
      end
      else begin
        n_act[i] = 0;
        n_pre[i] = 0;
        n_rd[i] = 0;
        n_wr[i] = 0;
      end
    end
  end

  // Pipeline register for command and data
  logic r_prea;
  logic [47:0] r_i_data;

  always_ff @(posedge clk) begin
    if (~rstn) begin
      for (int i = 0; i < 4; i++) begin
        w_act[i] <= 0;
        w_row_addr[i] <= 0;
        w_pre[i] <= 0;
        w_rd[i] <= 0;
        w_wr[i] <= 0;
        w_col_addr[i] <= 0;
      end
      r_prea <= 0;
      r_i_data <= 0;
    end
    else begin
      for (int i = 0; i < 4; i++) begin
        w_act[i] <= n_act[i];
        w_row_addr[i] <= n_row_addr[i];
        w_pre[i] <= n_pre[i];
        w_rd[i] <= n_rd[i];
        w_wr[i] <= n_wr[i];
        w_col_addr[i] <= n_col_addr[i];
      end
      r_prea <= n_prea;
      r_i_data <= n_i_data;
    end
  end

  // Data switch
  always_ff @(posedge clk) begin
    if (~rstn) begin
      r_o_data <= 0;
      r_o_data_valid <= 0;
    end
    else begin
      if (w_o_data_valid[0]) begin
        r_o_data <= w_o_data[0];
        r_o_data_valid <= 1'b1;
      end
      else if (w_o_data_valid[1]) begin
        r_o_data <= w_o_data[1];
        r_o_data_valid <= 1'b1;
      end
      else if (w_o_data_valid[2]) begin
        r_o_data <= w_o_data[2];
        r_o_data_valid <= 1'b1;
      end
      else if (w_o_data_valid[3]) begin
        r_o_data <= w_o_data[3];
        r_o_data_valid <= 1'b1;
      end
      else begin
        r_o_data <= 0;
        r_o_data_valid <= 0;
      end
    end
  end

  //----------- Modules ---------------------------------------------------------------------
  for (genvar ba = 0; ba < 4; ba++) begin : g_bank
    bank_data u_bank_data (
      .clk(clk),
      .rstn(rstn),
      .i_act(w_act[ba]),
      .i_row_addr(w_row_addr[ba]),
      .i_pre(w_pre[ba] | r_prea),
      .i_rd(w_rd[ba]),
      .i_wr(w_wr[ba]),
      .i_col_addr(w_col_addr[ba]),
      .i_data(r_i_data),
      .o_data(w_o_data[ba]),
      .o_data_valid(w_o_data_valid[ba]),
      .bank_ctrl(bank_ctrl[ba]),
      .bank_bram(bank_bram[ba])
    );
  end

endmodule
