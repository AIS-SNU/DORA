/* HBM_reset

   Generates the two reset signals consumed by the HBM PHY IP and the
   user-side DFI logic, starting from a single external global reset.

   - global_rst_n is active-low and treated as fully asynchronous.
   - apb_rst_n is held low for at least RESET_HOLD_CYCLES of apb_pclk
     after the synchronized global reset deasserts, then rises.
   - dfi_rst_n is the apb_pclk-domain apb_rst_n re-synchronized into the
     dfi_clk domain through normal D inputs.

   Wire-up:
     apb_rst_n  -> HBM PHY APB_0_PRESET_N
     dfi_rst_n  -> HBM PHY dfi_7_rst_n, HBM_interpreter dfi_rst_n,
                   bench module rst_n
*/

module HBM_reset #(
  parameter integer RESET_HOLD_CYCLES = 1024
) (
  input  wire global_rst_n,   // active-low async global reset
  input  wire apb_pclk,       // APB/PHY reference clock (e.g. 100 MHz)
  input  wire dfi_clk,        // DFI clock (e.g. 300 MHz)
  output reg  apb_rst_n,      // active-low, in apb_pclk domain
  output wire dfi_rst_n       // active-low, in dfi_clk  domain
);

  // Counter width sized to the parameter
  localparam integer CNT_W = (RESET_HOLD_CYCLES <= 1) ? 1 : $clog2(RESET_HOLD_CYCLES);

  // -----------------------------------------------------------------------
  // Stage 1: synchronize global_rst_n into apb_pclk domain
  //          (async assert, sync deassert, 2-FF)
  // -----------------------------------------------------------------------
  (* ASYNC_REG = "TRUE" *) reg [1:0] grst_sync_apb;
  wire      grst_apb_n = grst_sync_apb[1];

  always @(posedge apb_pclk or negedge global_rst_n) begin
    if (!global_rst_n) grst_sync_apb <= 2'b00;
    else               grst_sync_apb <= {grst_sync_apb[0], 1'b1};
  end

  // -----------------------------------------------------------------------
  // Stage 2: POR-style hold counter in apb_pclk domain
  //          apb_rst_n is held low until the counter saturates AFTER
  //          the synchronized global reset has deasserted.
  // -----------------------------------------------------------------------
  reg [CNT_W-1:0] por_cnt;

  always @(posedge apb_pclk or negedge grst_apb_n) begin
    if (!grst_apb_n) begin
      por_cnt   <= {CNT_W{1'b0}};
      apb_rst_n <= 1'b0;
    end
    else if (!apb_rst_n) begin
      if (por_cnt >= (RESET_HOLD_CYCLES - 1)) apb_rst_n <= 1'b1;
      else                                    por_cnt   <= por_cnt + 1'b1;
    end
  end

  // -----------------------------------------------------------------------
  // Stage 3: synchronize apb_rst_n into dfi_clk domain.
  //          Keep apb_rst_n off async clear pins to avoid recovery timing
  //          from SYSCLK2 into the 450 MHz dfi_clk domain.
  // -----------------------------------------------------------------------
  (* ASYNC_REG = "TRUE" *) reg       dfi_rst_meta;
  (* ASYNC_REG = "TRUE" *) reg [1:0] dfi_rst_sync;
  assign dfi_rst_n = dfi_rst_sync[1];

  always @(posedge dfi_clk) begin
    dfi_rst_meta <= apb_rst_n;
    dfi_rst_sync <= {dfi_rst_sync[0], dfi_rst_meta};
  end

endmodule
