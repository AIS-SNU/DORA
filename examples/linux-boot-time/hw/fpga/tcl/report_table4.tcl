if {$argc != 2} {
    error "Usage: report_table4.tcl <implementation directory> <results directory>"
}
lassign $argv impl_dir results_dir
set checkpoint [file join $impl_dir design_1_wrapper_postroute_physopt.dcp]
if {![file isfile $checkpoint]} {
    set checkpoint [file join $impl_dir design_1_wrapper_routed.dcp]
}
if {![file isfile $checkpoint]} {
    error "No routed checkpoint in $impl_dir. Run make bitstream for this project first."
}
open_checkpoint $checkpoint

proc table4_cells {groups} {
    set cells {}
    foreach {pattern expected} $groups {
        set matches [get_cells -quiet design_1_i/$pattern]
        if {[llength $matches] != $expected} {
            error "Expected $expected cells matching $pattern, found [llength $matches]"
        }
        lappend cells {*}$matches
    }
    return $cells
}

set scope(controller) [table4_cells {memory_controller 1}]
set scope(boom) [table4_cells {boom_0 1}]
# Match the paper's emulator scope, including the row buffers and bank handlers
set scope(emulator) [table4_cells {
    emulator/emulator_ch_top_0 1
    emulator/*_row_buffer 32
    emulator/backend/bank_tile_handler_* 16
    emulator/backend/*_ctrl_cdc 32
    emulator/backend/dfi_reset_dup_subch* 2
    emulator/backend/dfi_reset_dup_2ch_0 1
}]

set resources [dict create "CLB LUTs" LUT "CLB Registers" FF "Block RAM Tile" BRAM URAM URAM DSPs DSP]
file mkdir $results_dir
foreach block {controller emulator boom} {
    set path [file join $results_dir ${block}.rpt]
    report_utilization -cells $scope($block) -file $path
    set report [open $path r]
    while {[gets $report line] >= 0} {
        set columns [split $line |]
        set site [string trim [lindex $columns 1]]
        if {[llength $columns] != 8 || ![dict exists $resources $site]} {continue}
        set resource [dict get $resources $site]
        set percent [string trim [lindex $columns 6]]
        if {![string is double -strict $percent]} {error "Invalid utilization for $site in $path"}
        set usage($block,$resource) $percent
    }
    close $report
}

set table "| Resource | Memory controller | Emulator | BOOM |\n|---|---:|---:|---:|"
foreach resource [dict values $resources] {
    append table "\n| $resource |"
    foreach block {controller emulator boom} {
        if {![info exists usage($block,$resource)]} {error "Missing $resource in ${block}.rpt"}
        append table " $usage($block,$resource)% |"
    }
}
set path [file join $results_dir table4.md]
set output [open $path w]
puts $output "# Table IV (reproduced) — U55C FPGA resource breakdown"
puts $output "\nCheckpoint `$checkpoint`"
puts $output "\n$table"
close $output
puts "\n$table\n\nSaved $path"
