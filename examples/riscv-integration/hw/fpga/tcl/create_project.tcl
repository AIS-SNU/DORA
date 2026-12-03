# Create and validate the U55C project for the selected Chipyard CPU
if {[version -short] ne "2023.2"} {
    error "This block design requires Vivado 2023.2"
}
set tcl_dir [file dirname [file normalize [info script]]]
set fpga_dir [file dirname $tcl_dir]
set hw_dir [file dirname $fpga_dir]
set example_dir [file dirname $hw_dir]
set rtl_dir [file normalize [file join $example_dir ../../rtl]]
set project_name [lindex $argv 0]
if {$argc != 1 || ![regexp {^(rocket-1core-linux|boom-4core-linux)-u55c_[0-9]+$} $project_name -> cpu_instance]} {
    error "Expected a numbered project name such as rocket-1core-linux-u55c_0 or boom-4core-linux-u55c_0"
}
switch -- $cpu_instance {
    rocket-1core-linux {set cpu_ip Rocket1Core}
    boom-4core-linux   {set cpu_ip Boom4Core}
}
set cpu_name [lindex [split $cpu_instance -] 0]
set ip_dir [file normalize [file join $example_dir ../common/dora-chipyard-rtl/instances $cpu_instance ip]]
set project_dir [file join $example_dir build $project_name]
if {[file exists [file join $project_dir $project_name.xpr]]} {
    error "Project already exists in $project_dir"
}
if {![file isfile [file join $ip_dir component.xml]]} {
    error "Missing $cpu_instance IP at $ip_dir. Initialize the dora-chipyard-rtl submodule."
}

create_project $project_name $project_dir -part xcu55c-fsvh2892-2L-e
set_property board_part xilinx.com:au55c:part0:1.0 [current_project]
set_property simulator_language Mixed [current_project]
set_property xpm_libraries {XPM_CDC XPM_FIFO XPM_MEMORY} [current_project]
set_property ip_repo_paths [list $ip_dir [file join $fpga_dir interfaces]] [current_project]
update_ip_catalog

source [file join $example_dir ../common/u55c/tcl/add_dora_rtl.tcl]
add_files -norecurse [glob [file join $fpga_dir rtl *.v]]
add_files -fileset constrs_1 -norecurse [file join $fpga_dir constraint u55c.xdc]
update_compile_order -fileset sources_1

source -notrace [file join $tcl_dir block_design.tcl]
set wrapper [make_wrapper -files [get_files design_1.bd] -top]
add_files -norecurse $wrapper
set_property top design_1_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1

set_property strategy Flow_PerfOptimized_high [get_runs synth_1]
set_property strategy Performance_ExplorePostRoutePhysOpt [get_runs impl_1]
puts "Created $project_dir/$project_name.xpr"
