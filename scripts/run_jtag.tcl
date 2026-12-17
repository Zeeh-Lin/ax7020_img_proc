set build [file normalize [file join [file dirname [info script]] .. build]]
set bit [file join $build vivado design_1_wrapper.bit]
set init [file join $build vitis ps7_init.tcl]
set elf [file join $build vitis ax7020_img_proc.elf]
foreach path [list $bit $init $elf] {
    if {![file isfile $path]} { error "Missing launch artifact: $path" }
}

connect
try {
    targets -set -nocase -filter {name =~ "APU*"}
    rst -system
    after 500
    fpga -file $bit
    source $init
    ps7_init
    ps7_post_config
    targets -set -nocase -filter {name =~ "ARM*#0"}
    dow $elf
    con
} finally {
    disconnect
}
