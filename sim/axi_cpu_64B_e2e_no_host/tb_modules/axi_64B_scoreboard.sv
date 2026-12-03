`timescale 1ns / 1ps

module axi_64B_scoreboard (
    input logic clk,
    input logic rstn,
    tb_axi_if axi,
    tb_traffic_state_if traffic
  );
  import tb_address_pkg::*;

  typedef struct packed {
    logic [32:0] addr;
    logic [511:0] data;
  } read_t;

  int aw_order[$];
  int writes_by_id[16][$];
  read_t reads_by_id[16][$];
  int reads_pending[BLOCKS];
  logic [511:0] saved_data[BLOCKS], pending_data[BLOCKS];
  bit [BLOCKS-1:0] write_data_done;
  bit [15:0] rd_upper;
  bit wr_upper;

  bit hold_ar, hold_aw, hold_w, hold_r, hold_b;
  logic [36:0] saved_ar, saved_aw;
  logic [256:0] saved_w;
  logic [262:0] saved_r;
  logic [5:0] saved_b;

  always @(posedge clk) begin : monitor
    int slot, id, outstanding;
    read_t read_req;
    logic [255:0] expected_beat;
    if (!rstn) begin
      aw_order.delete();
      for (int i = 0; i < 16; i++) begin
        writes_by_id[i].delete();
        reads_by_id[i].delete();
      end
      foreach (reads_pending[i]) reads_pending[i] = 0;
      traffic.written = '0;
      traffic.writing = '0;
      traffic.reading = '0;
      traffic.aw_count = 0;
      traffic.ar_count = 0;
      traffic.b_count = 0;
      traffic.r_count = 0;
      traffic.compared = 0;
      traffic.peak_outstanding = 0;
      traffic.r_stall_cycles = 0;
      traffic.b_stall_cycles = 0;
      write_data_done = '0;
      wr_upper = 0;
      rd_upper = '0;
      {hold_ar, hold_aw, hold_w, hold_r, hold_b} = '0;
    end
    else begin
      if (hold_aw && ({axi.awvalid, axi.awaddr, axi.awid} !== {1'b1, saved_aw})) $fatal(1, "AW changed during stall");
      if (hold_ar && ({axi.arvalid, axi.araddr, axi.arid} !== {1'b1, saved_ar})) $fatal(1, "AR changed during stall");
      if (hold_w && ({axi.wvalid, axi.wdata, axi.wlast} !== {1'b1, saved_w})) $fatal(1, "W changed during stall");
      if (hold_r && ({axi.rvalid, axi.rdata, axi.rid, axi.rlast, axi.rresp} !== {1'b1, saved_r})) $fatal(1, "R changed during stall");
      if (hold_b && ({axi.bvalid, axi.bid, axi.bresp} !== {1'b1, saved_b})) $fatal(1, "B changed during stall");
      hold_aw = axi.awvalid && !axi.awready;
      hold_ar = axi.arvalid && !axi.arready;
      hold_w = axi.wvalid && !axi.wready;
      hold_r = axi.rvalid && !axi.rready;
      hold_b = axi.bvalid && !axi.bready;
      saved_aw = {axi.awaddr, axi.awid};
      saved_ar = {axi.araddr, axi.arid};
      saved_w = {axi.wdata, axi.wlast};
      saved_r = {axi.rdata, axi.rid, axi.rlast, axi.rresp};
      saved_b = {axi.bid, axi.bresp};
      if (hold_r) traffic.r_stall_cycles++;
      if (hold_b) traffic.b_stall_cycles++;

      if (axi.bvalid) begin
        id = int'(axi.bid);
        if ($isunknown(axi.bid) || writes_by_id[id].size() == 0 || axi.bresp !== 2'b00) $fatal(1, "Unexpected B response ID %h", axi.bid);
        slot = writes_by_id[id][0];
        if (!write_data_done[slot]) $fatal(1, "Early B response for %h", block_addr(slot));
      end
      if (axi.rvalid) begin
        id = int'(axi.rid);
        if ($isunknown(axi.rid) || reads_by_id[id].size() == 0 || axi.rresp !== 2'b00) $fatal(1, "Unexpected R response ID %h", axi.rid);
        if (axi.rlast !== rd_upper[id]) $fatal(1, "Incorrect RLAST for ID %d", id);
      end

      if (axi.awvalid && axi.awready) begin
        slot = block_index(axi.awaddr);
        if (axi.awaddr !== block_addr(slot) || traffic.writing[slot]) $fatal(1, "Invalid AW address %h", axi.awaddr);
        if (traffic.check_integrity && traffic.reading[slot]) $fatal(1, "Overwrite during checked read at %h", axi.awaddr);
        aw_order.push_back(slot);
        writes_by_id[axi.awid].push_back(slot);
        traffic.writing[slot] = 1;
        traffic.aw_count++;
      end
      if (axi.wvalid && axi.wready) begin
        if (aw_order.size() == 0 || axi.wlast !== wr_upper) $fatal(1, "Unexpected W beat or WLAST");
        slot = aw_order[0];
        pending_data[slot][int'(wr_upper)*256+:256] = axi.wdata;
        if (wr_upper) begin
          slot = aw_order.pop_front();
          write_data_done[slot] = 1;
        end
        wr_upper = !wr_upper;
      end
      if (axi.bvalid && axi.bready) begin
        id = int'(axi.bid);
        slot = writes_by_id[id].pop_front();
        saved_data[slot] = pending_data[slot];
        write_data_done[slot] = 0;
        traffic.writing[slot] = 0;
        traffic.written[slot] = 1;
        traffic.b_count++;
      end
      if (axi.arvalid && axi.arready) begin
        slot = block_index(axi.araddr);
        if (axi.araddr !== block_addr(slot)) $fatal(1, "Invalid AR address %h", axi.araddr);
        if (traffic.check_integrity && (!traffic.written[slot] || traffic.writing[slot])) $fatal(1, "Unchecked address selected for integrity read %h", axi.araddr);
        read_req.addr = axi.araddr;
        read_req.data = saved_data[slot];
        reads_by_id[axi.arid].push_back(read_req);
        reads_pending[slot]++;
        traffic.reading[slot] = 1;
        traffic.ar_count++;
      end
      if (axi.rvalid && axi.rready) begin
        id = int'(axi.rid);
        read_req = reads_by_id[id][0];
        expected_beat = read_req.data[int'(rd_upper[id])*256+:256];
        if (traffic.check_integrity && axi.rdata !== expected_beat) $fatal(1, "Read mismatch addr=%h id=%0d beat=%0d expected=%h actual=%h", read_req.addr, id, rd_upper[id], expected_beat, axi.rdata);
        if (rd_upper[id]) begin
          read_req = reads_by_id[id].pop_front();
          slot = block_index(read_req.addr);
          reads_pending[slot]--;
          traffic.reading[slot] = reads_pending[slot] != 0;
          traffic.r_count++;
          if (traffic.check_integrity) traffic.compared++;
        end
        rd_upper[id] = !rd_upper[id];
      end
      outstanding = traffic.aw_count + traffic.ar_count - traffic.b_count - traffic.r_count;
      if (outstanding > traffic.peak_outstanding) traffic.peak_outstanding = outstanding;
    end
  end
endmodule
