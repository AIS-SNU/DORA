`timescale 1ns / 1ps

// Both pseudo-channels share the two DFI data phases
module raw_dfi_mem_model #(
  parameter ROW_BITS = 14,
  parameter COL_BITS = 5,
  parameter WRDATA_DELAY = 4,
  // The next DFI edge samples RD. With 19 stages, valid follows the pin command
  // by 50 ns at 400 MHz, matching the longer return seen in the U55C PHY model.
  parameter RDATA_DELAY = 19
)(
  input                      clk,
  input                      rstn,
  input [11:0]               dfi_aw_row_p0,
  input [11:0]               dfi_aw_row_p1,
  input [15:0]               dfi_aw_col_p0,
  input [15:0]               dfi_aw_col_p1,
  input [255:0]              dfi_dw_wrdata_p0,
  input [255:0]              dfi_dw_wrdata_p1,
  output reg [255:0]         dfi_dw_rddata_p0,
  output reg [255:0]         dfi_dw_rddata_p1,
  output reg [3:0]           dfi_dw_rddata_valid
);
  localparam [3:0] OP_WR = 4'b0001;
  localparam [3:0] OP_RD = 4'b0101;
  localparam [255:0] PC0_LANE_MASK =
      {64'h0, 64'hffff_ffff_ffff_ffff, 64'h0, 64'hffff_ffff_ffff_ffff};
  localparam [255:0] PC1_LANE_MASK =
      {64'hffff_ffff_ffff_ffff, 64'h0, 64'hffff_ffff_ffff_ffff, 64'h0};

  reg [255:0] mem_p0 [longint unsigned];
  reg [255:0] mem_p1 [longint unsigned];
  reg [ROW_BITS-1:0] active_row [0:1][0:15];

  reg        wr_valid_pipe [0:1][0:WRDATA_DELAY-1];
  reg [3:0]  wr_ba_pipe [0:1][0:WRDATA_DELAY-1];
  reg [COL_BITS-1:0] wr_col_pipe [0:1][0:WRDATA_DELAY-1];
  reg        pc1_late_wr_valid;
  reg [3:0]  pc1_late_wr_ba;
  reg [COL_BITS-1:0] pc1_late_wr_col;

  reg        rd_valid_pipe [0:1][0:RDATA_DELAY-1];
  reg [3:0]  rd_ba_pipe [0:1][0:RDATA_DELAY-1];
  reg [COL_BITS-1:0] rd_col_pipe [0:1][0:RDATA_DELAY-1];

  reg act_valid;
  reg act_pc;
  reg [3:0] act_ba;
  reg [ROW_BITS-1:0] act_row;
  reg col0_valid;
  reg col1_valid;
  reg col0_pc;
  reg col1_pc;
  reg [3:0] col0_ba;
  reg [3:0] col1_ba;
  reg [COL_BITS-1:0] col0_addr;
  reg [COL_BITS-1:0] col1_addr;
  reg [255:0] read_p0_value;
  reg [255:0] read_p1_value;
  reg [3:0] read_valid_value;
  longint unsigned access_key;
  integer i;
  integer pc_i;
  integer init_pc;
  integer init_ba;

  function automatic longint unsigned mem_key;
    input pc;
    input [3:0] ba;
    input [ROW_BITS-1:0] row;
    input [COL_BITS-1:0] col;
    begin
      mem_key = {40'h0, pc, ba, row, col};
    end
  endfunction

  task decode_act;
    output valid;
    output pc;
    output [3:0] ba;
    output [ROW_BITS-1:0] row;
    begin
      // ACT uses the phase-0 opcode. Phase 1 carries only row payload
      valid = (dfi_aw_row_p0[1:0] == 2'b10);
      pc = dfi_aw_row_p0[9];
      ba = {dfi_aw_row_p0[11], dfi_aw_row_p0[5:3]};
      row = {dfi_aw_row_p0[10], dfi_aw_row_p0[7:6],
             dfi_aw_row_p1[5:0], dfi_aw_row_p1[11:9],
             dfi_aw_row_p1[7:6]};
    end
  endtask

  task decode_col;
    input [15:0] cmd;
    output valid;
    output pc;
    output [3:0] ba;
    output [COL_BITS-1:0] col;
    begin
      valid = (cmd[3:0] == OP_WR) || (cmd[3:0] == OP_RD);
      pc = cmd[15];
      ba = cmd[7:4];
      col = {cmd[14:11], cmd[9]};
    end
  endtask

  always @(posedge clk or negedge rstn) begin
    if (!rstn) begin
      dfi_dw_rddata_p0 <= 256'h0;
      dfi_dw_rddata_p1 <= 256'h0;
      dfi_dw_rddata_valid <= 4'h0;
      pc1_late_wr_valid <= 1'b0;
      pc1_late_wr_ba <= 4'h0;
      pc1_late_wr_col <= {COL_BITS{1'b0}};
      for (init_pc = 0; init_pc < 2; init_pc = init_pc + 1) begin
        for (init_ba = 0; init_ba < 16; init_ba = init_ba + 1) begin
          active_row[init_pc][init_ba] <= {ROW_BITS{1'b0}};
        end
      end
      for (pc_i = 0; pc_i < 2; pc_i = pc_i + 1) begin
        for (i = 0; i < WRDATA_DELAY; i = i + 1) begin
          wr_valid_pipe[pc_i][i] <= 1'b0;
          wr_ba_pipe[pc_i][i] <= 4'h0;
          wr_col_pipe[pc_i][i] <= {COL_BITS{1'b0}};
        end
        for (i = 0; i < RDATA_DELAY; i = i + 1) begin
          rd_valid_pipe[pc_i][i] <= 1'b0;
          rd_ba_pipe[pc_i][i] <= 4'h0;
          rd_col_pipe[pc_i][i] <= {COL_BITS{1'b0}};
        end
      end
    end
    else begin
      decode_act(act_valid, act_pc, act_ba, act_row);
      if (act_valid) active_row[act_pc][act_ba] <= act_row;

      decode_col(dfi_aw_col_p0, col0_valid, col0_pc, col0_ba, col0_addr);
      decode_col(dfi_aw_col_p1, col1_valid, col1_pc, col1_ba, col1_addr);

      // Column lane p0 carries PC0 commands; column lane p1 carries PC1
      wr_valid_pipe[0][0] <= col0_valid && !col0_pc &&
                             (dfi_aw_col_p0[3:0] == OP_WR);
      wr_ba_pipe[0][0] <= col0_ba;
      wr_col_pipe[0][0] <= col0_addr;
      wr_valid_pipe[1][0] <= col1_valid && col1_pc &&
                             (dfi_aw_col_p1[3:0] == OP_WR);
      wr_ba_pipe[1][0] <= col1_ba;
      wr_col_pipe[1][0] <= col1_addr;
      for (i = 1; i < WRDATA_DELAY; i = i + 1) begin
        for (pc_i = 0; pc_i < 2; pc_i = pc_i + 1) begin
          wr_valid_pipe[pc_i][i] <= wr_valid_pipe[pc_i][i-1];
          wr_ba_pipe[pc_i][i] <= wr_ba_pipe[pc_i][i-1];
          wr_col_pipe[pc_i][i] <= wr_col_pipe[pc_i][i-1];
        end
      end

      if (wr_valid_pipe[0][WRDATA_DELAY-1]) begin
        access_key = mem_key(1'b0, wr_ba_pipe[0][WRDATA_DELAY-1],
                             active_row[0][wr_ba_pipe[0][WRDATA_DELAY-1]],
                             wr_col_pipe[0][WRDATA_DELAY-1]);
        mem_p0[access_key] = dfi_dw_wrdata_p0 & PC0_LANE_MASK;
        mem_p1[access_key] = dfi_dw_wrdata_p1 & PC0_LANE_MASK;
      end

      // PC1 writes low data on p1, then high data on p0 one cycle later
      // The corresponding read returns the low half on p0 and high half on p1
      if (wr_valid_pipe[1][WRDATA_DELAY-1]) begin
        access_key = mem_key(1'b1, wr_ba_pipe[1][WRDATA_DELAY-1],
                             active_row[1][wr_ba_pipe[1][WRDATA_DELAY-1]],
                             wr_col_pipe[1][WRDATA_DELAY-1]);
        mem_p0[access_key] = dfi_dw_wrdata_p1 & PC1_LANE_MASK;
      end
      pc1_late_wr_valid <= wr_valid_pipe[1][WRDATA_DELAY-1];
      pc1_late_wr_ba <= wr_ba_pipe[1][WRDATA_DELAY-1];
      pc1_late_wr_col <= wr_col_pipe[1][WRDATA_DELAY-1];
      if (pc1_late_wr_valid) begin
        access_key = mem_key(1'b1, pc1_late_wr_ba,
                             active_row[1][pc1_late_wr_ba], pc1_late_wr_col);
        mem_p1[access_key] = dfi_dw_wrdata_p0 & PC1_LANE_MASK;
      end

      rd_valid_pipe[0][0] <= col0_valid && !col0_pc &&
                             (dfi_aw_col_p0[3:0] == OP_RD);
      rd_ba_pipe[0][0] <= col0_ba;
      rd_col_pipe[0][0] <= col0_addr;
      rd_valid_pipe[1][0] <= col1_valid && col1_pc &&
                             (dfi_aw_col_p1[3:0] == OP_RD);
      rd_ba_pipe[1][0] <= col1_ba;
      rd_col_pipe[1][0] <= col1_addr;
      for (i = 1; i < RDATA_DELAY; i = i + 1) begin
        for (pc_i = 0; pc_i < 2; pc_i = pc_i + 1) begin
          rd_valid_pipe[pc_i][i] <= rd_valid_pipe[pc_i][i-1];
          rd_ba_pipe[pc_i][i] <= rd_ba_pipe[pc_i][i-1];
          rd_col_pipe[pc_i][i] <= rd_col_pipe[pc_i][i-1];
        end
      end

      read_p0_value = 256'h0;
      read_p1_value = 256'h0;
      read_valid_value = 4'h0;
      for (pc_i = 0; pc_i < 2; pc_i = pc_i + 1) begin
        if (rd_valid_pipe[pc_i][RDATA_DELAY-1]) begin
          access_key = mem_key(pc_i[0], rd_ba_pipe[pc_i][RDATA_DELAY-1],
                               active_row[pc_i][rd_ba_pipe[pc_i][RDATA_DELAY-1]],
                               rd_col_pipe[pc_i][RDATA_DELAY-1]);
          if (mem_p0.exists(access_key) != 0) read_p0_value =
              read_p0_value | mem_p0[access_key];
          if (mem_p1.exists(access_key) != 0) read_p1_value =
              read_p1_value | mem_p1[access_key];
          read_valid_value = read_valid_value |
              (pc_i == 0 ? 4'b0011 : 4'b1100);
        end
      end
      dfi_dw_rddata_p0 <= read_p0_value;
      dfi_dw_rddata_p1 <= read_p1_value;
      dfi_dw_rddata_valid <= read_valid_value;
    end
  end
endmodule
