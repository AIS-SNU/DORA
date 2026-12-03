`timescale 1ns / 1ps

module tb_mess_ch;
  bit clk, fast_clk, rstn;
  logic [11:0] reg_addr;
  logic reg_write;
  logic [31:0] reg_wdata, reg_rdata;
  wire [15:0] handler_ready;
  wire [1:0] phy_cs;
  wire [1:0][3:0] phy_ca_r, phy_ca_f;
  wire [1:0][47:0] phy_read_dq, phy_write_dq;

  mess_ch_32B_if mem_ch ();

  mess_ch_runner_wrapper u_mess_test (
    .clk(clk),
    .rstn(rstn),
    .reg_addr(reg_addr),
    .reg_write(reg_write),
    .reg_wdata(reg_wdata),
    .reg_rdata(reg_rdata),
    .ch_valid(mem_ch.valid),
    .ch_ready(mem_ch.ready),
    .ch_write(mem_ch.write),
    .ch_addr(mem_ch.addr),
    .ch_id(mem_ch.id),
    .ch_wdata(mem_ch.wdata),
    .ch_rvalid(mem_ch.rvalid),
    .ch_rid(mem_ch.rid),
    .ch_rdata(mem_ch.rdata),
    .ch_wr_done(mem_ch.wr_done)
  );

  mem_ctrl_ch_32B_wrapper u_memory_controller (
    .clk(clk),
    .rstn(rstn),
    .ch_valid(mem_ch.valid),
    .ch_ready(mem_ch.ready),
    .ch_write(mem_ch.write),
    .ch_addr(mem_ch.addr),
    .ch_id(mem_ch.id),
    .ch_wdata(mem_ch.wdata),
    .ch_rvalid(mem_ch.rvalid),
    .ch_rid(mem_ch.rid),
    .ch_rdata(mem_ch.rdata),
    .ch_wr_done(mem_ch.wr_done),
    .LP_CH0_PHY_CS(phy_cs[0]),
    .LP_CH0_PHY_CA_r(phy_ca_r[0]),
    .LP_CH0_PHY_CA_f(phy_ca_f[0]),
    .LP_CH0_PHY_DQ_in_0_r(phy_read_dq[0][11:0]),
    .LP_CH0_PHY_DQ_in_0_f(phy_read_dq[0][23:12]),
    .LP_CH0_PHY_DQ_in_1_r(phy_read_dq[0][35:24]),
    .LP_CH0_PHY_DQ_in_1_f(phy_read_dq[0][47:36]),
    .LP_CH0_PHY_DQ_out_0_r(phy_write_dq[0][11:0]),
    .LP_CH0_PHY_DQ_out_0_f(phy_write_dq[0][23:12]),
    .LP_CH0_PHY_DQ_out_1_r(phy_write_dq[0][35:24]),
    .LP_CH0_PHY_DQ_out_1_f(phy_write_dq[0][47:36]),
    .LP_CH1_PHY_CS(phy_cs[1]),
    .LP_CH1_PHY_CA_r(phy_ca_r[1]),
    .LP_CH1_PHY_CA_f(phy_ca_f[1]),
    .LP_CH1_PHY_DQ_in_0_r(phy_read_dq[1][11:0]),
    .LP_CH1_PHY_DQ_in_0_f(phy_read_dq[1][23:12]),
    .LP_CH1_PHY_DQ_in_1_r(phy_read_dq[1][35:24]),
    .LP_CH1_PHY_DQ_in_1_f(phy_read_dq[1][47:36]),
    .LP_CH1_PHY_DQ_out_0_r(phy_write_dq[1][11:0]),
    .LP_CH1_PHY_DQ_out_0_f(phy_write_dq[1][23:12]),
    .LP_CH1_PHY_DQ_out_1_r(phy_write_dq[1][35:24]),
    .LP_CH1_PHY_DQ_out_1_f(phy_write_dq[1][47:36])
  );

  for (genvar sc = 0; sc < 2; sc++) begin : g_stack
    lp_phy_subch_if phy();
    bram_if low_bram[0:15](), high_bram[0:15]();
    ctrl_axis_if low_ctrl[0:15](), high_ctrl[0:15]();
    hbm_dfi_if dfi[0:7]();
    assign phy.cs = phy_cs[sc];
    assign phy.ca_r = phy_ca_r[sc];
    assign phy.ca_f = phy_ca_f[sc];
    assign phy.write_dq = phy_write_dq[sc];
    assign phy_read_dq[sc] = phy.read_dq;

    emulator_top_core u_emulator (
      .clk(clk), .rstn(rstn), .lp_subch_phy(phy), .bank_ctrl(low_ctrl), .bank_bram(low_bram)
    );

    for (genvar ch = 0; ch < 8; ch++) begin : g_hbm
      assign dfi[ch].dfi_init_complete = 1'b1;
      assign dfi[ch].dfi_rst_buf_n = 1'b1;
      assign dfi[ch].apb_complete_0 = 1'b1;
      assign dfi[ch].apb_complete_1 = 1'b1;
      assign dfi[ch].dfi_ctrlupd_req = 1'b0;
      assign dfi[ch].dfi_phyupd_ack = 1'b0;
      assign dfi[ch].DRAM_0_STAT_CATTRIP = 1'b0;
      assign dfi[ch].DRAM_1_STAT_CATTRIP = 1'b0;
      assign dfi[ch].DRAM_0_STAT_TEMP = '0;
      assign dfi[ch].DRAM_1_STAT_TEMP = '0;

      bank_tile_handler_ch_phy_core u_handler (
        .clk(fast_clk), .rstn(rstn), .ready(handler_ready[8*sc+ch]), .hbm(dfi[ch]),
        .pc0_ctrl(high_ctrl[2*ch]), .pc0_bram(high_bram[2*ch]),
        .pc1_ctrl(high_ctrl[2*ch+1]), .pc1_bram(high_bram[2*ch+1])
      );
    end

    tb_memory_backend u_memory (
      .clk(clk), .fast_clk(fast_clk), .rstn(rstn), .low_bram(low_bram), .high_bram(high_bram),
      .low_ctrl(low_ctrl), .high_ctrl(high_ctrl), .dfi(dfi)
    );
  end

  always #5ns clk = ~clk;
  always #1.25ns fast_clk = ~fast_clk;

  task automatic write_reg(input logic [11:0] addr, input logic [31:0] data);
    @(negedge clk);
    reg_addr = addr;
    reg_wdata = data;
    reg_write = 1;
    @(negedge clk);
    reg_write = 0;
  endtask

  task automatic read_count(input logic [11:0] addr, output longint unsigned value);
    reg_addr = addr;
    #1ns;
    value[31:0] = reg_rdata;
    reg_addr = addr + 12'd4;
    #1ns;
    value[63:32] = reg_rdata;
  endtask

  longint unsigned tick, probe_start, last_probe_tick, observed_latency, observed_probes;
  longint unsigned bg_read_ticks[$], bg_write_ticks[$];
  logic [255:0] last_probe_data;
  bit probe_inflight;
  longint unsigned probe_latencies[$];
  int unsigned bg_requests, reads[16], read_pct, nop, nop_frac, warmup, samples;

  // Check each leaf address, data beat and completion independently
  int unsigned leaf_ar[2], leaf_aw[2], leaf_w[2], leaf_r[2], leaf_b[2];
  for (genvar sc = 0; sc < 2; sc++) begin : g_monitor
    `define LEAF u_memory_controller.u_adapter.u_channel.mem_subch[sc]
    wire [31:0] local_addr;
    assign local_addr = mem_ch.addr >> 6 << 5;
    always @(posedge clk) begin
      if (rstn) begin
        if (`LEAF.arvalid && `LEAF.arready) begin
          if (mem_ch.addr[5] != 1'(sc) || `LEAF.araddr != local_addr || `LEAF.arid != mem_ch.id || mem_ch.write) $fatal(1, "Read route SC%0d", sc);
          leaf_ar[sc]++;
        end
        if (`LEAF.awvalid && `LEAF.awready) begin
          if (mem_ch.addr[5] != 1'(sc) || `LEAF.awaddr != local_addr || `LEAF.awid != mem_ch.id || !mem_ch.write) $fatal(1, "Write route SC%0d", sc);
          leaf_aw[sc]++;
        end
        if (`LEAF.wvalid && `LEAF.wready) begin
          if (mem_ch.addr[5] != 1'(sc) || `LEAF.wdata != mem_ch.wdata || `LEAF.wid != mem_ch.id) $fatal(1, "Write beat SC%0d", sc);
          leaf_w[sc]++;
        end
        if (`LEAF.rvalid && `LEAF.rready) begin
          if (!mem_ch.rvalid || `LEAF.rid != mem_ch.rid || `LEAF.rdata !== mem_ch.rdata) $fatal(1, "Read return SC%0d", sc);
          leaf_r[sc]++;
        end
        if (`LEAF.bvalid) leaf_b[sc]++;
        if (`LEAF.bvalid != mem_ch.wr_done[sc]) $fatal(1, "Write completion SC%0d", sc);
      end
    end
    `undef LEAF
  end

  task automatic check_stream_address(input logic [31:0] addr);
    int unsigned bank, slot;
    bank = (bg_requests / 2) % 16;
    slot = bg_requests / 32 + bank * 4;
    if (addr[4:0] != 0 || addr[5] != bg_requests[0] || addr[14:13] != bank[1:0] || {addr[15],addr[6]} != bank[3:2] ||
        addr[12:7] != slot[5:0] || addr[31:16] != 16'(slot / 64))
      $fatal(1, "Background address %h at request %0d", addr, bg_requests);
    bg_requests++;
  endtask

  int unsigned ch_reads, ch_writes;
  longint unsigned stream_turns, next_stream_turn_q16;
  always @(posedge clk) begin
    if (rstn) begin
      tick++;
      if (u_mess_test.u_adapter.u_runner.active && !u_mess_test.u_adapter.u_runner.final_response && !u_mess_test.u_adapter.u_runner.probe_turn) begin
        if (mem_ch.valid != (nop != 0 && stream_turns == (next_stream_turn_q16 >> 16))) $fatal(1, "Wrong background issue interval at stream turn %0d", stream_turns);
        if (!mem_ch.valid || mem_ch.ready) stream_turns++;
        if (mem_ch.valid && mem_ch.ready) next_stream_turn_q16 += {16'b0, nop, nop_frac[15:0]};
      end
      if (mem_ch.rvalid) begin
        if (reads[mem_ch.rid] == 0) $fatal(1, "Unmatched read response");
        reads[mem_ch.rid]--;
        if (mem_ch.rid == 0) begin
          if (!probe_inflight) $fatal(1, "Unmatched probe response");
          observed_latency += tick - probe_start;
          if (!$test$plusargs("mean_only")) probe_latencies.push_back(tick - probe_start);
          observed_probes++;
          last_probe_tick = tick;
          last_probe_data = mem_ch.rdata;
          probe_inflight = 0;
        end
        else bg_read_ticks.push_back(tick);
      end
      if (mem_ch.valid && mem_ch.ready) begin
        if (mem_ch.write) ch_writes++;
        else begin
          ch_reads++;
          reads[mem_ch.id]++;
        end
        if (mem_ch.id == 0) begin
          if (probe_inflight || mem_ch.write || mem_ch.addr[4:0] != 0) $fatal(1, "Invalid probe issue");
          probe_inflight = 1;
          probe_start = tick;
        end
        else check_stream_address(mem_ch.addr);
      end
      for (int sc = 0; sc < 2; sc++) begin
        if (mem_ch.wr_done[sc]) bg_write_ticks.push_back(tick);
      end
    end
  end

  initial begin
    longint unsigned cycles, probes, latency_sum, bg_reads, bg_writes, window_reads, window_writes, budget, warmup_end;
    if (!$value$plusargs("read_pct=%d", read_pct)) read_pct = 50;
    if (!$value$plusargs("nop=%d", nop)) nop = 1;
    if (!$value$plusargs("nop_frac=%d", nop_frac)) nop_frac = 0;
    if (!$value$plusargs("warmup=%d", warmup)) warmup = 10000;
    if (!$value$plusargs("samples=%d", samples)) samples = 512;
    repeat (8) @(negedge clk);
    rstn = 1;
    repeat (1024) begin
      @(negedge clk);
      if (&handler_ready) break;
    end
    if (!(&handler_ready)) $fatal(1, "HBM initialization timeout");
    reg_addr = 12'h0d8;
    #1ns;
    if (reg_rdata != 32'h4d433332) $fatal(1, "Unexpected runner ID");

    reg_addr = 12'h0dc;
    #1ns;
    if (!$test$plusargs("mean_only") && samples > reg_rdata) $fatal(1, "%0d probes exceed p50 capture depth %0d", samples, reg_rdata);

    write_reg(12'h008, read_pct);
    write_reg(12'h00c, nop);
    // Configure the fraction on the idle register cycle to preserve the sweep start time
    reg_addr = 12'h0d0;
    reg_wdata = nop_frac;
    reg_write = 1;
    write_reg(12'h010, warmup);
    write_reg(12'h018, samples);
    write_reg(12'h000, 1);
    warmup_end = tick + 64'(warmup);
    reg_addr = 12'h004;
    budget = tick + 64'(warmup) + 20000 * 64'(samples) + 50000;
    do begin
      repeat (64) @(negedge clk);
      if (tick > budget) $fatal(1, "Timeout at %0d completed probes", observed_probes);
    end while (!reg_rdata[1]);

    read_count(12'h080, cycles);
    read_count(12'h088, probes);
    read_count(12'h090, latency_sum);
    read_count(12'h0b8, bg_reads);
    read_count(12'h0c0, bg_writes);
    if (last_probe_tick <= warmup_end || cycles != last_probe_tick - warmup_end)
      $fatal(1, "Probe window mismatch, counter %0d, observed %0d", cycles, last_probe_tick - warmup_end);
    if (probes != 64'(samples) || probes != observed_probes || latency_sum != observed_latency)
      $fatal(1, "Probe counter mismatch, cycles %0d, probes %0d/%0d, latency sum %0d/%0d", cycles, probes, observed_probes, latency_sum, observed_latency);
    for (int id = 0; id < 16; id++) begin
      if (reads[id] != 0) $fatal(1, "Stream %0d did not drain", id);
    end
    if (leaf_aw[0] + leaf_aw[1] != ch_writes || leaf_ar[0] + leaf_ar[1] != ch_reads) $fatal(1, "Channel request count mismatch");
    for (int sc = 0; sc < 2; sc++) begin
      if (leaf_aw[sc] != leaf_w[sc] || leaf_aw[sc] != leaf_b[sc] || leaf_ar[sc] != leaf_r[sc]) $fatal(1, "Subchannel %0d did not drain", sc);
      if (bg_requests >= 2 && leaf_ar[sc] + leaf_aw[sc] == 0) $fatal(1, "Idle subchannel %0d", sc);
    end
    foreach (bg_read_ticks[i]) begin
      if (bg_read_ticks[i] > warmup_end && bg_read_ticks[i] <= last_probe_tick) window_reads++;
    end
    foreach (bg_write_ticks[i]) begin
      if (bg_write_ticks[i] > warmup_end && bg_write_ticks[i] <= last_probe_tick) window_writes++;
    end
    if (bg_reads != window_reads || bg_writes != window_writes) $fatal(1, "Window counts R %0d/%0d W %0d/%0d", bg_reads, window_reads, bg_writes, window_writes);
    if ((nop == 0 && bg_requests != 0) || (read_pct == 100 && bg_writes != 0) || (read_pct == 0 && bg_reads != 0)) $fatal(1, "Unexpected traffic mix");
    for (int word_idx = 0; word_idx < 8; word_idx++) begin
      reg_addr = 12'h100 + 12'(word_idx * 4);
      #1ns;
      if (reg_rdata !== last_probe_data[32*word_idx+:32]) $fatal(1, "Probe data readback mismatch");
    end
    if (!$test$plusargs("mean_only")) begin
      longint unsigned sample_value;
      foreach (probe_latencies[i]) begin
        if (i % 256 == 0) write_reg(12'h0e0, i / 256);
        reg_addr = 12'h800 + 12'((i % 256) * 8);
        @(negedge clk);
        sample_value[31:0] = reg_rdata;
        reg_addr = reg_addr + 12'd4;
        @(negedge clk);
        sample_value[63:32] = reg_rdata;
        if (sample_value !== probe_latencies[i]) $fatal(1, "Probe %0d latency %0d, expected %0d", i, sample_value, probe_latencies[i]);
      end
      probe_latencies.sort();
      $display("MESS32_P50 %0d %0d", probe_latencies[(samples-1)/2], probe_latencies[samples/2]);
    end
    $display("Subchannel requests SC0 R=%0d W=%0d, SC1 R=%0d W=%0d", leaf_ar[0], leaf_aw[0], leaf_ar[1], leaf_aw[1]);
    $display("MESS32 %0d %0d %0d %0d %0d", cycles, probes, latency_sum, bg_reads, bg_writes);
    $finish;
  end
endmodule
