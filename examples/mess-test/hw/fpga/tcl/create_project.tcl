# Create and validate the U55C MESS project
if {[version -short] ne "2023.2"} {
    error "This block design requires Vivado 2023.2"
}
set tcl_dir [file dirname [file normalize [info script]]]
set fpga_dir [file dirname $tcl_dir]
set hw_dir [file dirname $fpga_dir]
set example_dir [file dirname $hw_dir]
set rtl_dir [file normalize [file join $example_dir ../../rtl]]
set board_dir [file normalize [file join $example_dir ../common/u55c]]
set project_name [lindex $argv 0]
if {$argc != 1 || ![regexp {^mess-u55c_[0-9]+$} $project_name]} {
    error "Expected a numbered project name such as mess-u55c_0"
}
set project_dir [file join $example_dir build $project_name]

create_project $project_name $project_dir -part xcu55c-fsvh2892-2L-e
set_property board_part xilinx.com:au55c:part0:1.0 [current_project]
set_property simulator_language Mixed [current_project]
set_property xpm_libraries {XPM_CDC XPM_FIFO XPM_MEMORY} [current_project]
set_property ip_repo_paths [list [file join $board_dir interfaces] [file join $fpga_dir interfaces]] [current_project]
update_ip_catalog

source [file join $board_dir tcl add_dora_rtl.tcl]
add_files -norecurse [glob [file join $board_dir rtl *.v]]
foreach name {
    mess_ch_32B_if.sv mess_axi_ctrl.v
    mess_ch_runner.sv mess_ch_runner_adapter.sv mess_ch_runner_wrapper.v
    mem_ctrl_ch_32B.sv mem_ctrl_ch_32B_adapter.sv mem_ctrl_ch_32B_wrapper.v
} {
    add_files -norecurse [file join $hw_dir rtl $name]
}
add_files -fileset constrs_1 -norecurse [file join $board_dir constraint u55c.xdc]
add_files -fileset constrs_1 -norecurse [file join $fpga_dir constraint mess.xdc]
set_property PROCESSING_ORDER LATE [get_files mess.xdc]
update_compile_order -fileset sources_1

source -notrace [file join $tcl_dir block_design.tcl]
set wrapper [make_wrapper -files [get_files design_1.bd] -top]
add_files -norecurse $wrapper
set_property top design_1_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1

set_property strategy Flow_PerfOptimized_high [get_runs synth_1]
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
puts "Created $project_dir/$project_name.xpr"
