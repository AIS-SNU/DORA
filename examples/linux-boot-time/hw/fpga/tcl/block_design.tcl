create_bd_design design_1
source [file join $common tcl memory_system.tcl]

proc create_peripherals {} {
    current_bd_instance [create_bd_cell -type hier peripherals]
    create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:aximm_rtl:1.0 M_AXI_FBUS
    create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:pcie_7x_mgt_rtl:1.0 pcie_mgt_0
    foreach port {pcie_refclk sysclk2 sysclk3} {
        create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:diff_clock_rtl:1.0 $port
    }
    foreach pin {clk dfi_clk apb_clk} {create_bd_pin -dir O -type clk $pin}
    foreach pin {rstn cpu_reset} {create_bd_pin -dir O -type rst $pin}
    create_bd_pin -dir I -type rst sys_rstn
    create_bd_pin -dir O -from 0 -to 0 HBM_CATTRIP
    create_bd_pin -dir I rocket_start
    create_bd_pin -dir I done
    create_bd_pin -dir O start_measure

    foreach port {sysclk2 sysclk3 pcie_refclk} {
        set buf [create_bd_cell -type ip -vlnv xilinx.com:ip:util_ds_buf:2.2 ${port}_buf]
        set_property CONFIG.DIFF_CLK_IN_BOARD_INTERFACE Custom $buf
        if {$port eq "pcie_refclk"} {set_property CONFIG.C_BUF_TYPE IBUFDSGTE $buf}
        connect_interfaces $port $buf/CLK_IN_D
    }

    set clocks [create_bd_cell -type ip -vlnv xilinx.com:ip:clk_wiz:6.0 clocks]
    set_property -dict [list CONFIG.CLK_IN1_BOARD_INTERFACE Custom CONFIG.PRIM_SOURCE No_buffer \
        CONFIG.CLKOUT1_REQUESTED_OUT_FREQ 400.000 CONFIG.CLKOUT2_USED true \
        CONFIG.CLKOUT2_REQUESTED_OUT_FREQ 100.000 CONFIG.NUM_OUT_CLKS 2 \
        CONFIG.USE_LOCKED false CONFIG.USE_PHASE_ALIGNMENT false \
        CONFIG.OPTIMIZE_CLOCKING_STRUCTURE_EN true CONFIG.RESET_PORT resetn CONFIG.RESET_TYPE ACTIVE_LOW] $clocks
    set reset [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]

    set qdma [create_bd_cell -type ip -vlnv xilinx.com:ip:qdma:5.0 qdma_0]
    set_property -dict [list CONFIG.axibar_notranslate true CONFIG.dma_intf_sel_qdma AXI_MM \
        CONFIG.axilite_master_en true CONFIG.en_bridge_slv false CONFIG.pcie_blk_locn PCIE4C_X1Y1 \
        CONFIG.pf0_bar2_enabled_qdma true CONFIG.pf0_bar2_scale_qdma Kilobytes \
        CONFIG.pf0_bar2_size_qdma 8 CONFIG.pf0_bar2_type_qdma AXI_Lite_Master \
        CONFIG.pl_link_cap_max_link_width X16] $qdma
    set counter [create_bd_cell -type module -reference rocket_interval_counter boot_counter]

    foreach {name master slave} [list image_dma $qdma/M_AXI M_AXI_FBUS bar2 $qdma/M_AXI_LITE $counter/S_AXI] {
        set bridge [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect:1.0 $name]
        set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 1 CONFIG.NUM_CLKS 2] $bridge
        connect_interfaces $master $bridge/S00_AXI
        connect_interfaces $bridge/M00_AXI $slave
    }
    connect_interfaces pcie_mgt_0 $qdma/pcie_mgt

    connect_pins sysclk3_buf/IBUF_OUT $clocks/clk_in1
    connect_pins sysclk2_buf/IBUF_OUT apb_clk
    connect_pins pcie_refclk_buf/IBUF_OUT $qdma/sys_clk_gt
    connect_pins pcie_refclk_buf/IBUF_DS_ODIV2 $qdma/sys_clk
    connect_pins $qdma/axi_aclk image_dma/aclk bar2/aclk
    connect_pins $qdma/axi_aresetn image_dma/aresetn bar2/aresetn
    connect_pins $clocks/clk_out1 dfi_clk
    connect_pins $clocks/clk_out2 clk $counter/clk $reset/slowest_sync_clk image_dma/aclk1 bar2/aclk1
    connect_pins sys_rstn $clocks/resetn $reset/ext_reset_in $qdma/sys_rst_n
    connect_pins $reset/mb_reset cpu_reset
    connect_pins $reset/peripheral_aresetn rstn $counter/rstn
    connect_pins rocket_start $counter/rocket_start
    connect_pins done $counter/done
    connect_pins $counter/start_measure start_measure

    set one [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const1]
    connect_pins $one/dout $qdma/soft_reset_n $qdma/tm_dsc_sts_rdy $qdma/qsts_out_rdy
    foreach {width pins} {
        1  {usr_irq_in_vld dsc_crdt_in_dir dsc_crdt_in_fence dsc_crdt_in_vld}
        8  {usr_irq_in_fnc}
        11 {usr_irq_in_vec dsc_crdt_in_qid}
        16 {dsc_crdt_in_crdt}
    } {
        set zero [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const0_${width}b]
        set_property -dict [list CONFIG.CONST_WIDTH $width CONFIG.CONST_VAL 0] $zero
        foreach pin $pins {connect_pins $zero/dout $qdma/$pin}
    }
    connect_pins const0_1b/dout HBM_CATTRIP
    current_bd_instance /
}

foreach port {pcie_refclk sysclk2 sysclk3} {
    create_bd_intf_port -mode Slave -vlnv xilinx.com:interface:diff_clock_rtl:1.0 $port
}
create_bd_intf_port -mode Master -vlnv xilinx.com:interface:pcie_7x_mgt_rtl:1.0 pcie_mgt_0
set_property CONFIG.POLARITY ACTIVE_LOW [create_bd_port -dir I -type rst sys_rstn]
create_bd_port -dir O -from 0 -to 0 HBM_CATTRIP
create_bd_port -dir O uart_txd
create_bd_port -dir I uart_rxd

set cpu [create_bd_cell -type ip -vlnv user.org:user:${cpu_ip}:1.0 boom_0]
create_memory_controller
set tickets_per_stream 8
set_property -dict [list CONFIG.READ_DEPTH 1 CONFIG.WRITE_DEPTH 1 CONFIG.TICKET_NUM $tickets_per_stream CONFIG.STREAM_WR_FIFO_DEPTH [expr {2 * $tickets_per_stream}]] [get_bd_cells memory_controller/mem_ctrl_ch_top_wrapper_0]
create_emulator
create_peripherals

connect_interfaces $cpu/axi4_mem memory_controller/S_AXI_CPU
connect_interfaces memory_controller/LPDDR6_PHY emulator/LPDDR6_PHY
connect_interfaces peripherals/M_AXI_FBUS $cpu/axi4_fbus
connect_pins peripherals/clk $cpu/clock_uncore memory_controller/clk emulator/clk
connect_pins peripherals/rstn memory_controller/rstn emulator/rstn
connect_pins peripherals/cpu_reset $cpu/reset_io
connect_pins peripherals/dfi_clk emulator/dfi_clk
connect_pins peripherals/apb_clk emulator/apb_clk
connect_pins $cpu/rocket_boot_start peripherals/rocket_start
connect_pins $cpu/gpio_0_pins_0_o_oval peripherals/done
connect_pins peripherals/start_measure $cpu/gpio_0_pins_0_i_ival $cpu/gpio_0_pins_0_i_po

foreach port {pcie_refclk pcie_mgt_0 sysclk2 sysclk3} {
    connect_bd_intf_net [get_bd_intf_ports $port] [get_bd_intf_pins peripherals/$port]
}
connect_bd_net [get_bd_ports sys_rstn] [get_bd_pins peripherals/sys_rstn] [get_bd_pins emulator/sys_rstn]
connect_bd_net [get_bd_ports HBM_CATTRIP] [get_bd_pins peripherals/HBM_CATTRIP]
connect_bd_net [get_bd_ports uart_txd] [get_bd_pins $cpu/uart_0_txd]
connect_bd_net [get_bd_ports uart_rxd] [get_bd_pins $cpu/uart_0_rxd]

assign_bd_address -offset 0 -range 0x000200000000 -target_address_space [get_bd_addr_spaces $cpu/axi4_mem] [get_bd_addr_segs memory_controller/axi_cpu_64B_0/S_AXI_LP/reg0]
assign_bd_address -offset 0 -range 0x000200000000 -target_address_space [get_bd_addr_spaces peripherals/qdma_0/M_AXI] [get_bd_addr_segs $cpu/axi4_fbus/core]
assign_bd_address -offset 0 -range 0x1000 -target_address_space [get_bd_addr_spaces peripherals/qdma_0/M_AXI_LITE] [get_bd_addr_segs peripherals/boot_counter/S_AXI/reg0]
validate_bd_design
save_bd_design
