#*****************************************************************************************
# generate_bitstream.tcl: Tcl script for generating bitstream from an existing project
#
# Usage: vivado -mode batch -source generate_bitstream.tcl -tclargs <project_dir> ?num_jobs? ?tight|loose?
#*****************************************************************************************

if { $argc < 1 } {
  puts "ERROR: This script requires at least one argument: the project directory path."
  puts "Usage: vivado -mode batch -source generate_bitstream.tcl -tclargs <project_dir> ?num_jobs? ?tight|loose?"
  exit 1
}

set project_dir [file normalize [lindex $argv 0]]

# Number of parallel jobs for synthesis and implementation.
set num_jobs 32
if { $argc >= 2 } {
  set num_jobs [lindex $argv 1]
  if { ![string is integer -strict $num_jobs] || $num_jobs < 1 } {
    puts "ERROR: num_jobs must be a positive integer, got '$num_jobs'"
    exit 1
  }
}
puts "INFO: Vivado parallel jobs: $num_jobs"

# tight: run every implementation step selected by the project's strategy.
# loose: stop after route_design and write a bitstream from the routed DCP.
set impl_mode "tight"
if { $argc >= 3 } {
  set impl_mode [string tolower [lindex $argv 2]]
}
if { $impl_mode ne "tight" && $impl_mode ne "loose" } {
  puts "ERROR: implementation mode must be 'tight' or 'loose', got '$impl_mode'"
  exit 1
}
puts "INFO: Implementation mode: $impl_mode"

proc print_timing_summary { impl_dir {prefer_postroute_physopt 0} } {
  set timing_rpt "$impl_dir/design_1_wrapper_timing_summary_routed.rpt"
  set postroute_physopt_rpt "$impl_dir/design_1_wrapper_timing_summary_postroute_physopted.rpt"
  if { $prefer_postroute_physopt && [file exists $postroute_physopt_rpt] } {
    set timing_rpt $postroute_physopt_rpt
  }
  if { [file exists $timing_rpt] } {
    puts "\n========== TIMING SUMMARY =========="
    puts "Report: $timing_rpt"
    set fp [open $timing_rpt r]
    set rpt_content [read $fp]
    close $fp
    # Print the timing summary section. Vivado prefixes section headings and
    # their underline with '|', so delimit on the complete headings.
    if { [regexp {(?s)\| Design Timing Summary(.*?)\| Clock Summary} $rpt_content -> timing_section] } {
      puts "Design Timing Summary:"
      puts $timing_section
    } else {
      puts "WARNING: Could not parse Design Timing Summary from $timing_rpt"
    }
    # Print all CRITICAL WARNINGs from Vivado log
    puts "\n========== CRITICAL WARNINGS =========="
    set log_files [glob -nocomplain -directory $impl_dir *.log]
    foreach log_file $log_files {
      set lfp [open $log_file r]
      foreach line [split [read $lfp] "\n"] {
        if { [string match "*CRITICAL WARNING*" $line] } {
          puts $line
        }
      }
      close $lfp
    }
    puts "======================================\n"
  } else {
    puts "WARNING: Timing summary report not found at $timing_rpt"
  }
}

# Open the project matching the selected directory
set xpr_file [file join $project_dir [file tail $project_dir].xpr]
if { ![file isfile $xpr_file] } {
  puts "ERROR: Project file does not exist: $xpr_file"
  exit 1
}
puts "INFO: Opening project $xpr_file"

# Open the project
open_project $xpr_file

set impl_run [get_runs impl_1]
set synth_run [get_runs synth_1]
set synth_stale [get_property NEEDS_REFRESH $synth_run]
set impl_stale [get_property NEEDS_REFRESH $impl_run]
set impl_dir [get_property DIRECTORY $impl_run]
set routed_dcp "$impl_dir/design_1_wrapper_routed.dcp"
set bit_file "$impl_dir/design_1_wrapper.bit"

proc write_from_routed_checkpoint { routed_dcp bit_file } {
  puts "INFO: Writing bitstream directly from routed checkpoint..."
  open_checkpoint $routed_dcp
  write_bitstream -force $bit_file
  close_design
}

# A loose build can reuse the latest completed route
if { $impl_mode eq "loose" && !$synth_stale && !$impl_stale && [file exists $routed_dcp] } {
  puts "INFO: Found routed checkpoint $routed_dcp"
  write_from_routed_checkpoint $routed_dcp $bit_file
  puts "INFO: Bitstream generation complete!"
  print_timing_summary $impl_dir
  close_project
  exit 0
}

# Run synthesis if not already up-to-date
if { $synth_stale || [get_property STATUS $synth_run] ne "synth_design Complete!" } {
  puts "INFO: Running synthesis..."
  # Vivado can retain the old module-reference checkpoint and cache ID after RTL edits
  if { $synth_stale } {
    foreach ip {design_1_mess_runner_0_0 design_1_mess_axi_ctrl_0_0 design_1_mess_ch_runner_0_0 design_1_mem_ctrl_ch_32B_0_0} {
      set module_run [get_runs -quiet ${ip}_synth_1]
      if { $module_run ne "" } {
        config_ip_cache -disable_for_ip [get_ips $ip]
        reset_run $module_run
      }
    }
  }
  reset_run synth_1
  launch_runs synth_1 -jobs $num_jobs
  wait_on_run synth_1
}

set synth_status [get_property STATUS $synth_run]
if { $synth_status ne "synth_design Complete!" } {
  puts "ERROR: Synthesis failed with status: $synth_status"
  exit 1
}
puts "INFO: Synthesis complete."

# Loose mode deliberately skips the strategy's post-route physical
# optimization. Do not use the run status as the completion test here: a
# strategy with a post-route step can report that step as "Not started" even
# though route_design completed and produced a valid routed checkpoint.
if { $impl_mode eq "loose" } {
  puts "INFO: Running loose implementation through route_design..."
  reset_run impl_1
  launch_runs impl_1 -to_step route_design -jobs $num_jobs
  wait_on_run impl_1

  if { ![file exists $routed_dcp] } {
    set impl_status [get_property STATUS $impl_run]
    puts "ERROR: Loose implementation did not produce $routed_dcp"
    puts "ERROR: Implementation status: $impl_status"
    exit 1
  }

  puts "INFO: Routing complete. Skipping post-route physical optimization."
  write_from_routed_checkpoint $routed_dcp $bit_file
  puts "INFO: Loose bitstream generation complete!"
  print_timing_summary $impl_dir
  close_project
  exit 0
}

# Run implementation through bitstream in a single launch. Using
# -to_step write_bitstream runs every step the impl strategy defines - including
# post-route phys_opt for strategies like Performance_ExplorePostRoutePhysOpt -
# and then writes the bitstream. (The previous two-phase flow stopped at
# route_design and required status "route_design Complete!", which a
# post-route-phys_opt strategy never reports - it shows "Not started
# phys_opt_design (Post-Route)" after routing - so the run falsely reported
# failure even though routing had completed.)
set impl_status [get_property STATUS $impl_run]
if { $synth_stale || $impl_stale || ($impl_status ne "write_bitstream Complete!" && $impl_status ne "write_bitstream Complete, Failed Timing!") } {
  puts "INFO: Running implementation + bitstream..."
  reset_run impl_1
  launch_runs impl_1 -to_step write_bitstream -jobs $num_jobs
  wait_on_run impl_1
}

set impl_status [get_property STATUS $impl_run]
if { $impl_status ne "write_bitstream Complete!" && $impl_status ne "write_bitstream Complete, Failed Timing!" } {
  puts "ERROR: Implementation/bitstream failed with status: $impl_status"
  exit 1
}
if { $impl_status eq "write_bitstream Complete, Failed Timing!" } {
  puts "WARNING: Timing constraints not met, but bitstream generated."
}

puts "INFO: Bitstream generation complete!"

# A tight run may improve timing in the strategy's post-route phys_opt step;
# report that final checkpoint rather than the earlier route_design checkpoint.
print_timing_summary $impl_dir 1

close_project
