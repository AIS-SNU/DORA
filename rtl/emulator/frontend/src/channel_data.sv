`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Channel Data module
// Target operating frequency: 100MHz

module channel_data (
    // System signals
    input                              clk,
    input                              rstn,

    // DQ bus emulation
    input logic [47:0]                 write_dq,
    output wire [47:0]                 read_dq,

    // Command Signals
    input [1:0]                        i_bg,
    input [1:0]                        i_ba,
    input [`ROW_ADDR_WIDTH-1:0]        i_row_addr,
    input [5:0]                        i_col_addr,
    input                              i_act,
    input                              i_pre,
    input                              i_prea,
    input                              i_rd,
    input                              i_wr,

    // Bank group command and data ports
    output logic [1:0]                 group_ba [0:3],
    output logic                       group_act [0:3],
    output logic [`ROW_ADDR_WIDTH-1:0] group_row_addr [0:3],
    output logic                       group_pre [0:3],
    output logic                       group_prea [0:3],
    output logic                       group_rd [0:3],
    output logic                       group_wr [0:3],
    output logic [5:0]                 group_col_addr [0:3],
    output logic [47:0]                group_write_data [0:3],
    input logic [47:0]                 group_read_data [0:3],
    input logic                        group_read_valid [0:3]
  );

  //----------- DQ registers ---------------------------------------------------------------------
  // rd_data_handler begins capture one controller cycle earlier
  // (RL_PARAM=RL+2), so the behavioral PHY presents DQ one cycle earlier
  localparam RD_DELAY = `RL - 9;
  logic [RD_DELAY*48-1:0] r_dq_out;
  logic [RD_DELAY*48-1:0] n_dq_out;

  assign read_dq = r_dq_out[(RD_DELAY-1)*48+:48];

  // A higher-numbered group has priority when several return data together
  always_comb begin
    n_dq_out = {r_dq_out[(RD_DELAY-1)*48-1:0], 48'b0};
    for (int bg = 0; bg < 4; bg++) begin
      if (group_read_valid[bg]) begin
        n_dq_out[47:0] = group_read_data[bg];
      end
    end
  end

  // Sequential logic
  always_ff @(posedge clk) begin
    if (~rstn) begin
      r_dq_out <= 0;
    end
    else begin
      r_dq_out <= n_dq_out;
    end
  end

  for (genvar bg = 0; bg < 4; bg++) begin : g_bank_group
    always_ff @(posedge clk) begin
      if (~rstn) begin
        group_write_data[bg] <= '0;
        group_row_addr[bg] <= '0;
        group_col_addr[bg] <= '0;
        group_prea[bg] <= 1'b0;
        group_ba[bg] <= '0;
        group_act[bg] <= 1'b0;
        group_pre[bg] <= 1'b0;
        group_rd[bg] <= 1'b0;
        group_wr[bg] <= 1'b0;
      end
      else begin
        group_write_data[bg] <= write_dq;
        group_row_addr[bg] <= i_row_addr;
        group_col_addr[bg] <= i_col_addr;
        if (i_prea) group_prea[bg] <= 1'b1;
        else group_prea[bg] <= 1'b0;

        if (i_bg == bg[1:0]) begin
          group_ba[bg] <= i_ba;
          group_act[bg] <= i_act;
          group_pre[bg] <= i_pre;
          group_rd[bg] <= i_rd;
          group_wr[bg] <= i_wr;
        end
        else begin
          group_ba[bg] <= '0;
          group_act[bg] <= 1'b0;
          group_pre[bg] <= 1'b0;
          group_rd[bg] <= 1'b0;
          group_wr[bg] <= 1'b0;
        end
      end
    end
  end

endmodule
