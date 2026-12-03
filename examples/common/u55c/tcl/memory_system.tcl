proc connect_pins {first args} {
    set pins [list [get_bd_pins $first]]
    foreach pin $args {
        lappend pins [get_bd_pins $pin]
    }
    connect_bd_net {*}$pins
}

proc connect_interfaces {first second} {
    connect_bd_intf_net [get_bd_intf_pins $first] [get_bd_intf_pins $second]
}

proc create_memory_controller {} {
    current_bd_instance [create_bd_cell -type hier memory_controller]
    create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:aximm_rtl:1.0 S_AXI_CPU
    create_bd_pin -dir I -type clk clk
    create_bd_pin -dir I -type rst rstn

    create_bd_cell -type module -reference axi_cpu_64B axi_cpu_64B_0
    create_bd_cell -type module -reference mem_ctrl_ch_top_wrapper mem_ctrl_ch_top_wrapper_0
    connect_interfaces S_AXI_CPU axi_cpu_64B_0/S_AXI_LP
    foreach channel {AR AW W R} {
        connect_interfaces axi_cpu_64B_0/M_AXIS_${channel} mem_ctrl_ch_top_wrapper_0/S_AXIS_${channel}
    }
    connect_interfaces mem_ctrl_ch_top_wrapper_0/M_AXIS_B axi_cpu_64B_0/S_AXIS_B
    connect_pins clk axi_cpu_64B_0/clk mem_ctrl_ch_top_wrapper_0/clk
    connect_pins rstn axi_cpu_64B_0/rstn mem_ctrl_ch_top_wrapper_0/rstn
    create_bd_intf_pin -mode Master -vlnv dora.org:interface:lpddr6_phy_rtl:1.0 LPDDR6_PHY
    connect_interfaces mem_ctrl_ch_top_wrapper_0/LPDDR6_PHY LPDDR6_PHY
    current_bd_instance /
}

proc create_hbm {sc} {
    set hbm [create_bd_cell -type ip -vlnv xilinx.com:ip:hbm:1.0 hbm_[expr {$sc + 1}]]
    set_property -dict [list \
      CONFIG.USER_APB_EN {false} \
      CONFIG.USER_AUTO_POPULATE {yes} \
      CONFIG.USER_CTRL_PHY_MODE {Physical_Layer_Only} \
      CONFIG.USER_HBM_DENSITY {8GB} \
      CONFIG.USER_HBM_TCK_0 {800} \
      CONFIG.USER_MC0_BURST_RW_REFRESH_HOLDOFF {true} \
      CONFIG.USER_MC0_CLOSE_PAGE_REORDER {false} \
      CONFIG.USER_MC0_ECC_BYPASS {true} \
      CONFIG.USER_MC0_EN_DATA_MASK {false} \
      CONFIG.USER_MC0_EN_SBREF {true} \
      CONFIG.USER_MC0_LOOKAHEAD_ACT {false} \
      CONFIG.USER_MC0_LOOKAHEAD_PCH {false} \
      CONFIG.USER_MC0_LOOKAHEAD_SBRF {true} \
      CONFIG.USER_MC0_MAINTAIN_COHERENCY {false} \
      CONFIG.USER_MC0_POP_EN {false} \
      CONFIG.USER_MC0_REF_TEMP_COMP {false} \
      CONFIG.USER_MC0_REORDER_EN {false} \
      CONFIG.USER_PHY_ENABLE_00 {TRUE} \
      CONFIG.USER_PHY_ENABLE_01 {TRUE} \
      CONFIG.USER_PHY_ENABLE_02 {TRUE} \
      CONFIG.USER_PHY_ENABLE_03 {TRUE} \
      CONFIG.USER_PHY_ENABLE_04 {TRUE} \
      CONFIG.USER_PHY_ENABLE_05 {TRUE} \
      CONFIG.USER_PHY_ENABLE_06 {TRUE} \
      CONFIG.USER_PHY_ENABLE_07 {TRUE} \
      CONFIG.USER_PHY_ENABLE_08 {FALSE} \
      CONFIG.USER_PHY_ENABLE_09 {FALSE} \
      CONFIG.USER_PHY_ENABLE_10 {FALSE} \
      CONFIG.USER_PHY_ENABLE_11 {FALSE} \
      CONFIG.USER_PHY_ENABLE_12 {FALSE} \
      CONFIG.USER_PHY_ENABLE_13 {FALSE} \
      CONFIG.USER_PHY_ENABLE_14 {FALSE} \
      CONFIG.USER_PHY_ENABLE_15 {FALSE} \
      CONFIG.USER_WL_0 {0x08} \
      CONFIG.USER_WL_1 {0x08} \
    ] $hbm
    if {$sc == 1} {set_property CONFIG.USER_SINGLE_STACK_SELECTION RIGHT $hbm}
    return $hbm
}

proc create_row_buffer {name} {
    set bram [create_bd_cell -type ip -vlnv xilinx.com:ip:blk_mem_gen:8.4 $name]
    set_property -dict [list \
      CONFIG.Enable_32bit_Address {false} \
      CONFIG.Enable_B {Use_ENB_Pin} \
      CONFIG.Memory_Type {True_Dual_Port_RAM} \
      CONFIG.Port_B_Clock {100} \
      CONFIG.Port_B_Enable_Rate {100} \
      CONFIG.Port_B_Write_Rate {50} \
      CONFIG.Read_Width_A {256} \
      CONFIG.Read_Width_B {256} \
      CONFIG.Register_PortA_Output_of_Memory_Primitives {true} \
      CONFIG.Register_PortB_Output_of_Memory_Primitives {false} \
      CONFIG.Use_Byte_Write_Enable {false} \
      CONFIG.Use_RSTA_Pin {false} \
      CONFIG.Write_Depth_A {64} \
      CONFIG.Write_Width_A {256} \
      CONFIG.Write_Width_B {256} \
      CONFIG.use_bram_block {Stand_Alone} \
    ] $bram
}

proc create_backend {} {
    current_bd_instance [create_bd_cell -type hier backend]
    foreach pin {clk dfi_clk apb_clk} {create_bd_pin -dir I -type clk $pin}
    foreach pin {rstn sys_rstn} {create_bd_pin -dir I -type rst $pin}

    create_bd_cell -type module -reference HBM_reset HBM_reset_0
    create_bd_cell -type module -reference dfi_reset_dup dfi_reset_dup_0
    create_bd_cell -type module -reference dfi_reset_dup_2ch dfi_reset_dup_2ch_0
    foreach width {1 7} {
        set zero [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 const0_${width}b]
        set_property -dict [list CONFIG.CONST_VAL 0 CONFIG.CONST_WIDTH $width] $zero
    }
    connect_pins apb_clk HBM_reset_0/apb_pclk
    connect_pins sys_rstn HBM_reset_0/global_rst_n
    connect_pins dfi_clk HBM_reset_0/dfi_clk dfi_reset_dup_0/clk dfi_reset_dup_2ch_0/clk
    connect_pins HBM_reset_0/dfi_rst_n dfi_reset_dup_0/rst_n_in
    connect_pins dfi_reset_dup_0/rst_n_user dfi_reset_dup_2ch_0/rst_n_in

    foreach sc {0 1} {
        set stack [expr {$sc + 1}]
        set hbm [create_hbm $sc]
        set reset [create_bd_cell -type module -reference dfi_reset_dup_subch dfi_reset_dup_subch${sc}]
        connect_pins apb_clk $hbm/HBM_REF_CLK_0 $hbm/APB_0_PCLK
        connect_pins HBM_reset_0/apb_rst_n $hbm/APB_0_PRESET_N
        connect_pins dfi_clk $reset/clk
        connect_pins dfi_reset_dup_2ch_0/rst_n_sub_ch_${sc} $reset/rst_n_in

        for {set ch 0} {$ch < 8} {incr ch} {
            set handler [create_bd_cell -type module -reference bank_tile_handler_ch_phy bank_tile_handler_subch${sc}_ch${ch}]
            set_property -dict [list CONFIG.STACK_IDX $sc CONFIG.CH_IDX $ch CONFIG.OP_BA $ch] $handler
            connect_pins dfi_clk $handler/clk $hbm/dfi_${ch}_clk
            connect_pins dfi_reset_dup_0/rst_n_hbm_${stack} $hbm/dfi_${ch}_rst_n
            connect_pins $reset/rst_n_bank_${ch} $handler/rstn
            connect_pins const0_1b/dout $handler/apb_complete_0 $handler/apb_complete_1 $handler/DRAM_0_STAT_CATTRIP $handler/DRAM_1_STAT_CATTRIP
            connect_pins const0_7b/dout $handler/DRAM_0_STAT_TEMP $handler/DRAM_1_STAT_TEMP

            foreach signal {
                init_start init_complete aw_ck_dis lp_pwr_e_req lp_sr_e_req
                aw_tx_indx_ld dw_tx_indx_ld dw_rx_indx_ld ctrlupd_ack ctrlupd_req phyupd_ack phyupd_req dw_rddata_valid
            } {
                connect_pins $handler/dfi_${signal} $hbm/dfi_${ch}_${signal}
            }
            foreach phase {p0 p1} {
                foreach signal {
                    aw_ck aw_cke aw_row aw_col dw_rddata dw_wrdata dw_wrdata_mask dw_wrdata_dbi
                    dw_wrdata_par dw_wrdata_dq_en dw_wrdata_par_en dw_wrdata_dqs
                } {
                    connect_pins $handler/dfi_${signal}_${phase} $hbm/dfi_${ch}_${signal}_${phase}
                }
            }
            connect_pins $handler/dfi_rst_buf_n $hbm/dfi_${ch}_out_rst_n
            connect_pins $handler/dfi_lp_pwr_x_e_req $hbm/dfi_${ch}_lp_pwr_x_req

            foreach pc {0 1} {
                set bank [expr {2 * $ch + $pc}]
                set prefix subch${sc}_bg[expr {$bank / 4}]_ba[expr {$bank % 4}]
                create_bd_intf_pin -mode Master -vlnv xilinx.com:interface:bram_rtl:1.0 ${prefix}_BRAM
                create_bd_intf_pin -mode Slave -vlnv xilinx.com:interface:axis_rtl:1.0 ${prefix}_CTRL_AXIS
                set cdc [create_bd_cell -type ip -vlnv xilinx.com:ip:axis_clock_converter:1.1 ${prefix}_ctrl_cdc]
                connect_interfaces ${prefix}_CTRL_AXIS $cdc/S_AXIS
                connect_interfaces $cdc/M_AXIS $handler/PC${pc}_CTRL_AXIS
                connect_interfaces $handler/PC${pc}_BRAM ${prefix}_BRAM
                connect_pins clk $cdc/s_axis_aclk
                connect_pins rstn $cdc/s_axis_aresetn
                connect_pins dfi_clk $cdc/m_axis_aclk
                set half [expr {$bank < 8 ? "lo" : "hi"}]
                connect_pins $reset/rst_n_axis_${half} $cdc/m_axis_aresetn
            }
        }
    }
    current_bd_instance /emulator
}

proc create_emulator {} {
    current_bd_instance [create_bd_cell -type hier emulator]
    foreach pin {clk dfi_clk apb_clk} {create_bd_pin -dir I -type clk $pin}
    foreach pin {rstn sys_rstn} {create_bd_pin -dir I -type rst $pin}
    create_backend
    foreach pin {clk rstn dfi_clk apb_clk sys_rstn} {connect_pins $pin backend/$pin}

    create_bd_intf_pin -mode Slave -vlnv dora.org:interface:lpddr6_phy_rtl:1.0 LPDDR6_PHY
    set frontend [create_bd_cell -type module -reference emulator_ch_top emulator_ch_top_0]
    connect_interfaces LPDDR6_PHY $frontend/LPDDR6_PHY
    connect_pins clk $frontend/clk
    connect_pins rstn $frontend/rstn

    foreach sc {0 1} {
        foreach bg {0 1 2 3} {
            foreach ba {0 1 2 3} {
                set bank SUBCH${sc}_BG${bg}_BA${ba}
                set prefix subch${sc}_bg${bg}_ba${ba}
                create_row_buffer ${prefix}_row_buffer
                connect_interfaces $frontend/${bank}_BRAM_low ${prefix}_row_buffer/BRAM_PORTB
                connect_interfaces backend/${prefix}_BRAM ${prefix}_row_buffer/BRAM_PORTA
                connect_interfaces $frontend/${bank}_CTRL_AXIS backend/${prefix}_CTRL_AXIS
            }
        }
    }
    current_bd_instance /
}
