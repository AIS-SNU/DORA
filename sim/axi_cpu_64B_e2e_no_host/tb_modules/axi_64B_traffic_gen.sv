`timescale 1ns / 1ps

module axi_64B_traffic_gen (
    input logic clk,
    input logic rstn,
    input logic start,
    tb_axi_if axi,
    tb_traffic_state_if traffic
  );
  import tb_address_pkg::*;

  typedef struct packed {
    int slot;
    int version;
  } write_t;
  write_t write_data[$];
  int setup_goal, read_goal, write_goal;
  int setup_sent, reads_sent, writes_sent;
  int progress_interval, last_reported;
  int aw_slot, ar_slot, aw_delay, cycle, drain_cycles;
  bit aw_pending, ar_pending, upper;
  bit aw_taken, ar_taken, w_taken;
  int unsigned rng;

  function automatic int unsigned random_word();
    rng ^= rng << 13;
    rng ^= rng >> 17;
    rng ^= rng << 5;
    return rng;
  endfunction

  function automatic logic [255:0] payload(input write_t item, input bit high);
    logic [31:0] word_value;
    for (int lane = 0; lane < 8; lane++) begin
      word_value = (32'h1f123bb5 * (item.version + 1)) ^ (32'h85ebca6b * (lane + int'(high)*8 + 1)) ^ (item.slot * 32'h9e3779b9) ^ traffic.seed;
      payload[lane*32+:32] = word_value ^ (word_value >> 15);
    end
  endfunction

  function automatic int select_block(input bit is_read, input int unsigned sample_value);
    int candidates[BLOCKS];
    int count;
    bit legal;
    count = 0;
    for (int slot = 0; slot < BLOCKS; slot++) begin
      if (is_read) begin
        legal = !traffic.check_integrity || (traffic.written[slot] && !traffic.writing[slot] && !(aw_pending && aw_slot == slot));
      end
      else begin
        legal = !traffic.writing[slot] && (!traffic.check_integrity || (!traffic.reading[slot] && !(ar_pending && ar_slot == slot)));
      end
      if (legal) begin
        candidates[count] = slot;
        count++;
      end
    end
    if (count == 0) return -1;
    return candidates[sample_value % count];
  endfunction

  task automatic issue_write(input int slot);
    write_t entry;
    aw_slot = slot;
    aw_pending = 1;
    axi.awaddr = block_addr(slot);
    axi.awid = 4'(random_word());
    aw_delay = int'(random_word() % 3);
    entry.slot = slot;
    entry.version = setup_sent + writes_sent;
    write_data.push_back(entry);
  endtask

  task automatic issue_read(input int slot);
    ar_slot = slot;
    ar_pending = 1;
    axi.araddr = block_addr(slot);
    axi.arid = 4'(random_word());
  endtask

  always @(posedge clk) begin
    aw_taken <= rstn && axi.awvalid && axi.awready;
    ar_taken <= rstn && axi.arvalid && axi.arready;
    w_taken <= rstn && axi.wvalid && axi.wready;
  end

  initial begin
    int check_option;
    if (!$value$plusargs("READ_PCT=%d", traffic.read_pct)) traffic.read_pct = 50;
    if (!$value$plusargs("CHECK_INTEGRITY=%d", check_option)) check_option = 1;
    traffic.check_integrity = check_option == 1;
    if (!$value$plusargs("OPS=%d", traffic.ops)) traffic.ops = 200;
    if (!$value$plusargs("SEED=%d", traffic.seed)) traffic.seed = 1;
    if (traffic.read_pct < 0 || traffic.read_pct > 100 || check_option < 0 || check_option > 1 || traffic.ops < 1 || traffic.ops > 10000000) $fatal(1, "Invalid traffic options");
    read_goal = int'((longint'(traffic.ops) * traffic.read_pct + 50) / 100);
    write_goal = traffic.ops - read_goal;
    setup_goal = (traffic.check_integrity && read_goal != 0) ? SETUP_BLOCKS : 0;
    progress_interval = (traffic.ops + 9) / 10;
    if (progress_interval > 1000) progress_interval = 1000;
    rng = traffic.seed == 0 ? 32'h62717baf : traffic.seed;
    $display("E2E CONFIG read_pct=%0d check_integrity=%0d ops=%0d seed=%0d setup_writes=%0d", traffic.read_pct, traffic.check_integrity, traffic.ops, traffic.seed, setup_goal);
    $fflush();
  end

  always @(negedge clk) begin : report_progress
    int writes_done, completed;
    if (!rstn) last_reported = 0;
    else if (start && traffic.b_count >= setup_goal) begin
      writes_done = traffic.b_count - setup_goal;
      completed = traffic.r_count + writes_done;
      if (completed > last_reported && (completed - last_reported >= progress_interval || completed == traffic.ops)) begin
        $write("E2E PROGRESS completed=%0d/%0d reads=%0d/%0d writes=%0d/%0d matched_reads=", completed, traffic.ops, traffic.r_count, read_goal, writes_done, write_goal);
        if (traffic.check_integrity) $display("%0d", traffic.compared);
        else $display("off");
        $fflush();
        last_reported = completed;
      end
    end
  end

  always @(negedge clk) begin : drive
    int reads_left, writes_left, slot;
    int unsigned timing, address_sample;
    bit choose_read;
    write_t entry;
    if (!rstn) begin
      axi.awvalid = 0;
      axi.awaddr = 0;
      axi.awid = 0;
      axi.arvalid = 0;
      axi.araddr = 0;
      axi.arid = 0;
      axi.wvalid = 0;
      axi.wdata = 0;
      axi.wlast = 0;
      axi.rready = 0;
      axi.bready = 0;
      aw_pending = 0;
      ar_pending = 0;
      upper = 0;
      write_data.delete();
      reads_sent = 0;
      writes_sent = 0;
      setup_sent = 0;
      cycle = 0;
      drain_cycles = 0;
    end
    else if (start) begin
      cycle++;
      if (aw_taken) begin
        aw_pending = 0;
        axi.awvalid = 0;
      end
      if (ar_taken) begin
        ar_pending = 0;
        axi.arvalid = 0;
      end
      if (w_taken) begin
        axi.wvalid = 0;
        if (upper) entry = write_data.pop_front();
        upper = !upper;
      end

      if (setup_sent < setup_goal) begin
        if (!aw_pending) begin
          issue_write(setup_sent);
          setup_sent++;
        end
      end
      else if (traffic.b_count >= setup_goal) begin
        reads_left = read_goal - reads_sent;
        writes_left = write_goal - writes_sent;
        if (reads_left + writes_left != 0) begin
          choose_read = (random_word() % (reads_left + writes_left)) < reads_left;
          if (aw_pending || writes_left == 0) choose_read = 1;
          if (ar_pending || reads_left == 0) choose_read = 0;
          address_sample = random_word();
          if (choose_read && reads_left != 0 && !ar_pending) begin
            slot = select_block(1, address_sample);
            if (slot >= 0) begin
              issue_read(slot);
              reads_sent++;
            end
          end
          else if (!choose_read && writes_left != 0 && !aw_pending) begin
            slot = select_block(0, address_sample);
            if (slot >= 0) begin
              issue_write(slot);
              writes_sent++;
            end
          end
        end
      end

      timing = random_word();
      if (aw_pending && aw_delay == 0) axi.awvalid = 1;
      if (aw_pending && aw_delay > 0) aw_delay--;
      axi.arvalid = ar_pending;
      if (!axi.wvalid && write_data.size() != 0 && timing[2:0] != 0) begin
        axi.wvalid = 1;
        axi.wdata = payload(write_data[0], upper);
        axi.wlast = upper;
      end
      axi.rready = cycle % 89 >= 27 && timing[5:4] != 0;
      axi.bready = cycle % 71 >= 19 && timing[7:6] != 0;

      if (setup_sent == setup_goal && reads_sent == read_goal && writes_sent == write_goal && traffic.r_count == read_goal && traffic.b_count == setup_goal + write_goal) begin
        axi.rready = 1;
        axi.bready = 1;
        drain_cycles++;
        if (drain_cycles == 8) begin
          if (aw_pending || ar_pending || write_data.size() != 0 || traffic.writing != '0 || traffic.reading != '0 || traffic.aw_count != setup_goal + write_goal || traffic.ar_count != read_goal) $fatal(1, "Transactions remain after drain");
          if (traffic.compared != (traffic.check_integrity ? read_goal : 0)) $fatal(1, "Unexpected comparison count");
          if (setup_goal != 0 && ((|traffic.dfi_reads) !== 1'b1 || (|traffic.dfi_writes) !== 1'b1)) $fatal(1, "Missing DFI read or write activity");
          $display("E2E COVERAGE outstanding_peak=%0d r_stall_cycles=%0d b_stall_cycles=%0d dfi_read_mask=%h dfi_write_mask=%h", traffic.peak_outstanding, traffic.r_stall_cycles, traffic.b_stall_cycles, traffic.dfi_reads, traffic.dfi_writes);
          $display("E2E PASS reads=%0d writes=%0d setup_writes=%0d checked=%0d seed=%0d", reads_sent, writes_sent, setup_sent, traffic.compared, traffic.seed);
          $finish;
        end
      end
    end
  end
endmodule
