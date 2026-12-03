`timescale 1ns / 1ps

// FAW Timer module
// Target operating frequency: 100MHz

module faw_timer #(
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
  typedef enum logic [1:0] {
    TIMER_0 = 2'd0,
    TIMER_1 = 2'd1,
    TIMER_2 = 2'd2,
    TIMER_3 = 2'd3
  } timer_state_t;

  timer_state_t state, n_state;

  //----------- Timer signals ----------------------------------------------------------------------
  // Wires
  logic [3:0] i_timer;
  wire [3:0] o_timer;

  //----------- Output ----------------------------------------------------------------------
  assign o_free = |o_timer;

  //----------- Main logics ----------------------------------------------------------------------
  always_comb begin
    n_state = state;
    i_timer = 0;
    case (state)
      TIMER_0: begin
        if (o_timer[0] & i_start) begin
          i_timer[0] = 1'b1;
          n_state = TIMER_1;
        end
      end
      TIMER_1: begin
        if (o_timer[1] & i_start) begin
          i_timer[1] = 1'b1;
          n_state = TIMER_2;
        end
      end
      TIMER_2: begin
        if (o_timer[2] & i_start) begin
          i_timer[2] = 1'b1;
          n_state = TIMER_3;
        end
      end
      TIMER_3: begin
        if (o_timer[3] & i_start) begin
          i_timer[3] = 1'b1;
          n_state = TIMER_0;
        end
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (~rstn) begin
      state <= TIMER_0;
    end
    else begin
      state <= n_state;
    end
  end

  //----------- Timer modules ----------------------------------------------------------------------
  genvar i;
  generate
    for (i = 0; i < 4; i = i + 1) begin
      base_timer #(
        .TIME_PARAM(TIME_PARAM),
        .TIMER_WIDTH(TIMER_WIDTH)
      ) u_faw_timer (
        .clk(clk),
        .rstn(rstn),
        .i_start(i_timer[i]),
        .o_free(o_timer[i])
      );
    end
  endgenerate

endmodule
