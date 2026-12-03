# Write a bitstream from the active build's completed route
set project_dir [file normalize [lindex $argv 0]]
set name [file tail $project_dir]
set xpr [file join $project_dir ${name}.xpr]
open_project -read_only $xpr

set impl_dir [get_property DIRECTORY [get_runs impl_1]]
set top [get_property TOP [current_fileset]]
set routed [file join $impl_dir ${top}_routed.dcp]
set bit [file join $project_dir ${top}_routed.bit]
set tmp [file join $project_dir ${top}_routed_[pid].bit]

proc completed_route {dcp} {
  set dir [file dirname $dcp]
  if {![file exists [file join $dir .route_design.end.rst]] || [catch {file stat $dcp s}] || !$s(size)} { return {} }
  set synth [get_runs synth_1]
  if {[get_property STATUS $synth] ne "synth_design Complete!" || [get_property NEEDS_REFRESH $synth] || [get_property NEEDS_REFRESH [get_runs impl_1]]} { return {} }
  foreach start [list [file join $dir .vivado.begin.rst] [file join [get_property DIRECTORY $synth] .vivado.end.rst]] {
    if {[file exists $start] && [file mtime $start] > $s(mtime)} { return {} }
  }
  return [list $s(dev) $s(ino) $s(size) $s(mtime) $s(ctime)]
}

set previous {}
set last_active [clock seconds]
set reopened 0
while {1} {
  set synth_status [get_property STATUS [get_runs synth_1]]
  set impl_status [get_property STATUS [get_runs impl_1]]
  set status [list $synth_status $impl_status]
  if {$status ne $previous} {
    puts "Synthesis: $synth_status   Implementation: $impl_status"
    set previous $status
  }
  set route_id [completed_route $routed]
  if {$route_id ne {}} { break }
  set active {running|queued|scheduled|launching|starting}
  if {[regexp -nocase $active $synth_status] || [regexp -nocase $active $impl_status]} {
    set last_active [clock seconds]
    set reopened 0
  } elseif {[regexp -nocase {error|failed|cancel} $status] || [clock seconds] - $last_active >= 60} {
    # Reload runs launched by the other Vivado session during the synthesis handoff
    if {!$reopened} {
      close_project
      open_project -read_only $xpr
      set reopened 1
      continue
    }
    if {[llength [get_runs -quiet -filter {STATUS =~ "*Running*" || STATUS =~ "*Queued*"}]]} {
      set last_active [clock seconds]
      set reopened 0
      after 2000
      continue
    }
    error "No current, completed route for $name. To start a new build through routing, run: make bitstream $name BITSTREAM_MODE=loose"
  }
  after 2000
}
close_project

# Keep the original build running until bitstream generation succeeds
set failed [catch {
  open_checkpoint $routed
  write_bitstream -force $tmp
  close_project
  open_project $xpr
  if {[completed_route $routed] ne $route_id} { error "The selected route changed during bitstream generation. Retry for the current build." }
  file rename -force -- $tmp $bit
} message options]
if {$failed} {
  file delete -force -- $tmp
  return -options $options $message
}
puts "Routed bitstream: $bit"
puts "Routed timing report: [file join $impl_dir ${top}_timing_summary_routed.rpt]"

# Cancel only optional post-route work belonging to this implementation
set impl [get_runs impl_1]
set postroute {^Running (phys_opt_design \(Post-Route\)|route_design)}
if {[get_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED $impl] && [regexp -nocase $postroute [get_property STATUS $impl]] && ![file exists [file join $impl_dir .write_bitstream.begin.rst]]} {
  puts "Stopping post-route physical optimization for $name"
  if {[catch {terminate_runs $impl} message] && [regexp -nocase $postroute [get_property STATUS $impl]]} {
    error "Routed bitstream is available, but Vivado could not stop post-route optimization: $message"
  }
}
close_project
