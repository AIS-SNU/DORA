create_bd_design design_1
source [file join $board_dir tcl memory_system.tcl]

proc create_mess_test {} {
    current_bd_instance [create_bd_cell -type hier mess_test]
    create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:aximm_rtl:1.0 S_AXI_CTRL
    create_bd_intf_pin -mode Master -vlnv dora.org:interface:mess_ch_32b_rtl:1.0 MESS_CH_32B
    create_bd_pin -dir I -type clk clk
    create_bd_pin -dir I -type rst rstn

    create_bd_cell -type module -reference mess_axi_ctrl mess_axi_ctrl_0
    create_bd_cell -type module -reference mess_ch_runner_wrapper mess_ch_runner_0
    connect_interfaces S_AXI_CTRL mess_axi_ctrl_0/S_AXI_CTRL
    connect_interfaces mess_ch_runner_0/MESS_CH_32B MESS_CH_32B
    foreach pin {reg_addr reg_write reg_wdata reg_rdata} {
        connect_pins mess_axi_ctrl_0/$pin mess_ch_runner_0/$pin
    }
    connect_pins clk mess_axi_ctrl_0/clk mess_ch_runner_0/clk
    connect_pins rstn mess_axi_ctrl_0/rstn mess_ch_runner_0/rstn
    current_bd_instance /
}

proc create_mess_memory_controller {} {
    current_bd_instance [create_bd_cell -type hier memory_controller]
    create_bd_intf_pin -mode Slave -vlnv dora.org:interface:mess_ch_32b_rtl:1.0 MESS_CH_32B
    create_bd_intf_pin -mode Master -vlnv dora.org:interface:lpddr6_phy_rtl:1.0 LPDDR6_PHY
    create_bd_pin -dir I -type clk clk
    create_bd_pin -dir I -type rst rstn

    create_bd_cell -type module -reference mem_ctrl_ch_32B_wrapper mem_ctrl_ch_32B_0
    connect_interfaces MESS_CH_32B mem_ctrl_ch_32B_0/MESS_CH_32B
    connect_interfaces mem_ctrl_ch_32B_0/LPDDR6_PHY LPDDR6_PHY
    connect_pins clk mem_ctrl_ch_32B_0/clk
    connect_pins rstn mem_ctrl_ch_32B_0/rstn
    current_bd_instance /
}

proc create_peripherals {} {
    current_bd_instance [create_bd_cell -type hier peripherals]
    create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_CTRL
    create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:pcie_7x_mgt_rtl:1.0 pcie_mgt_0
    foreach pin {pcie_refclk sysclk2 sysclk3} {
        create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:diff_clock_rtl:1.0 $pin
    }
    foreach pin {clk dfi_clk apb_clk} {create_bd_pin -dir O -type clk $pin}
    create_bd_pin -dir O -type rst rstn
    create_bd_pin -dir I -type rst sys_rstn
    create_bd_pin -dir O -from 0 -to 0 HBM_CATTRIP

    set util_ds_buf_1 [create_bd_cell -type ip -vlnv xilinx.com:ip:util_ds_buf:2.2 util_ds_buf_1]
    set_property -dict [list \
      CONFIG.C_BUF_TYPE {IBUFDSGTE} \
      CONFIG.DIFF_CLK_IN_BOARD_INTERFACE {Custom} \
    ] $util_ds_buf_1

    set util_ds_buf_0 [create_bd_cell -type ip -vlnv xilinx.com:ip:util_ds_buf:2.2 util_ds_buf_0]
    set_property CONFIG.DIFF_CLK_IN_BOARD_INTERFACE {Custom} $util_ds_buf_0

    set util_ds_buf_2 [create_bd_cell -type ip -vlnv xilinx.com:ip:util_ds_buf:2.2 util_ds_buf_2]
    set_property CONFIG.DIFF_CLK_IN_BOARD_INTERFACE {Custom} $util_ds_buf_2

    set clk_wiz_0 [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clk_wiz_0]
    set_property -dict [list \
      CONFIG.CLKOUT1_DRIVES {Buffer} \
      CONFIG.CLKOUT1_JITTER {90.074} \
      CONFIG.CLKOUT1_PHASE_ERROR {87.180} \
      CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {400.000} \
      CONFIG.CLKOUT2_DRIVES {Buffer} \
      CONFIG.CLKOUT2_JITTER {115.831} \
      CONFIG.CLKOUT2_PHASE_ERROR {87.180} \
      CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {100.000} \
      CONFIG.CLKOUT2_USED {true} \
      CONFIG.CLKOUT3_DRIVES {Buffer} \
      CONFIG.CLKOUT3_JITTER {80.879} \
      CONFIG.CLKOUT3_PHASE_ERROR {80.549} \
      CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {100.000} \
      CONFIG.CLKOUT3_USED {false} \
      CONFIG.CLKOUT4_DRIVES {Buffer} \
      CONFIG.CLKOUT5_DRIVES {Buffer} \
      CONFIG.CLKOUT6_DRIVES {Buffer} \
      CONFIG.CLKOUT7_DRIVES {Buffer} \
      CONFIG.CLK_IN1_BOARD_INTERFACE {Custom} \
      CONFIG.MMCM_CLKFBOUT_MULT_F {12.000} \
      CONFIG.MMCM_CLKOUT0_DIVIDE_F {3.000} \
      CONFIG.MMCM_CLKOUT1_DIVIDE {12} \
      CONFIG.MMCM_CLKOUT2_DIVIDE {1} \
      CONFIG.MMCM_DIVCLK_DIVIDE {1} \
      CONFIG.NUM_OUT_CLKS {2} \
      CONFIG.OPTIMIZE_CLOCKING_STRUCTURE_EN {true} \
      CONFIG.PRIM_SOURCE {No_buffer} \
      CONFIG.RESET_PORT {resetn} \
      CONFIG.RESET_TYPE {ACTIVE_LOW} \
      CONFIG.SECONDARY_SOURCE {Single_ended_clock_capable_pin} \
      CONFIG.USE_LOCKED {false} \
      CONFIG.USE_PHASE_ALIGNMENT {false} \
    ] $clk_wiz_0

    create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_1

    set qdma_0 [create_bd_cell -type ip -vlnv xilinx.com:ip:qdma:5.0 qdma_0]
    set_property -dict [list \
      CONFIG.axibar_notranslate {true} \
      CONFIG.dma_intf_sel_qdma {AXI_MM} \
      CONFIG.en_bridge_slv {false} \
      CONFIG.pcie_blk_locn {PCIE4C_X1Y1} \
      CONFIG.pf0_bar2_enabled_qdma {false} \
      CONFIG.axilite_master_en {false} \
      CONFIG.pl_link_cap_max_link_width {X16} \
    ] $qdma_0

    set smartconnect_0 [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 smartconnect_0]
    set_property -dict [list \
      CONFIG.NUM_CLKS {2} \
      CONFIG.NUM_SI {1} \
    ] $smartconnect_0

    create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_0

    set xlconstant_4 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 xlconstant_4]
    set_property CONFIG.CONST_VAL {0} $xlconstant_4

    connect_interfaces qdma_0/M_AXI smartconnect_0/S00_AXI
    connect_interfaces smartconnect_0/M00_AXI M_AXI_CTRL
    connect_interfaces pcie_mgt_0 qdma_0/pcie_mgt
    connect_interfaces pcie_refclk util_ds_buf_1/CLK_IN_D
    connect_interfaces sysclk2 util_ds_buf_2/CLK_IN_D
    connect_interfaces sysclk3 util_ds_buf_0/CLK_IN_D

    connect_pins clk_wiz_0/clk_out1 dfi_clk
    connect_pins clk_wiz_0/clk_out2 clk smartconnect_0/aclk proc_sys_reset_1/slowest_sync_clk
    connect_pins util_ds_buf_2/IBUF_OUT apb_clk
    connect_pins util_ds_buf_0/IBUF_OUT clk_wiz_0/clk_in1
    connect_pins util_ds_buf_1/IBUF_DS_ODIV2 qdma_0/sys_clk
    connect_pins util_ds_buf_1/IBUF_OUT qdma_0/sys_clk_gt
    connect_pins sys_rstn clk_wiz_0/resetn proc_sys_reset_1/ext_reset_in qdma_0/sys_rst_n
    connect_pins proc_sys_reset_1/peripheral_aresetn rstn
    connect_pins qdma_0/axi_aclk smartconnect_0/aclk1
    connect_pins qdma_0/axi_aresetn smartconnect_0/aresetn
    connect_pins xlconstant_4/dout HBM_CATTRIP
    connect_pins xlconstant_0/dout qdma_0/soft_reset_n qdma_0/tm_dsc_sts_rdy qdma_0/qsts_out_rdy
    foreach {width pins} {
        1  {usr_irq_in_vld dsc_crdt_in_dir dsc_crdt_in_fence dsc_crdt_in_vld}
        8  {usr_irq_in_fnc}
        11 {usr_irq_in_vec dsc_crdt_in_qid}
        16 {dsc_crdt_in_crdt}
    } {
        set zero [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const0_${width}b]
        set_property -dict [list CONFIG.CONST_WIDTH $width CONFIG.CONST_VAL 0] $zero
        foreach pin $pins {connect_pins $zero/dout qdma_0/$pin}
    }
    current_bd_instance /
}

# Top-level ports and cells
foreach port {pcie_refclk sysclk2 sysclk3} {
    create_bd_intf_port -mode Slave -vlnv xilinx.com:interface:diff_clock_rtl:1.0 $port
}
create_bd_intf_port -mode Master -vlnv xilinx.com:interface:pcie_7x_mgt_rtl:1.0 pcie_mgt_0
create_bd_port -dir I -type rst sys_rstn
create_bd_port -dir O -from 0 -to 0 HBM_CATTRIP

create_mess_test
create_mess_memory_controller
create_emulator
create_peripherals
connect_interfaces peripherals/M_AXI_CTRL mess_test/S_AXI_CTRL
connect_interfaces mess_test/MESS_CH_32B memory_controller/MESS_CH_32B
connect_interfaces memory_controller/LPDDR6_PHY emulator/LPDDR6_PHY
connect_pins peripherals/clk mess_test/clk memory_controller/clk emulator/clk
connect_pins peripherals/rstn mess_test/rstn memory_controller/rstn emulator/rstn
connect_pins peripherals/dfi_clk emulator/dfi_clk
connect_pins peripherals/apb_clk emulator/apb_clk
foreach port {pcie_refclk pcie_mgt_0 sysclk2 sysclk3} {
    connect_bd_intf_net [get_bd_intf_ports $port] [get_bd_intf_pins peripherals/$port]
}
connect_bd_net [get_bd_ports sys_rstn] [get_bd_pins peripherals/sys_rstn] [get_bd_pins emulator/sys_rstn]
connect_bd_net [get_bd_ports HBM_CATTRIP] [get_bd_pins peripherals/HBM_CATTRIP]

assign_bd_address -offset 0 -range 0x10000 -target_address_space [get_bd_addr_spaces peripherals/qdma_0/M_AXI] [get_bd_addr_segs mess_test/mess_axi_ctrl_0/S_AXI_CTRL/reg0] -force

validate_bd_design
save_bd_design
