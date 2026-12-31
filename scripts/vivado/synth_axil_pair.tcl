# Standalone synthesis check for the two-instance AXI4-Lite wrapper.
# Usage (repository root):
#   vivado -mode batch -source scripts/vivado/synth_axil_pair.tcl
# Generated project/reports are under build/vivado/axil_pair_synth.

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir .. ..]]
set build_dir [file join $repo_root build vivado axil_pair_synth]

# Rebuild this isolated synthesis project from scratch on every invocation so a
# stale XPR or IP cache cannot hide a source-file change.
file delete -force $build_dir
file mkdir $build_dir

create_project -force axil_pair_synth $build_dir -part xczu2cg-sfvc784-1-e
add_files -norecurse [list \
    [file join $repo_root rtl rv64_axil_regs.sv] \
    [file join $repo_root rtl rv64_axil_pair_top.sv] \
]
add_files -fileset constrs_1 -norecurse [file join $repo_root constraints rv64_axil_pair.xdc]
set_property top rv64_axil_pair_top [current_fileset]
update_compile_order -fileset sources_1

# Synthesize only. Implementation, routing and hold signoff are separate steps;
# this run is intended to prove that the dual textual instance elaborates cleanly
# and to measure the register block's logic footprint.
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set status [get_property STATUS [get_runs synth_1]]
puts "SYNTH_STATUS=$status"
if {$status ne "synth_design Complete!"} {
    puts stderr "AXIL_PAIR_SYNTH_FAILED: $status"
    exit 1
}

# Reports are generated under build/ and intentionally not committed. The XDC
# defines a 100 MHz clock, but this standalone run does not constrain external
# I/O or perform place-and-route, so its setup/hold numbers are informational.
open_run synth_1
report_utilization -file [file join $build_dir axil_pair_utilization.rpt]
report_timing_summary -file [file join $build_dir axil_pair_timing_summary.rpt] -max_paths 3
puts "AXIL_PAIR_SYNTH_DONE"
close_project