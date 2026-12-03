`ifndef DORA_MESS_AXI_CTRL_V
`define DORA_MESS_AXI_CTRL_V
`timescale 1ns / 1ps

module mess_axi_ctrl (
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME clk, ASSOCIATED_BUSIF S_AXI_CTRL, ASSOCIATED_RESET rstn" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 clk CLK" *)
    input          clk,
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME rstn, POLARITY ACTIVE_LOW" *)
    (* X_INTERFACE_INFO = "xilinx.com:signal:reset:1.0 rstn RST" *)
    input          rstn,

    // AXI4-Lite control/status slave
    (* X_INTERFACE_PARAMETER = "XIL_INTERFACENAME S_AXI_CTRL, PROTOCOL AXI4LITE, DATA_WIDTH 32, ADDR_WIDTH 16, HAS_BURST 0, HAS_LOCK 0, HAS_PROT 1, HAS_CACHE 0, HAS_QOS 0, HAS_REGION 0, SUPPORTS_NARROW_BURST 0" *)
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWADDR" *)
    input  [15:0]  S_AXI_CTRL_awaddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWPROT" *)
    input  [2:0]   S_AXI_CTRL_awprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWVALID" *)
    input          S_AXI_CTRL_awvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL AWREADY" *)
    output         S_AXI_CTRL_awready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WDATA" *)
    input  [31:0]  S_AXI_CTRL_wdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WSTRB" *)
    input  [3:0]   S_AXI_CTRL_wstrb,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WVALID" *)
    input          S_AXI_CTRL_wvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL WREADY" *)
    output         S_AXI_CTRL_wready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL BRESP" *)
    output [1:0]   S_AXI_CTRL_bresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL BVALID" *)
    output         S_AXI_CTRL_bvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL BREADY" *)
    input          S_AXI_CTRL_bready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARADDR" *)
    input  [15:0]  S_AXI_CTRL_araddr,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARPROT" *)
    input  [2:0]   S_AXI_CTRL_arprot,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARVALID" *)
    input          S_AXI_CTRL_arvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL ARREADY" *)
    output         S_AXI_CTRL_arready,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RDATA" *)
    output [31:0]  S_AXI_CTRL_rdata,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RRESP" *)
    output [1:0]   S_AXI_CTRL_rresp,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RVALID" *)
    output         S_AXI_CTRL_rvalid,
    (* X_INTERFACE_INFO = "xilinx.com:interface:aximm:1.0 S_AXI_CTRL RREADY" *)
    input          S_AXI_CTRL_rready,

    output [11:0] reg_addr,
    output reg_write,
    output [31:0] reg_wdata,
    input [31:0] reg_rdata
  );

  // Buffer AW and W independently; a completed write has priority on the register port
  reg [11:0] write_addr;
  reg [31:0] write_data;
  reg [3:0] write_strb;
  reg have_aw, have_w;
  reg bvalid, rvalid, read_pending;
  reg [11:0] read_addr;
  reg [1:0] bresp, rresp;
  reg [31:0] read_data;

  wire write_pending, write_full_word;

  assign write_pending = have_aw && have_w && !read_pending;
  assign write_full_word = (&write_strb) && (write_addr[1:0] == 2'b00);
  assign reg_write = write_pending && write_full_word;
  assign reg_wdata = write_data;
  assign reg_addr = read_pending ? read_addr : (write_pending ? write_addr : S_AXI_CTRL_araddr[11:0]);

  assign S_AXI_CTRL_awready = !have_aw && !bvalid;
  assign S_AXI_CTRL_wready  = !have_w && !bvalid;
  assign S_AXI_CTRL_bvalid  = bvalid;
  assign S_AXI_CTRL_bresp   = bresp;
  assign S_AXI_CTRL_arready = !rvalid && !read_pending && !write_pending;
  assign S_AXI_CTRL_rvalid  = rvalid;
  assign S_AXI_CTRL_rdata   = read_data;
  assign S_AXI_CTRL_rresp   = rresp;

  always @(posedge clk) begin
    if (!rstn) begin
      have_aw <= 1'b0;
      have_w  <= 1'b0;
      bvalid  <= 1'b0;
      rvalid  <= 1'b0;
      read_pending <= 1'b0;
    end
    else begin
      if (S_AXI_CTRL_awvalid && S_AXI_CTRL_awready) begin
        write_addr <= S_AXI_CTRL_awaddr[11:0];
        have_aw <= 1'b1;
      end
      if (S_AXI_CTRL_wvalid && S_AXI_CTRL_wready) begin
        write_data <= S_AXI_CTRL_wdata;
        write_strb <= S_AXI_CTRL_wstrb;
        have_w <= 1'b1;
      end
      if (write_pending) begin
        have_aw <= 1'b0;
        have_w <= 1'b0;
        bvalid <= 1'b1;
        // Empty writes are ignored and partial or unaligned writes return SLVERR
        bresp <= (write_full_word || write_strb == 4'b0) ? 2'b00 : 2'b10;
      end
      else if (S_AXI_CTRL_bready) begin
        bvalid <= 1'b0;
      end
      if (S_AXI_CTRL_arvalid && S_AXI_CTRL_arready) begin
        read_addr <= S_AXI_CTRL_araddr[11:0];
        read_pending <= 1'b1;
        rresp <= (S_AXI_CTRL_araddr[1:0] == 2'b00) ? 2'b00 : 2'b10;
      end
      else if (read_pending) begin
        read_pending <= 1'b0;
        rvalid <= 1'b1;
        read_data <= reg_rdata;
      end
      else if (S_AXI_CTRL_rready) begin
        rvalid <= 1'b0;
      end
    end
  end
endmodule
`endif
