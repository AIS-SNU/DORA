`timescale 1ns / 1ps
`include "mem_ctrl_h.vh"
`include "parameters.vh"

// Read Data Handler module
// Target operating frequency: 100MHz

module rd_data_handler #(
    parameter RL = 56,
    localparam RL_PARAM = RL + 2,
    parameter int TICKET_NUM = `TICKET_NUM,
    localparam int TICKET_IDX_WIDTH = TICKET_NUM > 1 ? $clog2(TICKET_NUM) : 1
  )(
    // System signals
    input                         clk,
    input                         rstn,

    // Data I/O - handshaking with axi_full_translator
    output [255:0]                rd_data,
    output                        rd_data_valid,
    input                         rd_data_ready,

    // mem_ctrl_core singals
    input                         do_rd,  // signal raised to start read from mem_ctrl_core
    input [TICKET_IDX_WIDTH-1:0] i_ticket_idx,  //ticket idx from mem_ctrl_core
    output                        o_ticket_pop,  //ticket return signal to mem_ctrl_core(cmd_issue)

    // LPDDR6 PHY
    input [47:0]                  DQ_in  // 12bit * 4 (dual rate in twice frequency)
  );

  localparam logic [TICKET_IDX_WIDTH-1:0] LAST_TICKET_IDX = TICKET_IDX_WIDTH'(TICKET_NUM - 1);

  //----------- Main Registers ---------------------------------------------------------------------

  (* ram_style = "distributed" *) logic [255:0] rd_data_fifo[0:TICKET_NUM-1];
  logic [255:0] rd_capture_data;
  logic [TICKET_NUM-1:0] fifo_data_valid;
  logic [TICKET_NUM-1:0] n_fifo_data_valid;
  logic [TICKET_IDX_WIDTH-1:0] buf_head;

  // Register for ticket idx
  logic [TICKET_NUM * TICKET_IDX_WIDTH-1:0] ticket_idx_fifo;
  logic [TICKET_IDX_WIDTH-1:0] ticket_fifo_head;
  logic [TICKET_IDX_WIDTH-1:0] ticket_fifo_tail;
  wire [TICKET_IDX_WIDTH-1:0] current_ticket_idx;

  assign current_ticket_idx = ticket_idx_fifo[TICKET_IDX_WIDTH*ticket_fifo_head+:TICKET_IDX_WIDTH];

  logic [3:0] burst_cnt;
  logic [RL_PARAM-1:0] rd_delay_signal;
  wire rd_start;
  wire [31:0] w_DQ_payload;

  // Strip the two non-payload bits from each 6-bit PHY lane
  assign w_DQ_payload = {DQ_in[45:42], DQ_in[39:36], DQ_in[33:30], DQ_in[27:24], DQ_in[21:18], DQ_in[15:12], DQ_in[9:6], DQ_in[3:0]};

  //----------- Output ---------------------------------------------------------------------
  assign rd_data = rd_data_fifo[buf_head];
  assign rd_data_valid = fifo_data_valid[buf_head];
  assign o_ticket_pop = rd_data_valid & rd_data_ready;  // possible timing problem

  //----------- Main logic ---------------------------------------------------------------------
  always_comb begin
    n_fifo_data_valid = fifo_data_valid;
    if (burst_cnt == 4'h5) begin
      n_fifo_data_valid[current_ticket_idx] = 1;
    end
    if (rd_data_valid & rd_data_ready) begin
      n_fifo_data_valid[buf_head] = 0;
    end
  end

  always_ff @(posedge clk) begin
    case (burst_cnt)
      4'h0: begin
        if (rd_start) rd_capture_data[0+:48] <= DQ_in;
      end
      4'h1: rd_capture_data[48+:48] <= DQ_in;
      4'h2: rd_capture_data[96+:32] <= w_DQ_payload;
      4'h3: rd_capture_data[128+:48] <= DQ_in;
      4'h4: rd_capture_data[176+:48] <= DQ_in;
      4'h5: rd_data_fifo[current_ticket_idx] <= {w_DQ_payload, rd_capture_data[223:0]};
      default: begin
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      fifo_data_valid <= 0;
      buf_head <= 0;
      ticket_idx_fifo <= 0;
      ticket_fifo_head <= 0;
      ticket_fifo_tail <= 0;
      burst_cnt <= 0;
    end
    else begin
      //ticket_idx fifo producer
      if (do_rd) begin
        ticket_idx_fifo[TICKET_IDX_WIDTH*ticket_fifo_tail+:TICKET_IDX_WIDTH] <= i_ticket_idx;
        if (ticket_fifo_tail == LAST_TICKET_IDX) ticket_fifo_tail <= 0;
        else ticket_fifo_tail <= ticket_fifo_tail + 1;
      end

      // Producer
      case (burst_cnt)
        4'h0: begin
          if (rd_start) begin
            burst_cnt <= 1;
          end
        end
        4'h1: begin
          burst_cnt <= burst_cnt + 1;
        end
        4'h2: begin
          burst_cnt <= burst_cnt + 1;
        end
        4'h3: begin
          burst_cnt <= burst_cnt + 1;
        end
        4'h4: begin
          burst_cnt <= burst_cnt + 1;
        end
        4'h5: begin
          burst_cnt <= 0;
          //fifo_data_valid[current_ticket_idx] <= 1;  // validate data

          if (ticket_fifo_head == LAST_TICKET_IDX) ticket_fifo_head <= 0;  //ticket idx fifo consumer
          else ticket_fifo_head <= ticket_fifo_head + 1;
        end
        default: begin
        end
      endcase

      // Consumer
      if (rd_data_valid & rd_data_ready) begin
        if (buf_head == LAST_TICKET_IDX) buf_head <= 0;
        else buf_head <= buf_head + 1;
        //fifo_data_valid[buf_head] <= 0;
      end
      fifo_data_valid <= n_fifo_data_valid;
    end

  end

  //----------- Delay logic ---------------------------------------------------------------------
  assign rd_start = rd_delay_signal[RL_PARAM-1];
  always_ff @(posedge clk) begin
    if (~rstn) begin
      rd_delay_signal <= 0;
    end
    else begin
      rd_delay_signal <= {rd_delay_signal[RL_PARAM-2:0], do_rd};
    end
  end

endmodule
