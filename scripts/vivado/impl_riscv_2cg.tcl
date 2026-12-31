# PS + AXI4-Lite + 共享 mailbox 主工程的实现与后布线时序验证脚本。
# 用法（仓库根目录）：
#   vivado -mode batch -source scripts/vivado/impl_riscv_2cg.tcl
# 报告写入 build/vivado/riscv_2cg/timing_reports。

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir .. ..]]
set project_file [file join $repo_root build vivado riscv_2cg riscv_2cg.xpr]
set report_dir   [file join $repo_root build vivado riscv_2cg timing_reports]

if {![file exists $project_file]} {
    puts stderr "IMPLEMENTATION_ERROR: project not found: $project_file"
    exit 1
}
file mkdir $report_dir

# 打开已生成的工程。本脚本刻意不重建源码；它是在 create_project.tcl 生成的工程上
# 执行综合、实现和时序检查的后续步骤。
open_project $project_file
set impl_run [get_runs impl_1]
set impl_status [get_property STATUS $impl_run]
puts "IMPL_STATUS_BEFORE=$impl_status"

# 运行综合（如果尚未完成）、opt/place/route，并在 bitstream 之前停止。
# Vivado 2020.2 的正确 step 名是 route_design，而不是简写的 route。
# 完成布线后即可进行完整静态时序分析。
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

# 打开展示布线检查点并生成可读的时序报告。主报告包含 setup/hold/脉宽裕量以及
# check_timing 覆盖情况；单独的最差路径报告便于检查最差 setup/hold 端点。
open_run impl_1
report_timing_summary -file [file join $report_dir timing_summary.rpt] -max_paths 5
report_timing -delay_type max -max_paths 10 -file [file join $report_dir setup_paths.rpt]
report_timing -delay_type min -max_paths 10 -file [file join $report_dir hold_paths.rpt]
report_utilization -file [file join $report_dir utilization.rpt]
report_clock_interaction -file [file join $report_dir clock_interaction.rpt]
puts "TIMING_REPORT_DONE"

close_project
