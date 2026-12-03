`timescale 1ns / 1ps

// AXI offset translator module
// Target operating frequency: 100MHz

module axi_offset_translator (

  // System signals
  input                             clk,
  input                             rstn,

  // Input for the base offset
  input [31:0]                      s_axi_lite_araddr,
  input [2:0]                       s_axi_lite_arprot,
  output                            s_axi_lite_arready,
  input [54:0]                      s_axi_lite_aruser,
  input                             s_axi_lite_arvalid,
  input [31:0]                      s_axi_lite_awaddr,
  input [2:0]                       s_axi_lite_awprot,
  output                            s_axi_lite_awready,
  input [54:0]                      s_axi_lite_awuser,
  input                             s_axi_lite_awvalid,
  input                             s_axi_lite_bready,
  output [1:0]                      s_axi_lite_bresp,
  output                            s_axi_lite_bvalid,
  output [31:0]                     s_axi_lite_rdata,
  input                             s_axi_lite_rready,
  output [1:0]                      s_axi_lite_rresp,
  output                            s_axi_lite_rvalid,
  input [31:0]                      s_axi_lite_wdata,
  output                            s_axi_lite_wready,
  input [3:0]                       s_axi_lite_wstrb,
  input                             s_axi_lite_wvalid,

  // AXI Input
  input [63:0]											S_AXI_BRIDGE_araddr,
  input [1:0]												S_AXI_BRIDGE_arburst,
  input [3:0]												S_AXI_BRIDGE_arid,
  input [7:0]												S_AXI_BRIDGE_arlen,
  output 														S_AXI_BRIDGE_arready,
  input [3:0]												S_AXI_BRIDGE_arregion,
  input [2:0]												S_AXI_BRIDGE_arsize,
  input [11:0]											S_AXI_BRIDGE_aruser,
  input 														S_AXI_BRIDGE_arvalid,
  input [63:0]											S_AXI_BRIDGE_awaddr,
  input [1:0]												S_AXI_BRIDGE_awburst,
  input [3:0]												S_AXI_BRIDGE_awid,
  input [7:0]												S_AXI_BRIDGE_awlen,
  output 														S_AXI_BRIDGE_awready,
  input [3:0]												S_AXI_BRIDGE_awregion,
  input [2:0]												S_AXI_BRIDGE_awsize,
  input [11:0]											S_AXI_BRIDGE_awuser,
  input 														S_AXI_BRIDGE_awvalid,
  output [3:0]											S_AXI_BRIDGE_bid,
  input 														S_AXI_BRIDGE_bready,
  output [1:0]											S_AXI_BRIDGE_bresp,
  output 														S_AXI_BRIDGE_bvalid,
  output [511:0]										S_AXI_BRIDGE_rdata,
  output [3:0]											S_AXI_BRIDGE_rid,
  output 														S_AXI_BRIDGE_rlast,
  input 														S_AXI_BRIDGE_rready,
  output [1:0]											S_AXI_BRIDGE_rresp,
  output [63:0]											S_AXI_BRIDGE_ruser,
  output 														S_AXI_BRIDGE_rvalid,
  input [511:0]											S_AXI_BRIDGE_wdata,
  input 														S_AXI_BRIDGE_wlast,
  output 														S_AXI_BRIDGE_wready,
  input [63:0]											S_AXI_BRIDGE_wstrb,
  input [63:0]											S_AXI_BRIDGE_wuser,
  input 														S_AXI_BRIDGE_wvalid,

  // AXI Output
  output [63:0]											M_AXI_BRIDGE_araddr,
  output [1:0]											M_AXI_BRIDGE_arburst,
  output [3:0]											M_AXI_BRIDGE_arid,
  output [7:0]											M_AXI_BRIDGE_arlen,
  input 														M_AXI_BRIDGE_arready,
  output [3:0]											M_AXI_BRIDGE_arregion,
  output [2:0]											M_AXI_BRIDGE_arsize,
  output [11:0]											M_AXI_BRIDGE_aruser,
  output 														M_AXI_BRIDGE_arvalid,
  output [63:0]											M_AXI_BRIDGE_awaddr,
  output [1:0]											M_AXI_BRIDGE_awburst,
  output [3:0]											M_AXI_BRIDGE_awid,
  output [7:0]											M_AXI_BRIDGE_awlen,
  input 														M_AXI_BRIDGE_awready,
  output [3:0]											M_AXI_BRIDGE_awregion,
  output [2:0]											M_AXI_BRIDGE_awsize,
  output [11:0]											M_AXI_BRIDGE_awuser,
  output 														M_AXI_BRIDGE_awvalid,
  input [3:0]												M_AXI_BRIDGE_bid,
  output 														M_AXI_BRIDGE_bready,
  input [1:0]												M_AXI_BRIDGE_bresp,
  input 														M_AXI_BRIDGE_bvalid,
  input [511:0]											M_AXI_BRIDGE_rdata,
  input [3:0]												M_AXI_BRIDGE_rid,
  input 														M_AXI_BRIDGE_rlast,
  output 														M_AXI_BRIDGE_rready,
  input [1:0]												M_AXI_BRIDGE_rresp,
  input [63:0]											M_AXI_BRIDGE_ruser,
  input 														M_AXI_BRIDGE_rvalid,
  output [511:0]										M_AXI_BRIDGE_wdata,
  output 														M_AXI_BRIDGE_wlast,
  input 														M_AXI_BRIDGE_wready,
  output [63:0]											M_AXI_BRIDGE_wstrb,
  output [63:0]											M_AXI_BRIDGE_wuser,
  output 														M_AXI_BRIDGE_wvalid

  ); 

//----------- AXI Connection ---------------------------------------------------------------------
	reg [63:0] r_dma_offset; // The AXI offset we have to add
	reg [63:0] n_dma_offset; // The AXI offset we have to add

//----------- AXI Connection ---------------------------------------------------------------------
  assign M_AXI_BRIDGE_araddr = S_AXI_BRIDGE_araddr + r_dma_offset;
  assign M_AXI_BRIDGE_arburst = S_AXI_BRIDGE_arburst;
  assign M_AXI_BRIDGE_arid = S_AXI_BRIDGE_arid;
  assign M_AXI_BRIDGE_arlen = S_AXI_BRIDGE_arlen;
  assign M_AXI_BRIDGE_arregion = S_AXI_BRIDGE_arregion;
  assign M_AXI_BRIDGE_arsize = S_AXI_BRIDGE_arsize;
  assign M_AXI_BRIDGE_aruser = S_AXI_BRIDGE_aruser;
  assign M_AXI_BRIDGE_arvalid = S_AXI_BRIDGE_arvalid;
  assign M_AXI_BRIDGE_awaddr = S_AXI_BRIDGE_awaddr + r_dma_offset;
  assign M_AXI_BRIDGE_awburst = S_AXI_BRIDGE_awburst;
  assign M_AXI_BRIDGE_awid = S_AXI_BRIDGE_awid;
  assign M_AXI_BRIDGE_awlen = S_AXI_BRIDGE_awlen;
  assign M_AXI_BRIDGE_awregion = S_AXI_BRIDGE_awregion;
  assign M_AXI_BRIDGE_awsize = S_AXI_BRIDGE_awsize;
  assign M_AXI_BRIDGE_awuser = S_AXI_BRIDGE_awuser;
  assign M_AXI_BRIDGE_awvalid = S_AXI_BRIDGE_awvalid;
  assign M_AXI_BRIDGE_bready = S_AXI_BRIDGE_bready;
  assign M_AXI_BRIDGE_rready = S_AXI_BRIDGE_rready;
  assign M_AXI_BRIDGE_wdata = S_AXI_BRIDGE_wdata;
  assign M_AXI_BRIDGE_wlast = S_AXI_BRIDGE_wlast;
  assign M_AXI_BRIDGE_wstrb = S_AXI_BRIDGE_wstrb;
  assign M_AXI_BRIDGE_wuser = S_AXI_BRIDGE_wuser;
  assign M_AXI_BRIDGE_wvalid = S_AXI_BRIDGE_wvalid;

  assign S_AXI_BRIDGE_arready = M_AXI_BRIDGE_arready;
  assign S_AXI_BRIDGE_awready = M_AXI_BRIDGE_awready;
  assign S_AXI_BRIDGE_bid = M_AXI_BRIDGE_bid;
  assign S_AXI_BRIDGE_bresp = M_AXI_BRIDGE_bresp;
  assign S_AXI_BRIDGE_bvalid = M_AXI_BRIDGE_bvalid;
  assign S_AXI_BRIDGE_rdata = M_AXI_BRIDGE_rdata;
  assign S_AXI_BRIDGE_rid = M_AXI_BRIDGE_rid;
  assign S_AXI_BRIDGE_rlast = M_AXI_BRIDGE_rlast;
  assign S_AXI_BRIDGE_rresp = M_AXI_BRIDGE_rresp;
  assign S_AXI_BRIDGE_ruser = M_AXI_BRIDGE_ruser;
  assign S_AXI_BRIDGE_rvalid = M_AXI_BRIDGE_rvalid;
  assign S_AXI_BRIDGE_wready = M_AXI_BRIDGE_wready;

//----------- Main FSM states ---------------------------------------------------------------------
  localparam IDLE = 0;
  localparam WR_HI = 1;
  localparam WR_LOW = 2;
  localparam BRESP = 3;

  reg [1:0] n_state;
  reg [1:0] state;

//----------- I/O Wires/Regs ---------------------------------------------------------------------
  reg                               r_s_axi_lite_awready;
  reg                               n_s_axi_lite_awready;
  reg                               r_s_axi_lite_wready;
  reg                               n_s_axi_lite_wready;
  reg                               r_s_axi_lite_bvalid;
  reg                               n_s_axi_lite_bvalid;

  assign s_axi_lite_awready = r_s_axi_lite_awready;
  assign s_axi_lite_wready = r_s_axi_lite_wready;
  assign s_axi_lite_bvalid = r_s_axi_lite_bvalid;
  assign s_axi_lite_bresp = 2'b00;
  assign s_axi_lite_arready = 1'b1;
  assign s_axi_lite_rdata = 0;
  assign s_axi_lite_rresp = 0;
  assign s_axi_lite_rvalid = 0;

//----------- FSM ---------------------------------------------------------------------
  always@* begin
    n_state = state;
		n_s_axi_lite_awready = r_s_axi_lite_awready;
		n_s_axi_lite_wready = r_s_axi_lite_wready;
		n_s_axi_lite_bvalid = r_s_axi_lite_bvalid;
		n_dma_offset = r_dma_offset;
    case(state)
      IDLE: begin
        if (s_axi_lite_awvalid&s_axi_lite_awready) begin
          n_s_axi_lite_awready = 1'b0;
					if (s_axi_lite_awaddr[2]==1'b1) begin
          	n_state = WR_HI;
					end
					else if (s_axi_lite_awaddr[2]==1'b0) begin
          	n_state = WR_LOW;
					end
        end
        else begin
          n_s_axi_lite_awready = 1'b1;
        end
      end
      WR_HI: begin
        if (s_axi_lite_wvalid&s_axi_lite_wready) begin
					n_dma_offset[63:32] = s_axi_lite_wdata;
					n_s_axi_lite_wready = 1'b0;
          n_state = BRESP;
        end
        else begin
					n_s_axi_lite_wready = 1'b1;
        end
      end
      WR_LOW: begin
        if (s_axi_lite_wvalid&s_axi_lite_wready) begin
					n_dma_offset[31:0] = s_axi_lite_wdata;
					n_s_axi_lite_wready = 1'b0;
          n_state = BRESP;
        end
        else begin
					n_s_axi_lite_wready = 1'b1;
        end
      end
      BRESP: begin
        if (s_axi_lite_bvalid&s_axi_lite_bready) begin
					n_s_axi_lite_bvalid = 1'b0;
          n_state = IDLE;
        end
        else begin
					n_s_axi_lite_bvalid = 1'b1;
        end
      end
    endcase
  end

  always@(posedge clk or negedge rstn) begin
    if (!rstn) begin
			state <= IDLE;
			r_s_axi_lite_awready <= 0;
			r_s_axi_lite_wready <= 0;
			r_s_axi_lite_bvalid <= 0;
			r_dma_offset <= 0;
    end
    else begin
			state <= n_state;
			r_s_axi_lite_awready <= n_s_axi_lite_awready;
			r_s_axi_lite_wready <= n_s_axi_lite_wready;
			r_s_axi_lite_bvalid <= n_s_axi_lite_bvalid;
			r_dma_offset <= n_dma_offset;
    end 
  end

endmodule
