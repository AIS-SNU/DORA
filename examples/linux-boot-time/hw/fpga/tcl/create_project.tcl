if {[version -short] ne "2023.2"} {error "This block design requires Vivado 2023.2"}
set tcl_dir [file dirname [file normalize [info script]]]
set example_dir [file normalize [file join $tcl_dir ../../..]]
set common [file normalize [file join $example_dir ../common/u55c]]
set rtl_dir [file normalize [file join $example_dir ../../rtl]]
set cpu_ip Boom4CoreGPIO
set ip_dir [file normalize [file join $example_dir ../common/dora-chipyard-rtl/instances/boom-4core-gpio/ip]]
if {![file isfile [file join $ip_dir component.xml]]} {
    error "Missing $cpu_ip IP at $ip_dir. Initialize the dora-chipyard-rtl submodule."
}
set project_name [lindex $argv 0]
if {$argc != 1 || ![regexp {^linux-boot-time-u55c_[0-9]+$} $project_name]} {
    error "Expected a numbered project name such as linux-boot-time-u55c_0"
}
set project_dir [file join $example_dir build $project_name]
if {[file exists [file join $project_dir $project_name.xpr]]} {error "Project already exists in $project_dir"}
create_project $project_name $project_dir -part xcu55c-fsvh2892-2L-e
set_property board_part xilinx.com:au55c:part0:1.0 [current_project]
set_property simulator_language Mixed [current_project]
set_property xpm_libraries {XPM_CDC XPM_FIFO XPM_MEMORY} [current_project]
set_property ip_repo_paths [list $ip_dir [file join $common interfaces]] [current_project]
update_ip_catalog

source [file join $common tcl add_dora_rtl.tcl]
add_files -norecurse [glob -directory [file join $common rtl] *.v]
add_files -norecurse [file join $example_dir hw rtl rocket_interval_counter.v]
add_files -fileset constrs_1 -norecurse [file join $common constraint u55c.xdc]
update_compile_order -fileset sources_1
source -notrace [file join $tcl_dir block_design.tcl]

add_files -norecurse [make_wrapper -files [get_files design_1.bd] -top]
set_property top design_1_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1
set_property strategy Flow_PerfOptimized_high [get_runs synth_1]
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
puts "Created $project_dir/$project_name.xpr"
