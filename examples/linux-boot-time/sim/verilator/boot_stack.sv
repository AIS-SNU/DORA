`timescale 1ns / 1ps
module boot_stack (
  input logic clk, fast_clk, rstn,
  input logic cs,
  input logic [3:0] ca_r, ca_f,
  input logic [47:0] write_dq,
  output logic [47:0] read_dq
);
  lp_phy_subch_if phy();
  assign phy.cs = cs;
  assign phy.ca_r = ca_r;
  assign phy.ca_f = ca_f;
  assign phy.write_dq = write_dq;
  assign read_dq = phy.read_dq;
  bram_if low_bram[0:15](), high_bram[0:15]();
  ctrl_axis_if low_ctrl[0:15](), high_ctrl[0:15]();

  emulator_top_core u_emulator (
    .clk, .rstn, .lp_subch_phy(phy), .bank_ctrl(low_ctrl), .bank_bram(low_bram)
  );
  for (genvar bank = 0; bank < 16; bank++) begin : g_bank
    bram_sim u_bram (
      .clk_a(low_bram[bank].clk), .en_a(low_bram[bank].en), .we_a(low_bram[bank].we),
      .addr_a(low_bram[bank].addr), .din_a(low_bram[bank].wdata), .dout_a(low_bram[bank].rdata),
      .clk_b(high_bram[bank].clk), .en_b(high_bram[bank].en), .we_b(high_bram[bank].we),
      .addr_b(high_bram[bank].addr), .din_b(high_bram[bank].wdata), .dout_b(high_bram[bank].rdata)
    );
    ctrl_axis_cdc #(.DATA_WIDTH(72)) u_cdc (
      .slow_clk(clk), .fast_clk, .rstn,
      .s_data(low_ctrl[bank].data), .s_valid(low_ctrl[bank].valid), .s_ready(low_ctrl[bank].ready),
      .m_data(high_ctrl[bank].data), .m_valid(high_ctrl[bank].valid), .m_ready(high_ctrl[bank].ready)
    );
  end
  for (genvar ch = 0; ch < 8; ch++) begin : g_handler
    hbm_dfi_if dfi();
    bank_tile_handler_ch_phy_core u_handler (
      .clk(fast_clk), .rstn, .hbm(dfi), .ready(),
      .pc0_ctrl(high_ctrl[2*ch]), .pc1_ctrl(high_ctrl[2*ch+1]),
      .pc0_bram(high_bram[2*ch]), .pc1_bram(high_bram[2*ch+1])
    );
    boot_dfi_model u_dfi (.clk(fast_clk), .rstn, .dfi);
  end
endmodule

module boot_dfi_model(input logic clk, rstn, hbm_dfi_if.phy dfi);
  assign dfi.dfi_init_complete = 1;
  assign dfi.dfi_rst_buf_n = 1;
  assign dfi.dfi_ctrlupd_req = 0;
  assign dfi.dfi_phyupd_ack = 0;
  assign dfi.apb_complete_0 = 1;
  assign dfi.apb_complete_1 = 1;
  assign dfi.DRAM_0_STAT_CATTRIP = 0;
  assign dfi.DRAM_1_STAT_CATTRIP = 0;
  assign dfi.DRAM_0_STAT_TEMP = 0;
  assign dfi.DRAM_1_STAT_TEMP = 0;

  raw_dfi_mem_model u_hbm (
    .clk, .rstn,
    .dfi_aw_row_p0(dfi.dfi_aw_row_p0), .dfi_aw_row_p1(dfi.dfi_aw_row_p1),
    .dfi_aw_col_p0(dfi.dfi_aw_col_p0), .dfi_aw_col_p1(dfi.dfi_aw_col_p1),
    .dfi_dw_wrdata_p0(dfi.dfi_dw_wrdata_p0), .dfi_dw_wrdata_p1(dfi.dfi_dw_wrdata_p1),
    .dfi_dw_rddata_p0(dfi.dfi_dw_rddata_p0), .dfi_dw_rddata_p1(dfi.dfi_dw_rddata_p1),
    .dfi_dw_rddata_valid(dfi.dfi_dw_rddata_valid)
  );

  // The caller selects A[6] (stack) and {A[15],A[5],A[14]} (handler).
  // A[13] selects PC0/PC1 in this handler. The logical address within a
  // handler follows addr_translator and the bank tile's row/column split.
  export "DPI-C" task standalone_preload_word;
  task automatic standalone_preload_word(
    input longint unsigned addr, data0, data1, data2, data3,
    input int unsigned byte_mask
  );
    bit pc;
    longint unsigned key;
    logic [255:0] data, p0, p1;
    int lane;
    pc = addr[13];
    key = u_hbm.mem_key(pc, {addr[32], addr[7], addr[31:30]}, addr[29:16], addr[12:8]);
    data = {data3, data2, data1, data0};
    p0 = u_hbm.mem_p0.exists(key) ? u_hbm.mem_p0[key] : '0;
    p1 = u_hbm.mem_p1.exists(key) ? u_hbm.mem_p1[key] : '0;
    for (int i = 0; i < 32; i++) begin
      // PC0 occupies even 64-bit lanes, PC1 occupies odd lanes.
      lane = (i % 8) + ((i / 8) % 2) * 16 + pc * 8;
      if (byte_mask[i]) begin
        if (i < 16) p0[lane*8+:8] = data[i*8+:8];
        else        p1[lane*8+:8] = data[i*8+:8];
      end
    end
    u_hbm.mem_p0[key] = p0;
    u_hbm.mem_p1[key] = p1;
  endtask
endmodule
