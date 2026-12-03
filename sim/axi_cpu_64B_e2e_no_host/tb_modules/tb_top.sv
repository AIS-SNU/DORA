`timescale 1ns / 1ps
`default_nettype none

// The emulator wrapper names each bank's pins separately
`define TB_EMULATOR_BANK(BANK, SC, I) \
  .BANK``_BRAM_low_clk(g_stack[SC].low_bram[I].clk), \
  .BANK``_BRAM_low_addr(g_stack[SC].low_bram[I].addr), \
  .BANK``_BRAM_low_dout(g_stack[SC].low_bram[I].wdata), \
  .BANK``_BRAM_low_din(g_stack[SC].low_bram[I].rdata), \
  .BANK``_BRAM_low_we(g_stack[SC].low_bram[I].we), \
  .BANK``_BRAM_low_en(g_stack[SC].low_bram[I].en), \
  .BANK``_CTRL_AXIS_data(g_stack[SC].low_ctrl[I].data), \
  .BANK``_CTRL_AXIS_valid(g_stack[SC].low_ctrl[I].valid), \
  .BANK``_CTRL_AXIS_ready(g_stack[SC].low_ctrl[I].ready)

module tb_top;
  bit clk, fast_clk;
  bit rstn, start;
  wire [15:0] handler_ready;

  tb_axi_if axi();
  tb_traffic_state_if traffic();
  mem_ch_if mem_ch();
  lp_phy_subch_if phy[0:1]();

  // DUT AXI adapter and memory controller
  axi_cpu_64B u_cpu (
    .clk(clk), .rstn(rstn),
    .S_AXI_LP_araddr(axi.araddr), .S_AXI_LP_arid(axi.arid),
    .S_AXI_LP_arvalid(axi.arvalid), .S_AXI_LP_arready(axi.arready),
    .S_AXI_LP_arburst(2'b01), .S_AXI_LP_arlen(8'd1), .S_AXI_LP_arsize(3'd5),
    .S_AXI_LP_awaddr(axi.awaddr), .S_AXI_LP_awid(axi.awid),
    .S_AXI_LP_awvalid(axi.awvalid), .S_AXI_LP_awready(axi.awready),
    .S_AXI_LP_awburst(2'b01), .S_AXI_LP_awlen(8'd1), .S_AXI_LP_awsize(3'd5),
    .S_AXI_LP_wdata(axi.wdata), .S_AXI_LP_wstrb(32'hffff_ffff), .S_AXI_LP_wlast(axi.wlast),
    .S_AXI_LP_wvalid(axi.wvalid), .S_AXI_LP_wready(axi.wready),
    .S_AXI_LP_rdata(axi.rdata), .S_AXI_LP_rid(axi.rid), .S_AXI_LP_rlast(axi.rlast),
    .S_AXI_LP_rvalid(axi.rvalid), .S_AXI_LP_rready(axi.rready), .S_AXI_LP_rresp(axi.rresp),
    .S_AXI_LP_bid(axi.bid), .S_AXI_LP_bresp(axi.bresp),
    .S_AXI_LP_bvalid(axi.bvalid), .S_AXI_LP_bready(axi.bready),
    .M_AXI_LP_araddr(mem_ch.araddr), .M_AXI_LP_arid(mem_ch.arid),
    .M_AXI_LP_arvalid(mem_ch.arvalid), .M_AXI_LP_arready(mem_ch.arready),
    .M_AXI_LP_awaddr(mem_ch.awaddr), .M_AXI_LP_awid(mem_ch.awid),
    .M_AXI_LP_awvalid(mem_ch.awvalid), .M_AXI_LP_awready(mem_ch.awready),
    .M_AXI_LP_wdata(mem_ch.wdata), .M_AXI_LP_wid(mem_ch.wid),
    .M_AXI_LP_wvalid(mem_ch.wvalid), .M_AXI_LP_wready(mem_ch.wready),
    .M_AXI_LP_rdata(mem_ch.rdata), .M_AXI_LP_rid(mem_ch.rid),
    .M_AXI_LP_rvalid(mem_ch.rvalid), .M_AXI_LP_rready(mem_ch.rready),
    .M_AXI_LP_bid(mem_ch.bid), .M_AXI_LP_bvalid(mem_ch.bvalid), .M_AXI_LP_bready(mem_ch.bready)
  );

  mem_ctrl_ch_top_wrapper u_mem_ctrl (
    .clk(clk), .rstn(rstn),
    .S_AXI_LP_araddr(mem_ch.araddr), .S_AXI_LP_arid(mem_ch.arid),
    .S_AXI_LP_arvalid(mem_ch.arvalid), .S_AXI_LP_arready(mem_ch.arready),
    .S_AXI_LP_awaddr(mem_ch.awaddr), .S_AXI_LP_awid(mem_ch.awid),
    .S_AXI_LP_awvalid(mem_ch.awvalid), .S_AXI_LP_awready(mem_ch.awready),
    .S_AXI_LP_wdata(mem_ch.wdata), .S_AXI_LP_wid(mem_ch.wid),
    .S_AXI_LP_wvalid(mem_ch.wvalid), .S_AXI_LP_wready(mem_ch.wready),
    .S_AXI_LP_rdata(mem_ch.rdata), .S_AXI_LP_rid(mem_ch.rid),
    .S_AXI_LP_rvalid(mem_ch.rvalid), .S_AXI_LP_rready(mem_ch.rready),
    .S_AXI_LP_bid(mem_ch.bid), .S_AXI_LP_bvalid(mem_ch.bvalid), .S_AXI_LP_bready(mem_ch.bready),
    .LP_CH0_PHY_CS(phy[0].cs), .LP_CH0_PHY_CA_r(phy[0].ca_r), .LP_CH0_PHY_CA_f(phy[0].ca_f),
    .LP_CH0_PHY_DQ_in_0_r(phy[0].read_dq[11:0]),   .LP_CH0_PHY_DQ_out_0_r(phy[0].write_dq[11:0]),
    .LP_CH0_PHY_DQ_in_0_f(phy[0].read_dq[23:12]),  .LP_CH0_PHY_DQ_out_0_f(phy[0].write_dq[23:12]),
    .LP_CH0_PHY_DQ_in_1_r(phy[0].read_dq[35:24]),  .LP_CH0_PHY_DQ_out_1_r(phy[0].write_dq[35:24]),
    .LP_CH0_PHY_DQ_in_1_f(phy[0].read_dq[47:36]),  .LP_CH0_PHY_DQ_out_1_f(phy[0].write_dq[47:36]),
    .LP_CH1_PHY_CS(phy[1].cs), .LP_CH1_PHY_CA_r(phy[1].ca_r), .LP_CH1_PHY_CA_f(phy[1].ca_f),
    .LP_CH1_PHY_DQ_in_0_r(phy[1].read_dq[11:0]),   .LP_CH1_PHY_DQ_out_0_r(phy[1].write_dq[11:0]),
    .LP_CH1_PHY_DQ_in_0_f(phy[1].read_dq[23:12]),  .LP_CH1_PHY_DQ_out_0_f(phy[1].write_dq[23:12]),
    .LP_CH1_PHY_DQ_in_1_r(phy[1].read_dq[35:24]),  .LP_CH1_PHY_DQ_out_1_r(phy[1].write_dq[35:24]),
    .LP_CH1_PHY_DQ_in_1_f(phy[1].read_dq[47:36]),  .LP_CH1_PHY_DQ_out_1_f(phy[1].write_dq[47:36])
  );

  // DUT emulator channel
  emulator_ch_top u_emulator (
    .clk(clk), .rstn(rstn),
    .LP_CH0_PHY_CS(phy[0].cs), .LP_CH0_PHY_CA_r(phy[0].ca_r), .LP_CH0_PHY_CA_f(phy[0].ca_f),
    .LP_CH0_PHY_DQ_in_0_r(phy[0].read_dq[11:0]),   .LP_CH0_PHY_DQ_out_0_r(phy[0].write_dq[11:0]),
    .LP_CH0_PHY_DQ_in_0_f(phy[0].read_dq[23:12]),  .LP_CH0_PHY_DQ_out_0_f(phy[0].write_dq[23:12]),
    .LP_CH0_PHY_DQ_in_1_r(phy[0].read_dq[35:24]),  .LP_CH0_PHY_DQ_out_1_r(phy[0].write_dq[35:24]),
    .LP_CH0_PHY_DQ_in_1_f(phy[0].read_dq[47:36]),  .LP_CH0_PHY_DQ_out_1_f(phy[0].write_dq[47:36]),
    .LP_CH1_PHY_CS(phy[1].cs), .LP_CH1_PHY_CA_r(phy[1].ca_r), .LP_CH1_PHY_CA_f(phy[1].ca_f),
    .LP_CH1_PHY_DQ_in_0_r(phy[1].read_dq[11:0]),   .LP_CH1_PHY_DQ_out_0_r(phy[1].write_dq[11:0]),
    .LP_CH1_PHY_DQ_in_0_f(phy[1].read_dq[23:12]),  .LP_CH1_PHY_DQ_out_0_f(phy[1].write_dq[23:12]),
    .LP_CH1_PHY_DQ_in_1_r(phy[1].read_dq[35:24]),  .LP_CH1_PHY_DQ_out_1_r(phy[1].write_dq[35:24]),
    .LP_CH1_PHY_DQ_in_1_f(phy[1].read_dq[47:36]),  .LP_CH1_PHY_DQ_out_1_f(phy[1].write_dq[47:36]),

    `TB_EMULATOR_BANK(SUBCH0_BG0_BA0, 0, 0),
    `TB_EMULATOR_BANK(SUBCH0_BG0_BA1, 0, 1),
    `TB_EMULATOR_BANK(SUBCH0_BG0_BA2, 0, 2),
    `TB_EMULATOR_BANK(SUBCH0_BG0_BA3, 0, 3),
    `TB_EMULATOR_BANK(SUBCH0_BG1_BA0, 0, 4),
    `TB_EMULATOR_BANK(SUBCH0_BG1_BA1, 0, 5),
    `TB_EMULATOR_BANK(SUBCH0_BG1_BA2, 0, 6),
    `TB_EMULATOR_BANK(SUBCH0_BG1_BA3, 0, 7),
    `TB_EMULATOR_BANK(SUBCH0_BG2_BA0, 0, 8),
    `TB_EMULATOR_BANK(SUBCH0_BG2_BA1, 0, 9),
    `TB_EMULATOR_BANK(SUBCH0_BG2_BA2, 0, 10),
    `TB_EMULATOR_BANK(SUBCH0_BG2_BA3, 0, 11),
    `TB_EMULATOR_BANK(SUBCH0_BG3_BA0, 0, 12),
    `TB_EMULATOR_BANK(SUBCH0_BG3_BA1, 0, 13),
    `TB_EMULATOR_BANK(SUBCH0_BG3_BA2, 0, 14),
    `TB_EMULATOR_BANK(SUBCH0_BG3_BA3, 0, 15),

    `TB_EMULATOR_BANK(SUBCH1_BG0_BA0, 1, 0),
    `TB_EMULATOR_BANK(SUBCH1_BG0_BA1, 1, 1),
    `TB_EMULATOR_BANK(SUBCH1_BG0_BA2, 1, 2),
    `TB_EMULATOR_BANK(SUBCH1_BG0_BA3, 1, 3),
    `TB_EMULATOR_BANK(SUBCH1_BG1_BA0, 1, 4),
    `TB_EMULATOR_BANK(SUBCH1_BG1_BA1, 1, 5),
    `TB_EMULATOR_BANK(SUBCH1_BG1_BA2, 1, 6),
    `TB_EMULATOR_BANK(SUBCH1_BG1_BA3, 1, 7),
    `TB_EMULATOR_BANK(SUBCH1_BG2_BA0, 1, 8),
    `TB_EMULATOR_BANK(SUBCH1_BG2_BA1, 1, 9),
    `TB_EMULATOR_BANK(SUBCH1_BG2_BA2, 1, 10),
    `TB_EMULATOR_BANK(SUBCH1_BG2_BA3, 1, 11),
    `TB_EMULATOR_BANK(SUBCH1_BG3_BA0, 1, 12),
    `TB_EMULATOR_BANK(SUBCH1_BG3_BA1, 1, 13),
    `TB_EMULATOR_BANK(SUBCH1_BG3_BA2, 1, 14),
    `TB_EMULATOR_BANK(SUBCH1_BG3_BA3, 1, 15)
  );

  for (genvar stack = 0; stack < 2; stack++) begin : g_stack
    bram_if low_bram[0:15]();
    ctrl_axis_if low_ctrl[0:15]();
    bram_if high_bram[0:15]();
    ctrl_axis_if high_ctrl[0:15]();
    hbm_dfi_if dfi[0:7]();

    // DUT bank tile handlers
    for (genvar ch = 0; ch < 8; ch++) begin : g_handler
      localparam int HANDLER = 8 * stack + ch;
      localparam int PC0 = 2 * ch;
      localparam int PC1 = 2 * ch + 1;

      bank_tile_handler_ch_phy #(
        .STACK_IDX(stack), .CH_IDX(ch), .OP_BA(ch), .OP_SID(0)
      ) u_handler (
        .clk(fast_clk), .rstn(rstn), .ready(handler_ready[HANDLER]),
        .PC0_CTRL_AXIS_data(high_ctrl[PC0].data),
        .PC0_CTRL_AXIS_valid(high_ctrl[PC0].valid), .PC0_CTRL_AXIS_ready(high_ctrl[PC0].ready),
        .PC0_BRAM_clk(high_bram[PC0].clk), .PC0_BRAM_addr(high_bram[PC0].addr),
        .PC0_BRAM_dout(high_bram[PC0].wdata), .PC0_BRAM_din(high_bram[PC0].rdata),
        .PC0_BRAM_we(high_bram[PC0].we), .PC0_BRAM_en(high_bram[PC0].en),
        .PC1_CTRL_AXIS_data(high_ctrl[PC1].data),
        .PC1_CTRL_AXIS_valid(high_ctrl[PC1].valid), .PC1_CTRL_AXIS_ready(high_ctrl[PC1].ready),
        .PC1_BRAM_clk(high_bram[PC1].clk), .PC1_BRAM_addr(high_bram[PC1].addr),
        .PC1_BRAM_dout(high_bram[PC1].wdata), .PC1_BRAM_din(high_bram[PC1].rdata),
        .PC1_BRAM_we(high_bram[PC1].we), .PC1_BRAM_en(high_bram[PC1].en),
        .dfi_init_complete(1'b1), .dfi_rst_buf_n(1'b1),
        .dfi_ctrlupd_req(1'b0), .dfi_phyupd_ack(1'b0),
        .apb_complete_0(1'b1), .apb_complete_1(1'b1),
        .DRAM_0_STAT_CATTRIP(1'b0), .DRAM_0_STAT_TEMP(7'd0),
        .DRAM_1_STAT_CATTRIP(1'b0), .DRAM_1_STAT_TEMP(7'd0),
        .dfi_aw_row_p0(dfi[ch].dfi_aw_row_p0), .dfi_aw_row_p1(dfi[ch].dfi_aw_row_p1),
        .dfi_aw_col_p0(dfi[ch].dfi_aw_col_p0), .dfi_aw_col_p1(dfi[ch].dfi_aw_col_p1),
        .dfi_dw_wrdata_p0(dfi[ch].dfi_dw_wrdata_p0), .dfi_dw_wrdata_p1(dfi[ch].dfi_dw_wrdata_p1),
        .dfi_dw_rddata_p0(dfi[ch].dfi_dw_rddata_p0), .dfi_dw_rddata_p1(dfi[ch].dfi_dw_rddata_p1),
        .dfi_dw_rddata_valid(dfi[ch].dfi_dw_rddata_valid),
        .dfi_init_start(), .dfi_aw_ck_p0(), .dfi_aw_ck_p1(), .dfi_aw_cke_p0(), .dfi_aw_cke_p1(),
        .dfi_dw_wrdata_mask_p0(), .dfi_dw_wrdata_mask_p1(), .dfi_dw_wrdata_dbi_p0(), .dfi_dw_wrdata_dbi_p1(),
        .dfi_dw_wrdata_par_p0(), .dfi_dw_wrdata_par_p1(), .dfi_dw_wrdata_par_en_p0(), .dfi_dw_wrdata_par_en_p1(),
        .dfi_dw_wrdata_dq_en_p0(), .dfi_dw_wrdata_dq_en_p1(), .dfi_dw_wrdata_dqs_p0(), .dfi_dw_wrdata_dqs_p1(),
        .dfi_aw_ck_dis(), .dfi_lp_pwr_e_req(), .dfi_lp_sr_e_req(), .dfi_lp_pwr_x_e_req(),
        .dfi_aw_tx_indx_ld(), .dfi_dw_tx_indx_ld(), .dfi_dw_rx_indx_ld(), .dfi_ctrlupd_ack(), .dfi_phyupd_req()
      );

      // Testbench DFI activity monitor
      always_ff @(posedge fast_clk) begin
        if (!rstn) begin
          traffic.dfi_reads[HANDLER] <= 1'b0;
          traffic.dfi_writes[HANDLER] <= 1'b0;
        end
        else if (handler_ready[HANDLER]) begin
          if (dfi[ch].dfi_aw_col_p0[3:0] == 4'h5 || dfi[ch].dfi_aw_col_p1[3:0] == 4'h5)
            traffic.dfi_reads[HANDLER] <= 1'b1;
          if (dfi[ch].dfi_aw_col_p0[3:0] == 4'h1 || dfi[ch].dfi_aw_col_p1[3:0] == 4'h1)
            traffic.dfi_writes[HANDLER] <= 1'b1;
        end
      end
    end

    // Testbench memory model for this stack
    tb_memory_backend u_backend (
      .clk(clk), .fast_clk(fast_clk), .rstn(rstn),
      .low_bram(low_bram), .high_bram(high_bram),
      .low_ctrl(low_ctrl), .high_ctrl(high_ctrl), .dfi(dfi)
    );
  end

  // Testbench traffic generator and scoreboard
  axi_64B_traffic_gen u_traffic_gen (.clk(clk), .rstn(rstn), .start(start), .axi(axi), .traffic(traffic));
  axi_64B_scoreboard u_scoreboard (.clk(clk), .rstn(rstn), .axi(axi), .traffic(traffic));

`ifdef VERILATOR
  initial begin
    if ($test$plusargs("WAVES")) begin
      $dumpfile("waves.fst");
      $dumpvars(0, tb_top);
    end
  end
`endif

  // Testbench clocks, reset, startup and timeout
  always #5ns clk = ~clk;
  always #1.25ns fast_clk = ~fast_clk;

  initial begin
    repeat (8) @(negedge clk);
    rstn = 1'b1;
    repeat (1024) begin
      @(negedge clk);
      if (&handler_ready) break;
    end
    if (handler_ready !== 16'hffff)
      $fatal(1, "Handler initialization timeout: ready=%h", handler_ready);
    start = 1'b1;
  end

  initial begin
    int timeout_cycles;
    if (!$value$plusargs("timeout_cycles=%d", timeout_cycles)) timeout_cycles = 1_000_000;
    if (timeout_cycles <= 0) $fatal(1, "+timeout_cycles must be positive");
    repeat (timeout_cycles) @(posedge clk);
    $fatal(1, "E2E timeout after %0d slow clock cycles", timeout_cycles);
  end
endmodule

`undef TB_EMULATOR_BANK
`default_nettype wire
