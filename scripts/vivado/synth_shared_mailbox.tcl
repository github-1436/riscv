# 共享 mailbox 显式参数化例化顶层的独立综合检查脚本。
# 用法（仓库根目录）：
#   vivado -mode batch -source scripts/vivado/synth_shared_mailbox.tcl
# 报告位于 build/vivado/shared_mailbox_synth。

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir .. ..]]
set build_dir  [file join $repo_root build vivado shared_mailbox_synth]

# 每次从零重建，避免旧的 XPR 缓存掩盖 RTL 或约束变化。
file delete -force $build_dir
file mkdir $build_dir

create_project -force shared_mailbox_synth $build_dir -part xczu2cg-sfvc784-1-e
add_files -norecurse [list \
    [file join $repo_root rtl memory rv64_shared_mailbox.sv] \
    [file join $repo_root rtl memory rv64_shared_mailbox_inst_top.sv] \
]
add_files -fileset constrs_1 -norecurse [file join $repo_root constraints rv64_shared_mailbox.xdc]
set_property top rv64_shared_mailbox_inst_top [current_fileset]
update_compile_order -fileset sources_1

launch_runs synth_1 -jobs 8
wait_on_run synth_1
set status [get_property STATUS [get_runs synth_1]]
puts "SYNTH_STATUS=$status"
if {$status ne "synth_design Complete!"} {
    puts stderr "SHARED_MAILBOX_SYNTH_FAILED: $status"
    exit 1
}

# 该独立综合没有外部 I/O 延迟约束，setup/hold 只用于确认模块内部路径可满足 100MHz。
open_run synth_1
report_utilization -file [file join $build_dir shared_mailbox_utilization.rpt]
report_timing_summary -file [file join $build_dir shared_mailbox_timing_summary.rpt] -max_paths 3
puts "SHARED_MAILBOX_SYNTH_DONE"
close_project
