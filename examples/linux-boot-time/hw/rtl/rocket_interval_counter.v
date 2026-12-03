`timescale 1ns / 1ps

// BAR2-visible interval counter shared by the RocketStandalone and trace-replay
// projects. The module name and register ABI are common to both integrations.
//
// Protocol:
//   1. The host writes CONTROL.START through QDMA PF0 BAR2 to arm measurement.
//   2. start_measure stays high while the source is armed/running.
//   3. A rising edge on rocket_start begins the 64-bit cycle count.
//   4. A rising edge on done stops the counter and makes RESULT valid.
//
// The integration keeps all handshake and AXI-Lite signals in one clock domain.
module rocket_interval_counter #(
  parameter integer AXI_ADDR_WIDTH = 12,
  parameter integer AXI_DATA_WIDTH = 32,
  parameter [31:0] CLOCK_FREQ_HZ = 32'd100_000_000
)(
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk, ASSOCIATED_BUSIF S_AXI, ASSOCIATED_RESET rstn, FREQ_HZ 100000000" *)
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
  input                              clk,
  (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME rstn, POLARITY ACTIVE_LOW" *)
  (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 rstn RST" *)
  input                              rstn,

  // Explicit Rocket measurement handshake.
  output                             start_measure,
  input                              rocket_start,
  input                              done,
  output                             measurement_done,

  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWADDR" *)
  input  [AXI_ADDR_WIDTH-1:0]        S_AXI_awaddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWPROT" *)
  input  [2:0]                       S_AXI_awprot,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWVALID" *)
  input                              S_AXI_awvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI AWREADY" *)
  output                             S_AXI_awready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WDATA" *)
  input  [AXI_DATA_WIDTH-1:0]        S_AXI_wdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WSTRB" *)
  input  [AXI_DATA_WIDTH/8-1:0]      S_AXI_wstrb,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WVALID" *)
  input                              S_AXI_wvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI WREADY" *)
  output                             S_AXI_wready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BRESP" *)
  output [1:0]                       S_AXI_bresp,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BVALID" *)
  output                             S_AXI_bvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI BREADY" *)
  input                              S_AXI_bready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARADDR" *)
  input  [AXI_ADDR_WIDTH-1:0]        S_AXI_araddr,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARPROT" *)
  input  [2:0]                       S_AXI_arprot,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARVALID" *)
  input                              S_AXI_arvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI ARREADY" *)
  output                             S_AXI_arready,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RDATA" *)
  output [AXI_DATA_WIDTH-1:0]        S_AXI_rdata,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RRESP" *)
  output [1:0]                       S_AXI_rresp,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RVALID" *)
  output                             S_AXI_rvalid,
  (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI RREADY" *)
  input                              S_AXI_rready
);

  localparam [7:0] REG_CONTROL    = 8'h00;
  localparam [7:0] REG_STATUS     = 8'h04;
  localparam [7:0] REG_RESULT_LO  = 8'h08;
  localparam [7:0] REG_RESULT_HI  = 8'h0c;
  localparam [7:0] REG_LIVE_LO    = 8'h10;
  localparam [7:0] REG_LIVE_HI    = 8'h14;
  localparam [7:0] REG_CLOCK_HZ   = 8'h18;
  localparam [7:0] REG_VERSION    = 8'h1c;
  localparam [7:0] REG_SEQUENCE   = 8'h20;

  localparam [31:0] VERSION = 32'h0001_0000;

  reg bvalid_q;
  reg rvalid_q;
  reg [31:0] rdata_q;
  reg aw_pending_q;
  reg w_pending_q;
  reg [7:0] awaddr_q;
  reg [31:0] wdata_q;
  reg [3:0] wstrb_q;

  reg start_measure_q;
  reg measurement_done_q;
  reg rocket_start_q;
  reg done_q;
  reg armed_q;
  reg busy_q;
  reg result_valid_q;
  reg overflow_q;
  reg start_rejected_q;
  reg [63:0] live_count_q;
  reg [63:0] result_count_q;
  reg [31:0] sequence_q;

  assign S_AXI_awready = !aw_pending_q && !bvalid_q;
  assign S_AXI_wready  = !w_pending_q && !bvalid_q;
  assign S_AXI_bresp   = 2'b00;
  assign S_AXI_bvalid  = bvalid_q;
  assign S_AXI_arready = !rvalid_q;
  assign S_AXI_rdata   = rdata_q;
  assign S_AXI_rresp   = 2'b00;
  assign S_AXI_rvalid  = rvalid_q;

  assign start_measure   = start_measure_q;
  assign measurement_done = measurement_done_q;

  wire aw_fire = S_AXI_awvalid && S_AXI_awready;
  wire w_fire  = S_AXI_wvalid && S_AXI_wready;
  wire wr_fire = (aw_pending_q || aw_fire) &&
                 (w_pending_q || w_fire) && !bvalid_q;
  wire rd_fire = S_AXI_arvalid && S_AXI_arready;
  wire [7:0] wr_addr = aw_fire ? S_AXI_awaddr[7:0] : awaddr_q;
  wire [31:0] wr_data = w_fire ? S_AXI_wdata : wdata_q;
  wire [3:0] wr_strb = w_fire ? S_AXI_wstrb : wstrb_q;
  wire rocket_start_rise = rocket_start && !rocket_start_q;
  wire done_rise = done && !done_q;

  always @(posedge clk) begin
    if (!rstn) begin
      bvalid_q          <= 1'b0;
      rvalid_q          <= 1'b0;
      rdata_q           <= 32'h0;
      aw_pending_q      <= 1'b0;
      w_pending_q       <= 1'b0;
      awaddr_q          <= 8'h0;
      wdata_q           <= 32'h0;
      wstrb_q           <= 4'h0;
      start_measure_q   <= 1'b0;
      measurement_done_q <= 1'b0;
      rocket_start_q    <= 1'b0;
      done_q            <= 1'b0;
      armed_q           <= 1'b0;
      busy_q            <= 1'b0;
      result_valid_q    <= 1'b0;
      overflow_q        <= 1'b0;
      start_rejected_q  <= 1'b0;
      live_count_q      <= 64'h0;
      result_count_q    <= 64'h0;
      sequence_q        <= 32'h0;
    end else begin
      rocket_start_q <= rocket_start;
      done_q <= done;

      if (bvalid_q && S_AXI_bready) begin
        bvalid_q <= 1'b0;
      end
      if (rvalid_q && S_AXI_rready) begin
        rvalid_q <= 1'b0;
      end

      if (wr_fire) begin
        aw_pending_q <= 1'b0;
        w_pending_q  <= 1'b0;
      end else begin
        if (aw_fire) begin
          aw_pending_q <= 1'b1;
          awaddr_q <= S_AXI_awaddr[7:0];
        end
        if (w_fire) begin
          w_pending_q <= 1'b1;
          wdata_q <= S_AXI_wdata;
          wstrb_q <= S_AXI_wstrb;
        end
      end

      if (armed_q && rocket_start_rise) begin
        armed_q      <= 1'b0;
        busy_q       <= 1'b1;
        live_count_q <= 64'h0;
      end else if (busy_q) begin
        if (done_rise) begin
          // +1 makes the result the number of complete clock intervals from
          // the sampled rocket_start edge through the sampled DONE edge.
          result_count_q     <= live_count_q + 64'd1;
          busy_q             <= 1'b0;
          result_valid_q     <= 1'b1;
          start_measure_q    <= 1'b0;
          measurement_done_q <= 1'b1;
          sequence_q         <= sequence_q + 32'd1;
        end else begin
          live_count_q <= live_count_q + 64'd1;
          if (live_count_q == 64'hffff_ffff_ffff_ffff) begin
            overflow_q <= 1'b1;
          end
        end
      end

      if (wr_fire) begin
        bvalid_q <= 1'b1;
        if (wr_addr == REG_CONTROL && wr_strb[0]) begin
          // CONTROL[2] aborts an active measurement.
          if (wr_data[2]) begin
            armed_q         <= 1'b0;
            busy_q          <= 1'b0;
            start_measure_q <= 1'b0;
          end

          // CONTROL[1] clears sticky result/status state.
          if (wr_data[1]) begin
            result_valid_q     <= 1'b0;
            measurement_done_q <= 1'b0;
            overflow_q         <= 1'b0;
            start_rejected_q   <= 1'b0;
            result_count_q     <= 64'h0;
          end

          // CONTROL[0] arms only while both source handshake inputs are low.
          // Counting begins on rocket_start_rise.
          if (wr_data[0]) begin
            if (!armed_q && !busy_q && !rocket_start && !done) begin
              armed_q            <= 1'b1;
              busy_q             <= 1'b0;
              result_valid_q     <= 1'b0;
              overflow_q         <= 1'b0;
              start_rejected_q   <= 1'b0;
              start_measure_q    <= 1'b1;
              measurement_done_q <= 1'b0;
              live_count_q       <= 64'h0;
            end else begin
              start_rejected_q <= 1'b1;
            end
          end
        end
      end

      if (rd_fire) begin
        rvalid_q <= 1'b1;
        case (S_AXI_araddr[7:0])
          REG_CONTROL:   rdata_q <= 32'h0;
          REG_STATUS:    rdata_q <= {
            24'h0,
            armed_q,
            start_rejected_q,
            overflow_q,
            measurement_done_q,
            done,
            start_measure_q,
            result_valid_q,
            busy_q
          };
          REG_RESULT_LO: rdata_q <= result_count_q[31:0];
          REG_RESULT_HI: rdata_q <= result_count_q[63:32];
          REG_LIVE_LO:   rdata_q <= live_count_q[31:0];
          REG_LIVE_HI:   rdata_q <= live_count_q[63:32];
          REG_CLOCK_HZ:  rdata_q <= CLOCK_FREQ_HZ;
          REG_VERSION:   rdata_q <= VERSION;
          REG_SEQUENCE:  rdata_q <= sequence_q;
          default:       rdata_q <= 32'h0;
        endcase
      end
    end
  end

  wire unused_axi_inputs = &{
    1'b0,
    S_AXI_awprot,
    S_AXI_arprot,
    S_AXI_awaddr[AXI_ADDR_WIDTH-1:8],
    S_AXI_araddr[AXI_ADDR_WIDTH-1:8],
    wr_data[31:3],
    wr_strb[3:1]
  };

endmodule
