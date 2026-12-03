module dfi_reset_dup (
  input  wire clk,
  input  wire rst_n_in,
  output wire rst_n_hbm_1,
  output wire rst_n_hbm_2,
  output wire rst_n_user
);

  (* MAX_FANOUT = 16 *) reg rst_n_hbm_1_r = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_hbm_2_r = 1'b0;
  (* MAX_FANOUT = 16 *) reg rst_n_user_r  = 1'b0;

  assign rst_n_hbm_1 = rst_n_hbm_1_r;
  assign rst_n_hbm_2 = rst_n_hbm_2_r;
  assign rst_n_user  = rst_n_user_r;

  always @(posedge clk) begin
    rst_n_hbm_1_r <= rst_n_in;
    rst_n_hbm_2_r <= rst_n_in;
    rst_n_user_r  <= rst_n_in;
  end

endmodule
