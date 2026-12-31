# Implementation and post-route timing run for the PS + AXI4-Lite main project.
# Usage (repository root):
#   vivado -mode batch -source scripts/vivado/impl_riscv_2cg.tcl
# Reports are written to build/vivado/riscv_2cg/timing_reports.

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir .. ..]]
set project_file [file join $repo_root build vivado riscv_2cg riscv_2cg.xpr]
set report_dir   [file join $repo_root build vivado riscv_2cg timing_reports]

if {![file exists $project_file]} {
    puts stderr "IMPLEMENTATION_ERROR: project not found: $project_file"
    exit 1
}
file mkdir $report_dir

# Open the generated project. This script intentionally does not rebuild sources;
# script run is a post-synthesis implementation/timing step for the project that
# create_project.tcl produced.
open_project $project_file
set impl_run [get_runs impl_1]
set impl_status [get_property STATUS $impl_run]
puts "IMPL_STATUS_BEFORE=$impl_status"

# Run synthesis (if not already done), opt/place/route, and stop before bitstream.
# "route_design" is the correct Vivado 2020.2 step name; a bare "route" is rejected.
# This is sufficient for static timing with fully routed nets.
if {![string match "*Complete!*" $impl_status]} {
    launch_runs impl_1 -to_step route_design -jobs 8
    wait_on_run impl_1
}

set impl_status [get_property STATUS [get_runs impl_1]]
puts "IMPL_STATUS_AFTER=$impl_status"
if {![string match "*Complete!*" $impl_status]} {
    puts stderr "IMPLEMENTATION_ERROR: $impl_status"
    exit 1
}

# Open the routed checkpoint and produce human-readable timing evidence. The main
# report includes setup/hold/pulse-width slack and check_timing coverage; separate
# path reports make the worst setup/hold endpoints easy to inspect.
open_run impl_1
report_timing_summary -file [file join $report_dir timing_summary.rpt] -max_paths 5
report_timing -delay_type max -max_paths 10 -file [file join $report_dir setup_paths.rpt]
report_timing -delay_type min -max_paths 10 -file [file join $report_dir hold_paths.rpt]
report_utilization -file [file join $report_dir utilization.rpt]
report_clock_interaction -file [file join $report_dir clock_interaction.rpt]
puts "TIMING_REPORT_DONE"

close_project
