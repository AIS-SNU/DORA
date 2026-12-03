`timescale 1ns / 1ps

// Refresh Handler module
// Target operating frequency: 100MHz
/* Explanation: Currently only supports all bank precharge, all bank refresh
 *              Later it will support dual bank refresh
 */

module ref_handler #(
    parameter REFI_PARAM = 10418,
    parameter RFCAB_PARAM = 10414,
    parameter RPAB_PARAM = 116,
    parameter TIMER_WIDTH = 32
  )(
    // System signals
    input        clk,
    input        rstn,

    // Issue module I/O
    output       o_istop,  // Issue stop

    // Bank module I/O
    input [15:0] i_ref_ready,  // No command left in buffer
    input [15:0] i_pre_ready,  // Able to send precharge

    // Command Arbiter I/O
    output       o_preab,  // Precharge all banks
    output       o_refab  // Refresh all banks, stays high for RFC
  );

  /* The registered arbitration path and ACT encoding add four guaranteed cycles 
     from refresh release to the next physical command timestamp
   */
  localparam RFCAB_RELEASE_TO_PHY_CYCLES = 4;

  //----------- Main FSM states ---------------------------------------------------------------------
  typedef enum logic [2:0] {
    IDLE = 3'd0,
    WAIT_PRE = 3'd1,  // Wait for bank buffer to be empty, and precharge to be issued
    PRE_ALL = 3'd2,  // Doing precharge all bank
    REFRESH = 3'd3  // Doing refresh all bank
  } refresh_state_t;

  refresh_state_t state, n_state;

  //----------- Counter ---------------------------------------------------------------------
  // Main counter for logics
  logic [TIMER_WIDTH-1:0] r_cnt;
  logic [TIMER_WIDTH-1:0] n_cnt;

  // Refresh counter, seperated it to remain steady interval of refersh
  logic [TIMER_WIDTH-1:0] r_ref_cnt;

  //----------- Main FSM signals ---------------------------------------------------------------------
  wire w_do_ref;
  assign w_do_ref = (r_ref_cnt == REFI_PARAM - 1);
  //assign w_do_ref = 0;

  //----------- Output ---------------------------------------------------------------------
  logic r_o_preab;
  logic n_o_preab;
  logic r_o_refab;
  logic n_o_refab;
  logic r_o_istop;
  logic n_o_istop;

  assign o_preab = r_o_preab;
  assign o_refab = r_o_refab;
  assign o_istop = r_o_istop;

  //----------- Main logics ---------------------------------------------------------------------
  always_comb begin
    n_state = state;
    n_cnt = r_cnt;
    n_o_preab = 0;
    n_o_refab = 0;
    n_o_istop = r_o_istop;
    case (state)
      IDLE: begin
        /*
        n_state = IDLE;
        n_o_istop = 0;
        */
        if (w_do_ref) begin
          n_state = WAIT_PRE;
          n_o_istop = 1'b1;
        end
      end
      WAIT_PRE: begin
        n_o_istop = 1'b1;
        if ((&i_ref_ready) & (&i_pre_ready)) begin
          n_state = PRE_ALL;
          n_o_preab = 1'b1;
        end
      end
      PRE_ALL: begin
        n_o_istop = 1'b1;
        if (r_cnt == RPAB_PARAM - 1) begin
          n_state = REFRESH;
          n_cnt = 0;
          n_o_refab = 1'b1;
        end
        else begin
          n_cnt = r_cnt + 1;
        end
      end
      REFRESH: begin
        n_o_istop = 1'b1;
        if (r_cnt == RFCAB_PARAM - RFCAB_RELEASE_TO_PHY_CYCLES - 1) begin
          n_state = IDLE;
          n_cnt = 0;
          n_o_refab = 0;
          n_o_istop = 1'b0;
        end
        else begin
          n_cnt = r_cnt + 1;
          n_o_refab = 1'b1;
        end
      end
      default: n_state = state;
    endcase
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      state <= IDLE;
      r_cnt <= 0;
      r_o_preab <= 0;
      r_o_refab <= 0;
      r_o_istop <= 0;
    end
    else begin
      state <= n_state;
      r_cnt <= n_cnt;
      r_o_preab <= n_o_preab;
      r_o_refab <= n_o_refab;
      r_o_istop <= n_o_istop;
    end
  end

  //----------- Refresh counter logics ---------------------------------------------------------------------
  // Single always since the logic is not complex
  always_ff @(posedge clk) begin
    if (~rstn) begin
      r_ref_cnt <= 0;
    end
    else begin
      if (r_ref_cnt == REFI_PARAM - 1) begin
        r_ref_cnt <= 0;
      end
      else begin
        r_ref_cnt <= r_ref_cnt + 1;
      end
    end
  end

endmodule
