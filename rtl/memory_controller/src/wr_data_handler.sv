`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Write Data Handler module
// Target operating frequency: 100MHz

module wr_data_handler #(
    parameter WL = 32,
    localparam WL_PARAM = WL + 2,
    parameter int TICKET_NUM = `TICKET_NUM,
    localparam int TICKET_IDX_WIDTH = TICKET_NUM > 1 ? $clog2(TICKET_NUM) : 1
  )(
    // System signals
    input                         clk,
    input                         rstn,

    // Data I/O , handshaking with axi full translator
    input [255:0]                 wr_data,
    input                         wr_data_valid,
    output                        wr_data_ready,

    // From mem_ctrl_core
    input                         do_wr,  // signal raised to start write from mem_ctrl_core
    input [TICKET_IDX_WIDTH-1:0] i_ticket_idx,  //ticket idx from mem_ctrl_core
    output                        o_ticket_pop,  //ticket return signal to mem_ctrl_core(cmd_issue)

    // LPDDR6 PHY
    output [47:0]                 DQ_out,  // 12bit * 4 (dual rate in twice frequency)
    output                        DQ_valid
  );

  localparam logic [TICKET_IDX_WIDTH-1:0] LAST_TICKET_IDX = TICKET_IDX_WIDTH'(TICKET_NUM - 1);

  //----------- Main Registers ---------------------------------------------------------------------

  // Payload contents are intentionally not reset. fifo_data_valid protects
  // every read, and leaving the memory resetless allows LUTRAM inference
  (* ram_style = "distributed" *) logic [255:0] wr_data_fifo_mem[0:TICKET_NUM-1];
  logic [TICKET_NUM-1:0] fifo_data_valid;
  logic [TICKET_NUM-1:0] n_fifo_data_valid;
  logic [TICKET_IDX_WIDTH-1:0] buf_head;
  logic [TICKET_IDX_WIDTH-1:0] buf_tail;
  logic buf_head_phase;
  logic buf_tail_phase;

  //register for ticket idx
  logic [TICKET_NUM * TICKET_IDX_WIDTH-1:0] ticket_idx_fifo;
  logic [TICKET_IDX_WIDTH-1:0] ticket_fifo_head;
  logic [TICKET_IDX_WIDTH-1:0] ticket_fifo_tail;
  wire [TICKET_IDX_WIDTH-1:0] current_ticket_idx;

  assign current_ticket_idx = ticket_idx_fifo[TICKET_IDX_WIDTH*ticket_fifo_head+:TICKET_IDX_WIDTH];

  logic [3:0] burst_cnt;
  logic [WL_PARAM-1:0] wr_delay_signal;
  wire wr_start;
  (* max_fanout = 32 *) wire wr_data_fire;

  //----------- Output ---------------------------------------------------------------------
  logic [47:0] r_DQ_out;
  logic r_DQ_valid;

  assign DQ_out = r_DQ_out;
  assign DQ_valid = r_DQ_valid;
  wire w_buf_empty = (buf_tail == buf_head) && (buf_tail_phase == buf_head_phase);
  wire w_buf_full = (buf_tail == buf_head) && (buf_tail_phase != buf_head_phase);
  assign wr_data_ready = ~w_buf_full;
  assign o_ticket_pop = ~w_buf_empty && ~fifo_data_valid[buf_head];
  assign wr_data_fire = wr_data_valid & wr_data_ready;

  // Full-word, resetless writes make this small buffer a clean distributed-RAM
  // inference candidate
  always_ff @(posedge clk) begin
    if (wr_data_fire) begin
      wr_data_fifo_mem[buf_tail] <= wr_data;
    end
  end

  //----------- Main logic ---------------------------------------------------------------------
  always_comb begin
    n_fifo_data_valid = fifo_data_valid;
    if (wr_data_fire) begin
      n_fifo_data_valid[buf_tail] = 1;
    end
    if (burst_cnt == 4'h5) begin
      n_fifo_data_valid[current_ticket_idx] = 0;
    end
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      fifo_data_valid <= 0;
      buf_head <= 0;
      buf_tail <= 0;
      buf_head_phase <= 0;
      buf_tail_phase <= 0;
      ticket_idx_fifo <= 0;
      ticket_fifo_head <= 0;
      ticket_fifo_tail <= 0;
      burst_cnt <= 0;
      r_DQ_out <= 0;
      r_DQ_valid <= 0;
    end
    else begin

      //ticket index fifo producer
      if (do_wr) begin
        ticket_idx_fifo[TICKET_IDX_WIDTH*ticket_fifo_tail+:TICKET_IDX_WIDTH] <= i_ticket_idx;
        if (ticket_fifo_tail == LAST_TICKET_IDX) ticket_fifo_tail <= 0;
        else ticket_fifo_tail <= ticket_fifo_tail + 1;
      end

      // Producer
      if (wr_data_fire) begin
        //fifo_data_valid[buf_tail] <= 1;
        if (buf_tail == LAST_TICKET_IDX) begin
          buf_tail <= 0;
          buf_tail_phase <= ~buf_tail_phase;
        end
        else begin
          buf_tail <= buf_tail + 1;
        end
      end

      // Comsumer
      case (burst_cnt)
        4'h0: begin
          if (wr_start) begin
            burst_cnt <= 1;
            r_DQ_out <= wr_data_fifo_mem[current_ticket_idx][0+:48];
            r_DQ_valid <= 1'b1;
          end
          else begin
            r_DQ_out <= 0;
            r_DQ_valid <= 0;
          end
        end
        4'h1: begin
          burst_cnt <= burst_cnt + 1;
          r_DQ_out <= wr_data_fifo_mem[current_ticket_idx][48+:48];
          r_DQ_valid <= 1'b1;
        end
        4'h2: begin
          burst_cnt <= burst_cnt + 1;
          r_DQ_out[5:0] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][96+:4]};
          r_DQ_out[11:6] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][100+:4]};
          r_DQ_out[17:12] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][104+:4]};
          r_DQ_out[23:18] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][108+:4]};
          r_DQ_out[29:24] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][112+:4]};
          r_DQ_out[35:30] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][116+:4]};
          r_DQ_out[41:36] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][120+:4]};
          r_DQ_out[47:42] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][124+:4]};
          r_DQ_valid <= 1'b1;
        end
        4'h3: begin
          burst_cnt <= burst_cnt + 1;
          r_DQ_out <= wr_data_fifo_mem[current_ticket_idx][128+:48];
          r_DQ_valid <= 1'b1;
        end
        4'h4: begin
          burst_cnt <= burst_cnt + 1;
          r_DQ_out <= wr_data_fifo_mem[current_ticket_idx][176+:48];
          r_DQ_valid <= 1'b1;
        end
        4'h5: begin
          burst_cnt <= 0;
          r_DQ_out[5:0] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][224+:4]};
          r_DQ_out[11:6] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][228+:4]};
          r_DQ_out[17:12] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][232+:4]};
          r_DQ_out[23:18] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][236+:4]};
          r_DQ_out[29:24] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][240+:4]};
          r_DQ_out[35:30] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][244+:4]};
          r_DQ_out[41:36] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][248+:4]};
          r_DQ_out[47:42] <= {2'b0, wr_data_fifo_mem[current_ticket_idx][252+:4]};
          r_DQ_valid <= 1'b1;

          //fifo_data_valid[current_ticket_idx] <= 0;  // invalidate data

          if (ticket_fifo_head == LAST_TICKET_IDX) ticket_fifo_head <= 0;  //ticket idx fifo consumer
          else ticket_fifo_head <= ticket_fifo_head + 1;

        end
        default: begin
        end
      endcase

      //buffer head management
      if (o_ticket_pop) begin
        if (buf_head == LAST_TICKET_IDX) begin
          buf_head <= 0;
          buf_head_phase <= ~buf_head_phase;
        end
        else begin
          buf_head <= buf_head + 1;
        end
      end
      fifo_data_valid <= n_fifo_data_valid;
    end
  end

  //----------- Delay logic ---------------------------------------------------------------------
  assign wr_start = wr_delay_signal[WL_PARAM-1];
  always_ff @(posedge clk) begin
    if (~rstn) begin
      wr_delay_signal <= 0;
    end
    else begin
      wr_delay_signal <= {wr_delay_signal[WL_PARAM-2:0], do_wr};
    end
  end

endmodule
