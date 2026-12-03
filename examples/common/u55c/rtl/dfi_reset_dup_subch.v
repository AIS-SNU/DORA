module dfi_reset_dup_subch (
  input  wire clk,
  input  wire rst_n_in,
  output wire rst_n_axis_lo,
  output wire rst_n_axis_hi,
  output wire rst_n_bank_0,
  output wire rst_n_bank_1,
  output wire rst_n_bank_2,
  output wire rst_n_bank_3,
  output wire rst_n_bank_4,
  output wire rst_n_bank_5,
  output wire rst_n_bank_6,
  output wire rst_n_bank_7
);

  (* MAX_FANOUT = 16 *) reg rst_n_axis_lo_r = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_axis_hi_r = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_0_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_1_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_2_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_3_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_4_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_5_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_6_r  = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_bank_7_r  = 1'b0;

  assign rst_n_axis_lo = rst_n_axis_lo_r;
  assign rst_n_axis_hi = rst_n_axis_hi_r;
  assign rst_n_bank_0  = rst_n_bank_0_r;
  assign rst_n_bank_1  = rst_n_bank_1_r;
  assign rst_n_bank_2  = rst_n_bank_2_r;
  assign rst_n_bank_3  = rst_n_bank_3_r;
  assign rst_n_bank_4  = rst_n_bank_4_r;
  assign rst_n_bank_5  = rst_n_bank_5_r;
  assign rst_n_bank_6  = rst_n_bank_6_r;
  assign rst_n_bank_7  = rst_n_bank_7_r;

  always @(posedge clk) begin
    rst_n_axis_lo_r <= rst_n_in;
    rst_n_axis_hi_r <= rst_n_in;
    rst_n_bank_0_r  <= rst_n_in;
    rst_n_bank_1_r  <= rst_n_in;
    rst_n_bank_2_r  <= rst_n_in;
    rst_n_bank_3_r  <= rst_n_in;
    rst_n_bank_4_r  <= rst_n_in;
    rst_n_bank_5_r  <= rst_n_in;
    rst_n_bank_6_r  <= rst_n_in;
    rst_n_bank_7_r  <= rst_n_in;
  end

endmodule
