`timescale 1ns / 1ps

// One BRAM and CDC per bank, one dual-PC DFI memory per physical channel
module tb_memory_backend (
  input logic clk, fast_clk, rstn,
  bram_if.memory low_bram[0:15], high_bram[0:15],
  ctrl_axis_if.receiver low_ctrl[0:15],
  ctrl_axis_if.sender high_ctrl[0:15],
  hbm_dfi_if.phy dfi[0:7]
);
  for (genvar bank = 0; bank < 16; bank++) begin : g_bank
    bram_sim u_bram (
      .clk_a(low_bram[bank].clk), .en_a(low_bram[bank].en), .we_a(low_bram[bank].we),
      .addr_a(low_bram[bank].addr), .din_a(low_bram[bank].wdata), .dout_a(low_bram[bank].rdata),
      .clk_b(high_bram[bank].clk), .en_b(high_bram[bank].en), .we_b(high_bram[bank].we),
      .addr_b(high_bram[bank].addr), .din_b(high_bram[bank].wdata), .dout_b(high_bram[bank].rdata)
    );
    ctrl_axis_cdc #(.DATA_WIDTH(72)) u_cdc (
      .slow_clk(clk), .fast_clk(fast_clk), .rstn(rstn),
      .s_data(low_ctrl[bank].data), .s_valid(low_ctrl[bank].valid), .s_ready(low_ctrl[bank].ready),
      .m_data(high_ctrl[bank].data), .m_valid(high_ctrl[bank].valid), .m_ready(high_ctrl[bank].ready)
    );
  end

  for (genvar ch = 0; ch < 8; ch++) begin : g_dfi
    raw_dfi_mem_model u_hbm (
      .clk(fast_clk), .rstn(rstn),
      .dfi_aw_row_p0(dfi[ch].dfi_aw_row_p0), .dfi_aw_row_p1(dfi[ch].dfi_aw_row_p1),
      .dfi_aw_col_p0(dfi[ch].dfi_aw_col_p0), .dfi_aw_col_p1(dfi[ch].dfi_aw_col_p1),
      .dfi_dw_wrdata_p0(dfi[ch].dfi_dw_wrdata_p0), .dfi_dw_wrdata_p1(dfi[ch].dfi_dw_wrdata_p1),
      .dfi_dw_rddata_p0(dfi[ch].dfi_dw_rddata_p0), .dfi_dw_rddata_p1(dfi[ch].dfi_dw_rddata_p1),
      .dfi_dw_rddata_valid(dfi[ch].dfi_dw_rddata_valid)
    );
  end
endmodule
