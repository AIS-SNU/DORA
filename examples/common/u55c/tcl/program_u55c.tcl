# Select a U55C by its original Vivado JTAG target index
proc select_u55c {mode bitstream serials} {
    open_hw_manager
    connect_hw_server
    set boards [dict create]
    set index 0
    puts "Available U55C boards (Vivado index, JTAG target):"
    foreach target [get_hw_targets -quiet] {
        set cable [file tail $target]
        foreach serial $serials {
            if {$cable eq $serial || $cable eq "${serial}A"} {
                dict set boards $index $target
                puts "  $index: $target"
                break
            }
        }
        incr index
    }
    if {![dict size $boards]} {
        puts "  No U55C boards found"
        if {$mode eq "list"} { return }
        error "Connect a U55C JTAG cable and check the Vivado cable drivers"
    }
    if {$mode eq "list"} { return }

    set indexes [dict keys $boards]
    while {1} {
        puts -nonewline "Select a listed U55C index (q to cancel): "
        flush stdout
        if {[gets stdin choice] < 0 || [string trim $choice] eq "q"} {
            puts "Cancelled"
            close_hw_manager
            exit 130
        }
        set choice [string trim $choice]
        if {[dict exists $boards $choice]} { break }
        puts "Invalid selection. Choose one of: [join $indexes {, }]"
    }

    set target [dict get $boards $choice]
    open_hw_target $target
    set devices [get_hw_devices -quiet -filter {PART =~ *u55c*}]
    if {[llength $devices] != 1} { error "Expected one U55C FPGA on $target, found [llength $devices]" }
    set device [lindex $devices 0]
    puts "Selected $target / $device"
    if {$mode eq "check"} {
        puts "Check passed. Nothing was programmed."
    }
    if {$mode eq "program"} {
        set_property PROGRAM.FILE $bitstream $device
        program_hw_device $device
        puts "Programmed $device with $bitstream"
    }
    close_hw_target $target
}

lassign $argv mode bitstream
if {[catch {select_u55c $mode $bitstream [lrange $argv 2 end]} message]} {
    puts stderr "ERROR: $message"
    exit 1
}
close_hw_manager
