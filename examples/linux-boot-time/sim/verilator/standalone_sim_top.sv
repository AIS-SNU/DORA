`timescale 1ns / 1ps
// BOOM ChipTop and the same controller, LPDDR6 emulator and dual-PC bank
// handlers as the FPGA design. QDMA host traffic uses the external fbus.
module standalone_sim_top (
  input          clock_uncore,
  input          clock_dfi,
  input          reset_io,
  input          measurement_arm,

  output         uart_0_txd,
  output         rocket_boot_start,
  output         hart0_wfi,
  output         rocket_commit_valid,
  output [39:0]  rocket_commit_pc,
  output [1:0]   cpu_retire_count,
  output         gpio_done,
  output         gpio_done_oe,

  output         axi4_fbus_0_clock,
  output         axi4_fbus_0_bits_aw_ready,
  input          axi4_fbus_0_bits_aw_valid,
  input  [7:0]   axi4_fbus_0_bits_aw_bits_id,
  input  [32:0]  axi4_fbus_0_bits_aw_bits_addr,
  input  [7:0]   axi4_fbus_0_bits_aw_bits_len,
  input  [2:0]   axi4_fbus_0_bits_aw_bits_size,
  input  [1:0]   axi4_fbus_0_bits_aw_bits_burst,
  input          axi4_fbus_0_bits_aw_bits_lock,
  input  [3:0]   axi4_fbus_0_bits_aw_bits_cache,
  input  [2:0]   axi4_fbus_0_bits_aw_bits_prot,
  input  [3:0]   axi4_fbus_0_bits_aw_bits_qos,

  output         axi4_fbus_0_bits_w_ready,
  input          axi4_fbus_0_bits_w_valid,
  input  [63:0]  axi4_fbus_0_bits_w_bits_data,
  input  [7:0]   axi4_fbus_0_bits_w_bits_strb,
  input          axi4_fbus_0_bits_w_bits_last,

  input          axi4_fbus_0_bits_b_ready,
  output         axi4_fbus_0_bits_b_valid,
  output [7:0]   axi4_fbus_0_bits_b_bits_id,
  output [1:0]   axi4_fbus_0_bits_b_bits_resp,

  output         axi4_fbus_0_bits_ar_ready,
  input          axi4_fbus_0_bits_ar_valid,
  input  [7:0]   axi4_fbus_0_bits_ar_bits_id,
  input  [32:0]  axi4_fbus_0_bits_ar_bits_addr,
  input  [7:0]   axi4_fbus_0_bits_ar_bits_len,
  input  [2:0]   axi4_fbus_0_bits_ar_bits_size,
  input  [1:0]   axi4_fbus_0_bits_ar_bits_burst,
  input          axi4_fbus_0_bits_ar_bits_lock,
  input  [3:0]   axi4_fbus_0_bits_ar_bits_cache,
  input  [2:0]   axi4_fbus_0_bits_ar_bits_prot,
  input  [3:0]   axi4_fbus_0_bits_ar_bits_qos,

  input          axi4_fbus_0_bits_r_ready,
  output         axi4_fbus_0_bits_r_valid,
  output [7:0]   axi4_fbus_0_bits_r_bits_id,
  output [63:0]  axi4_fbus_0_bits_r_bits_data,
  output [1:0]   axi4_fbus_0_bits_r_bits_resp,
  output         axi4_fbus_0_bits_r_bits_last
);
  wire uart_0_rxd = 1'b1;
  wire clock_tap;

  wire gpio_0_pins_0_o_oval;
  wire gpio_0_pins_0_o_oe;
  wire gpio_0_pins_0_o_ie;
  wire gpio_0_pins_0_o_pue;
  wire gpio_0_pins_0_o_ps;
  wire gpio_0_pins_0_o_ds;
  wire gpio_0_pins_0_o_ds1;
  wire gpio_0_pins_0_o_poe;
  wire gpio_0_pins_0_i_ival = measurement_arm;
  wire gpio_0_pins_0_i_po = measurement_arm;

  wire         axi4_mem_0_clock;
  wire         axi4_mem_0_bits_aw_ready;
  wire         axi4_mem_0_bits_aw_valid;
  wire [3:0]   axi4_mem_0_bits_aw_bits_id;
  wire [32:0]  axi4_mem_0_bits_aw_bits_addr;
  wire [7:0]   axi4_mem_0_bits_aw_bits_len;
  wire [2:0]   axi4_mem_0_bits_aw_bits_size;
  wire [1:0]   axi4_mem_0_bits_aw_bits_burst;
  wire         axi4_mem_0_bits_aw_bits_lock;
  wire [3:0]   axi4_mem_0_bits_aw_bits_cache;
  wire [2:0]   axi4_mem_0_bits_aw_bits_prot;
  wire [3:0]   axi4_mem_0_bits_aw_bits_qos;
  wire         axi4_mem_0_bits_w_ready;
  wire         axi4_mem_0_bits_w_valid;
  wire [255:0] axi4_mem_0_bits_w_bits_data;
  wire [31:0]  axi4_mem_0_bits_w_bits_strb;
  wire         axi4_mem_0_bits_w_bits_last;
  wire         axi4_mem_0_bits_b_ready;
  wire         axi4_mem_0_bits_b_valid;
  wire [3:0]   axi4_mem_0_bits_b_bits_id;
  wire [1:0]   axi4_mem_0_bits_b_bits_resp;
  wire         axi4_mem_0_bits_ar_ready;
  wire         axi4_mem_0_bits_ar_valid;
  wire [3:0]   axi4_mem_0_bits_ar_bits_id;
  wire [32:0]  axi4_mem_0_bits_ar_bits_addr;
  wire [7:0]   axi4_mem_0_bits_ar_bits_len;
  wire [2:0]   axi4_mem_0_bits_ar_bits_size;
  wire [1:0]   axi4_mem_0_bits_ar_bits_burst;
  wire         axi4_mem_0_bits_ar_bits_lock;
  wire [3:0]   axi4_mem_0_bits_ar_bits_cache;
  wire [2:0]   axi4_mem_0_bits_ar_bits_prot;
  wire [3:0]   axi4_mem_0_bits_ar_bits_qos;
  wire         axi4_mem_0_bits_r_ready;
  wire         axi4_mem_0_bits_r_valid;
  wire [3:0]   axi4_mem_0_bits_r_bits_id;
  wire [255:0] axi4_mem_0_bits_r_bits_data;
  wire [1:0]   axi4_mem_0_bits_r_bits_resp;
  wire         axi4_mem_0_bits_r_bits_last;

  assign gpio_done = gpio_0_pins_0_o_oval;
  assign gpio_done_oe = gpio_0_pins_0_o_oe;

  ChipTop u_cpu (.*);
  // Observation for checking the exported start pin against the boot ROM wake.
  assign hart0_wfi = u_cpu.system.tile_prci_domain.element_reset_domain_boom_tile.core.csr.reg_wfi;
  wire boom_commit_0 =
      u_cpu.system.tile_prci_domain.element_reset_domain_boom_tile.core._rob_io_commit_arch_valids_0;
  wire boom_commit_1 =
      u_cpu.system.tile_prci_domain.element_reset_domain_boom_tile.core._rob_io_commit_arch_valids_1;
  assign cpu_retire_count = {1'b0, boom_commit_0} + {1'b0, boom_commit_1};
  assign rocket_commit_valid = |cpu_retire_count;
  assign rocket_commit_pc =
      {u_cpu.system.tile_prci_domain.element_reset_domain_boom_tile.core.io_ifu_get_pc_0_com_pc[39:6], 6'h0} +
      {34'h0, u_cpu.system.tile_prci_domain.element_reset_domain_boom_tile.core.rob.com_xcpt_uop_pc_lob} -
      {38'h0, u_cpu.system.tile_prci_domain.element_reset_domain_boom_tile.core.rob.com_xcpt_uop_edge_inst, 1'h0};

  wire clk = clock_uncore;
  wire rstn = ~reset_io;
  mem_ch_if mem_ch();
  lp_phy_if lp_phy();
  axi_cpu_64B_adapter u_adapter (
    .clk, .rstn, .mem_ch,
    .S_AXI_LP_araddr(axi4_mem_0_bits_ar_bits_addr),
    .S_AXI_LP_arburst(axi4_mem_0_bits_ar_bits_burst),
    .S_AXI_LP_arlen(axi4_mem_0_bits_ar_bits_len),
    .S_AXI_LP_arsize(axi4_mem_0_bits_ar_bits_size),
    .S_AXI_LP_arvalid(axi4_mem_0_bits_ar_valid),
    .S_AXI_LP_arid(axi4_mem_0_bits_ar_bits_id),
    .S_AXI_LP_arready(axi4_mem_0_bits_ar_ready),
    .S_AXI_LP_awaddr(axi4_mem_0_bits_aw_bits_addr),
    .S_AXI_LP_awvalid(axi4_mem_0_bits_aw_valid),
    .S_AXI_LP_awid(axi4_mem_0_bits_aw_bits_id),
    .S_AXI_LP_awready(axi4_mem_0_bits_aw_ready),
    .S_AXI_LP_awburst(axi4_mem_0_bits_aw_bits_burst),
    .S_AXI_LP_awlen(axi4_mem_0_bits_aw_bits_len),
    .S_AXI_LP_awsize(axi4_mem_0_bits_aw_bits_size),
    .S_AXI_LP_wdata(axi4_mem_0_bits_w_bits_data),
    .S_AXI_LP_wvalid(axi4_mem_0_bits_w_valid),
    .S_AXI_LP_wready(axi4_mem_0_bits_w_ready),
    .S_AXI_LP_wstrb(axi4_mem_0_bits_w_bits_strb),
    .S_AXI_LP_wlast(axi4_mem_0_bits_w_bits_last),
    .S_AXI_LP_rdata(axi4_mem_0_bits_r_bits_data),
    .S_AXI_LP_rvalid(axi4_mem_0_bits_r_valid),
    .S_AXI_LP_rresp(axi4_mem_0_bits_r_bits_resp),
    .S_AXI_LP_rlast(axi4_mem_0_bits_r_bits_last),
    .S_AXI_LP_rid(axi4_mem_0_bits_r_bits_id),
    .S_AXI_LP_rready(axi4_mem_0_bits_r_ready),
    .S_AXI_LP_bid(axi4_mem_0_bits_b_bits_id),
    .S_AXI_LP_bresp(axi4_mem_0_bits_b_bits_resp),
    .S_AXI_LP_bvalid(axi4_mem_0_bits_b_valid),
    .S_AXI_LP_bready(axi4_mem_0_bits_b_ready)
  );

  localparam int TICKETS_PER_STREAM = 8;
  mem_ctrl_ch_top #(
    .READ_DEPTH(1),
    .WRITE_DEPTH(1),
    .TICKET_NUM(TICKETS_PER_STREAM),
    .STREAM_WR_FIFO_DEPTH(2 * TICKETS_PER_STREAM)
  ) u_controller (.clk, .rstn, .mem_ch, .lp_phy);
  boot_stack u_stack0 (.clk, .fast_clk(clock_dfi), .rstn, 
    .cs(lp_phy.subch0.cs), .ca_r(lp_phy.subch0.ca_r), .ca_f(lp_phy.subch0.ca_f),
    .write_dq(lp_phy.subch0.write_dq), .read_dq(lp_phy.subch0.read_dq));
  boot_stack u_stack1 (.clk, .fast_clk(clock_dfi), .rstn, 
    .cs(lp_phy.subch1.cs), .ca_r(lp_phy.subch1.ca_r), .ca_f(lp_phy.subch1.ca_f),
    .write_dq(lp_phy.subch1.write_dq), .read_dq(lp_phy.subch1.read_dq));
endmodule
