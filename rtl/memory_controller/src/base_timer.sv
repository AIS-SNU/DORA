`timescale 1ns / 1ps

// Base Timer module
// Target operating frequency: 100MHz

module base_timer #(
    parameter TIME_PARAM = 128,
    parameter TIMER_WIDTH = 32
  )(
    // System signals
    input  clk,
    input  rstn,

    // Timer start
    input  i_start,
    output o_free
  );

  //----------- FSM states ---------------------------------------------------------------------
  typedef enum logic [0:0] {
    IDLE = 1'd0,
    RUNNING = 1'd1
  } timer_state_t;

  timer_state_t state, n_state;

  //----------- Counters ----------------------------------------------------------------------
  logic [TIMER_WIDTH:0] r_cnt;
  logic [TIMER_WIDTH:0] n_cnt;

  //----------- Output ----------------------------------------------------------------------
  assign o_free = (state == IDLE);  // Change this to sequential for tight timing constraints

  //----------- Main logics ----------------------------------------------------------------------
  always_comb begin
    n_state = state;
    n_cnt = r_cnt;
    case (state)
      IDLE: begin
        if (i_start) n_state = RUNNING;
      end
      RUNNING: begin
        if (i_start) begin
          n_cnt = 0;
        end
        else if (r_cnt == TIME_PARAM - 3) begin
          n_state = IDLE;
          n_cnt = 0;
        end
        else begin
          n_cnt = r_cnt + 1;
        end
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      r_cnt <= 0;
      state <= IDLE;
    end
    else begin
      r_cnt <= n_cnt;
      state <= n_state;
    end
  end

endmodule
