set rtl_sources {}
set include_dirs {}
foreach filelist {memory_controller/memory_controller.f emulator/frontend/frontend.f emulator/backend/backend.f} {
    set f [open [file join $rtl_dir $filelist] r]
    set entries [split [read $f] "\n"]
    close $f
    foreach entry $entries {
        set entry [string trim $entry]
        if {$entry eq "" || [string match "#*" $entry]} {continue}
        if {[string match "+incdir+*" $entry]} {
            lappend include_dirs [file join $rtl_dir [string range $entry 8 end]]
        } else {
            set path [file join $rtl_dir $entry]
            if {$path ni $rtl_sources} {lappend rtl_sources $path}
        }
    }
}
set include_dirs [lsort -unique $include_dirs]
set_property include_dirs $include_dirs [get_filesets sources_1]
foreach dir $include_dirs {
    add_files -norecurse [glob -directory $dir *.vh]
}
add_files -norecurse $rtl_sources
