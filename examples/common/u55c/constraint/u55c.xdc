set_property PACKAGE_PIN AR14                     [get_ports "pcie_refclk_clk_n"]
set_property PACKAGE_PIN AR15                     [get_ports "pcie_refclk_clk_p"]
create_clock -period 10.000 -name PCIEREFCLK0     [get_ports "pcie_refclk_clk_p"]

# UART is present in the RISC-V example
set_property -quiet PACKAGE_PIN BK41     [get_ports -quiet uart_rxd]
set_property -quiet IOSTANDARD  LVCMOS18 [get_ports -quiet uart_rxd]
set_property -quiet PACKAGE_PIN BJ41     [get_ports -quiet uart_txd]
set_property -quiet IOSTANDARD  LVCMOS18 [get_ports -quiet uart_txd]

set_property PACKAGE_PIN BF41                     [get_ports "sys_rstn"]
set_property IOSTANDARD  LVCMOS18                 [get_ports "sys_rstn"]

set_property PACKAGE_PIN BL10                     [get_ports "sysclk2_clk_n"]
set_property IOSTANDARD  LVDS                     [get_ports "sysclk2_clk_n"]
set_property PACKAGE_PIN BK10                     [get_ports "sysclk2_clk_p"]
set_property IOSTANDARD  LVDS                     [get_ports "sysclk2_clk_p"]
create_clock -period 10.000 -name SYSCLK2         [get_ports "sysclk2_clk_p"]

set_property PACKAGE_PIN BK44                     [get_ports "sysclk3_clk_n"]
set_property IOSTANDARD  LVDS                     [get_ports "sysclk3_clk_n"]
set_property PACKAGE_PIN BK43                     [get_ports "sysclk3_clk_p"]
set_property IOSTANDARD  LVDS                     [get_ports "sysclk3_clk_p"]
create_clock -period 10.000 -name SYSCLK3         [get_ports "sysclk3_clk_p"]

set_property CLOCK_BUFFER_TYPE BUFG [get_nets -quiet -of_objects [get_pins -quiet design_1_i/emulator/backend/HBM_reset_0/dfi_rst_n]]

set_false_path \
  -from [get_cells -quiet design_1_i/emulator/backend/HBM_reset_0/inst/apb_rst_n_reg] \
  -to   [get_pins  -quiet design_1_i/emulator/backend/HBM_reset_0/inst/dfi_rst_meta_reg/D]

set_property PACKAGE_PIN BE45                     [get_ports "HBM_CATTRIP"]
set_property IOSTANDARD  LVCMOS18                 [get_ports "HBM_CATTRIP"]
set_property PULLDOWN TRUE                        [get_ports "HBM_CATTRIP"]

create_pblock -quiet pblock_hbm_dfi
resize_pblock -quiet pblock_hbm_dfi -add SLR0
add_cells_to_pblock -quiet pblock_hbm_dfi [get_cells -quiet { \
  design_1_i/emulator/backend/bank_tile_handler_subch*_ch* \
  design_1_i/emulator/backend/subch*_bg*_ba*_ctrl_cdc \
  design_1_i/emulator/subch*_bg*_ba*_row_buffer \
}]

create_pblock -quiet pblock_mem_backend_slr0
resize_pblock -quiet pblock_mem_backend_slr0 -add SLR0
add_cells_to_pblock -quiet pblock_mem_backend_slr0 [get_cells -quiet { \
  design_1_i/memory_controller/mem_ctrl_ch_top_wrapper_0 \
}]

create_pblock -quiet pblock_axi_translator_slr1
resize_pblock -quiet pblock_axi_translator_slr1 -add SLR1
add_cells_to_pblock -quiet pblock_axi_translator_slr1 [get_cells -quiet { \
  design_1_i/memory_controller/axi_cpu_64B_0 \
}]
