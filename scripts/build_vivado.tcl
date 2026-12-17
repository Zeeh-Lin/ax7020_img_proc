set jobs 8
if {[info exists env(VIVADO_JOBS)]} {
    set jobs $env(VIVADO_JOBS)
    if {![string is integer -strict $jobs] || $jobs < 1} {error "Invalid VIVADO_JOBS"}
}
set repo_root [file normalize [file join [file dirname [info script]] ..]]
set out [file join $repo_root build vivado]
set report_dir [file join $out reports]
file mkdir $report_dir
cd $out
create_project -force ax7020_img_proc [file join $out ax7020_img_proc] -part xc7z020clg400-2
set_property ip_repo_paths [list [file join $repo_root ip]] [current_project]
update_ip_catalog
add_files -fileset sources_1 -norecurse [glob -directory [file join $repo_root rtl third_party] *.v]
add_files -fileset sources_1 -norecurse [list [file join $repo_root rtl img_proc_top.v]]
update_compile_order -fileset sources_1
add_files -fileset constrs_1 -norecurse [list [file join $repo_root constr ax7020_img_proc.xdc]]

create_bd_design design_1
create_bd_cell -type ip -vlnv xilinx.com:ip:processing_system7:5.5 processing_system7_0
source [file join $repo_root scripts ps_config.tcl]
set_ps_config processing_system7_0
source [file join $repo_root scripts pl_config.tcl]
regenerate_bd_layout
validate_bd_design
save_bd_design
add_files -norecurse [make_wrapper -files [get_files design_1.bd] -top]
set_property top design_1_wrapper [get_filesets sources_1]
update_compile_order -fileset sources_1
if {$argv eq "validate"} {
    exit 0
}

launch_runs impl_1 -to_step write_bitstream -jobs $jobs
wait_on_run impl_1
set run [get_runs impl_1]
set status [get_property STATUS $run]
if {[get_property PROGRESS $run] ne "100%" || ![string match "*Complete!*" $status]} {
    error "Implementation failed ($status)"
}
open_run impl_1
report_timing_summary -file [file join $report_dir timing_summary.rpt]
report_utilization -file [file join $report_dir utilization.rpt]
# Require measured setup and hold slack before exporting hardware.
foreach {metric mode} {WNS -setup WHS -hold} {
    set path [get_timing_paths -max_paths 1 $mode]
    if {![llength $path]} {
        error "No timing path for $metric"
    }
    set slack [get_property SLACK $path]
    if {![string is double -strict $slack] || $slack < 0.0} {
        error "Timing failed: $metric = $slack ns"
    }
}

set summary_file [open [file join $report_dir timing_summary.rpt] r]
set summary [read $summary_file]
close $summary_file
if {![regexp {checking generated_clocks\s+\(([0-9]+)\)} $summary -> invalid_clocks]} {
    error "Missing generated clock check in timing_summary.rpt"
}
if {$invalid_clocks != 0} {
    error "Invalid generated clocks: $invalid_clocks (see timing_summary.rpt)"
}

file copy -force [file join [get_property DIRECTORY $run] design_1_wrapper.bit] [file join $out design_1_wrapper.bit]
write_hw_platform -fixed -include_bit -force -file [file join $out design_1_wrapper.xsa]
