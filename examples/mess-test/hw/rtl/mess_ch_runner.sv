`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"

// Native 32-byte MESS traffic across one LPDDR6 channel
module mess_ch_runner (
    input  logic        clk,
    input  logic        rstn,
    input  logic [11:0] reg_addr,
    input  logic        reg_write,
    input  logic [31:0] reg_wdata,
    output logic [31:0] reg_rdata,
    mess_ch_32B_if.master mem_ch
);
  typedef enum logic [2:0] {IDLE, WARMUP, MEASURE, DRAIN, DONE} state_t;
  state_t state;
  wire active, busy, start;
  assign active = (state == WARMUP) || (state == MEASURE);
  assign busy = active || (state == DRAIN);
  assign start = reg_write && reg_addr == 12'h000 && reg_wdata[0] && !busy;

  logic [6:0] read_percent;
  logic [31:0] nop_interval, warmup_cycles, sample_target;
  logic [15:0] nop_fraction;
  logic [63:0] measure_cycles, sample_count, latency_sum, bg_reads, bg_writes;
  logic [255:0] last_probe_data;
  localparam int SAMPLE_ADDR_BITS = 14;
  localparam int SAMPLE_DEPTH = 1 << SAMPLE_ADDR_BITS;
  logic [SAMPLE_ADDR_BITS-9:0] sample_page;
  logic [63:0] sample_read_data;

  always_ff @(posedge clk) begin
    if (!rstn) begin
      read_percent <= 7'd100;
      nop_interval <= 1;
      nop_fraction <= 0;
      warmup_cycles <= 10000;
      sample_target <= 1;
      sample_page <= '0;
    end
    else if (reg_write && !busy) begin
      case (reg_addr)
        12'h008: read_percent <= reg_wdata > 100 ? 7'd100 : reg_wdata[6:0];
        12'h00c: nop_interval <= reg_wdata;
        12'h0d0: nop_fraction <= reg_wdata[15:0];
        12'h010: warmup_cycles <= reg_wdata;
        12'h018: sample_target <= reg_wdata;
        12'h0e0: sample_page <= reg_wdata[SAMPLE_ADDR_BITS-9:0];
        default: ;
      endcase
    end
  end

  always_comb begin
    case (reg_addr)
      12'h004: reg_rdata = {30'b0, state == DONE, busy};
      12'h008: reg_rdata = {25'b0, read_percent};
      12'h00c: reg_rdata = nop_interval;
      12'h0d0: reg_rdata = {16'b0, nop_fraction};
      12'h010: reg_rdata = warmup_cycles;
      12'h018: reg_rdata = sample_target;
      12'h080: reg_rdata = measure_cycles[31:0];
      12'h084: reg_rdata = measure_cycles[63:32];
      12'h088: reg_rdata = sample_count[31:0];
      12'h08c: reg_rdata = sample_count[63:32];
      12'h090: reg_rdata = latency_sum[31:0];
      12'h094: reg_rdata = latency_sum[63:32];
      12'h0b8: reg_rdata = bg_reads[31:0];
      12'h0bc: reg_rdata = bg_reads[63:32];
      12'h0c0: reg_rdata = bg_writes[31:0];
      12'h0c4: reg_rdata = bg_writes[63:32];
      12'h0dc: reg_rdata = SAMPLE_DEPTH;
      12'h0d8: reg_rdata = 32'h4d433332;
      12'h100, 12'h104, 12'h108, 12'h10c,
      12'h110, 12'h114, 12'h118, 12'h11c:
        reg_rdata = last_probe_data[reg_addr[4:2]*32 +: 32];
      default: reg_rdata = reg_addr[11] ? (reg_addr[2] ? sample_read_data[63:32] : sample_read_data[31:0]) : '0;
    endcase
  end

  // Independent deterministic generators advance only when their request is accepted
  function automatic logic [31:0] random_next(input logic [31:0] value);
    logic [31:0] x;
    x = value ^ (value << 13);
    x = x ^ (x >> 17);
    return x ^ (x << 5);
  endfunction

  logic [31:0] mix_rng, probe_rng;
  wire [22:0] scaled_mix;
  wire stream_read;
  wire [31:0] probe_addr;
  assign scaled_mix = mix_rng[31:16] * 7'd100;
  assign stream_read = scaled_mix[22:16] < read_percent;
  assign probe_addr = {probe_rng[31:5], 5'b0};

  logic [26:0] stream_index;
  logic [`STREAM_ID_WIDTH-1:0] stream_id;
  wire [3:0] flat_bank;
  wire [21:0] row_col;
  wire [31:0] stream_addr;
  // {BG, BA}, with a four-column offset per bank that carries into the row
  assign flat_bank = stream_index[4:1];
  assign row_col = stream_index[26:5] + {16'b0, flat_bank, 2'b0};
  assign stream_addr = {row_col[21:6], flat_bank[3], flat_bank[1:0], row_col[5:0], flat_bank[2], stream_index[0], 5'b0};

  logic probe_turn, probe_inflight, request_held;
  logic [31:0] warmup_left, nop_turns_left;
  logic [15:0] nop_fraction_accum;
  wire [16:0] nop_fraction_sum;
  assign nop_fraction_sum = {1'b0, nop_fraction_accum} + {1'b0, nop_fraction};
  logic [63:0] probe_start;
  logic [15:0] pending_reads, pending_writes;
  wire probe_response, bg_read_response, final_response;
  wire [1:0] wr_done_count;
  assign probe_response = mem_ch.rvalid && mem_ch.rid == 0 && probe_inflight;
  assign bg_read_response = mem_ch.rvalid && mem_ch.rid != 0;
  assign wr_done_count = {1'b0, mem_ch.wr_done[0]} + {1'b0, mem_ch.wr_done[1]};
  assign final_response = probe_response && sample_count[31:0] == sample_target - 1'b1;

  // Save one accepted-to-response latency per completed probe
  wire [63:0] probe_latency;
  assign probe_latency = measure_cycles - probe_start;
  (* ram_style = "block" *) logic [63:0] sample_ram [0:SAMPLE_DEPTH-1];
  always_ff @(posedge clk) begin
    if (state == MEASURE && probe_response && sample_count < 64'(SAMPLE_DEPTH))
      sample_ram[sample_count[SAMPLE_ADDR_BITS-1:0]] <= probe_latency;
    if (reg_addr[11]) sample_read_data <= sample_ram[{sample_page, reg_addr[10:3]}];
  end

  // Finish a stalled transfer during drain and stop new requests at cutoff
  wire eligible, offer, write_turn;
  assign eligible = probe_turn ? (state == MEASURE && (!probe_inflight || probe_response))
                               : (nop_interval != 0 && nop_turns_left == 0);
  assign offer = request_held || (active && eligible && !final_response);
  assign write_turn = !probe_turn && !stream_read;
  assign mem_ch.valid = offer;
  assign mem_ch.write = write_turn;
  assign mem_ch.addr = probe_turn ? probe_addr : stream_addr;
  assign mem_ch.id = probe_turn ? '0 : stream_id;
  assign mem_ch.wdata = {8{stream_addr}};

  wire accepted;
  assign accepted = mem_ch.valid && mem_ch.ready;

  always_ff @(posedge clk) begin
    if (!rstn || start) begin
      state <= IDLE;
      if (rstn && start) begin
        if (sample_target == 0) state <= DONE;
        else state <= warmup_cycles == 0 ? MEASURE : WARMUP;
      end
      warmup_left <= warmup_cycles;
      nop_turns_left <= 0;
      nop_fraction_accum <= 0;
      probe_turn <= 0;
      request_held <= 0;
      stream_index <= 0;
      stream_id <= 1;
      mix_rng <= 32'h62ad_b5e1;
      probe_rng <= 32'hba74_231d;
      probe_inflight <= 0;
      probe_start <= 0;
      pending_reads <= 0;
      pending_writes <= 0;
      measure_cycles <= 0;
      sample_count <= 0;
      latency_sum <= 0;
      bg_reads <= 0;
      bg_writes <= 0;
      last_probe_data <= 0;
    end
    else if (busy) begin
      if (state == WARMUP) begin
        warmup_left <= warmup_left - 1'b1;
        if (warmup_left == 1) state <= MEASURE;
      end
      if (state == MEASURE) begin
        measure_cycles <= measure_cycles + 1'b1;
        if (bg_read_response) bg_reads <= bg_reads + 1'b1;
        bg_writes <= bg_writes + 64'(wr_done_count);
        if (probe_response) begin
          sample_count <= sample_count + 1'b1;
          latency_sum <= latency_sum + probe_latency;
          last_probe_data <= mem_ch.rdata;
          if (final_response) state <= DRAIN;
        end
      end
      if (state == DRAIN && !request_held && pending_reads == 0 && pending_writes == 0)
        state <= DONE;

      // A declined turn consumes a tick (NOP, warmup probe, or outstanding
      // probe). Backpressure instead keeps the request, type, ID and address
      request_held <= offer && !accepted;
      if (accepted || (active && !offer)) begin
        probe_turn <= !probe_turn;
        if (!probe_turn && nop_interval != 0) begin
          if (nop_turns_left != 0) nop_turns_left <= nop_turns_left - 1'b1;
          else if (accepted) begin
            // A fractional carry skips one extra stream turn
            nop_turns_left <= nop_interval - 1'b1 + 32'(nop_fraction_sum[16]);
            nop_fraction_accum <= nop_fraction_sum[15:0];
          end
        end
      end
      if (accepted && !probe_turn) begin
        stream_index <= stream_index + 1'b1;
        stream_id <= (&stream_id) ? 1 : stream_id + 1'b1;
        mix_rng <= random_next(mix_rng);
      end
      if (accepted && probe_turn) begin
        probe_rng <= random_next(probe_rng);
        probe_start <= measure_cycles;
        probe_inflight <= 1;
      end
      else if (probe_response) begin
        probe_inflight <= 0;
      end

      // The controller can complete multiple outstanding requests with the same
      // ID. Count each direction separately, including simultaneous send/return
      case ({accepted && !probe_turn && !write_turn, bg_read_response})
        2'b10: pending_reads <= pending_reads + 1'b1;
        2'b01: pending_reads <= pending_reads - 1'b1;
        default: ;
      endcase
      pending_writes <= pending_writes + 16'(accepted && write_turn) - 16'(wr_done_count);
    end
  end
endmodule
