module dfi_reset_dup_2ch (
  input  wire clk,
  input  wire rst_n_in,
  output wire rst_n_sub_ch_0,
  output wire rst_n_sub_ch_1
);

  (* MAX_FANOUT = 16 *) reg rst_n_sub_ch_0_r = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_sub_ch_1_r = 1'b0;

  assign rst_n_sub_ch_0 = rst_n_sub_ch_0_r;
  assign rst_n_sub_ch_1 = rst_n_sub_ch_1_r;

  always @(posedge clk) begin
    rst_n_sub_ch_0_r <= rst_n_in;
    rst_n_sub_ch_1_r <= rst_n_in;
  end

endmodule
