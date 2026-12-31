# 双实例 AXI4-Lite 例化顶层的独立综合检查脚本。
# 用法（仓库根目录）：
#   vivado -mode batch -source scripts/vivado/synth_axil_pair.tcl
# 生成的工程和报告位于 build/vivado/axil_pair_synth。

set script_dir [file dirname [file normalize [info script]]]
set repo_root [file normalize [file join $script_dir .. ..]]
set build_dir [file join $repo_root build vivado axil_pair_synth]

# 每次运行都从零重建这个独立综合工程，避免旧的 XPR 或 IP 缓存掩盖源码变更。
file delete -force $build_dir
file mkdir $build_dir

create_project -force axil_pair_synth $build_dir -part xczu2cg-sfvc784-1-e
add_files -norecurse [list \
    [file join $repo_root rtl axil rv64_axil_regs.sv] \
    [file join $repo_root rtl axil rv64_axil_pair_top.sv] \
]
add_files -fileset constrs_1 -norecurse [file join $repo_root constraints rv64_axil_pair.xdc]
set_property top rv64_axil_pair_top [current_fileset]
update_compile_order -fileset sources_1

# 只做综合。实现、布线和 hold 签核是独立步骤；本脚本用于确认文本例化的双实例
# 能干净地展开，并测量寄存器模块的逻辑占用。
launch_runs synth_1 -jobs 8
wait_on_run synth_1
set status [get_property STATUS [get_runs synth_1]]
puts "SYNTH_STATUS=$status"
if {$status ne "synth_design Complete!"} {
    puts stderr "AXIL_PAIR_SYNTH_FAILED: $status"
    exit 1
}

# 报告生成在 build/ 下，刻意不提交。XDC 定义了 100MHz 时钟，但该独立运行没有
# 约束外部 I/O，也没有做布局布线，因此其中的 setup/hold 仅作参考。
open_run synth_1
report_utilization -file [file join $build_dir axil_pair_utilization.rpt]
report_timing_summary -file [file join $build_dir axil_pair_timing_summary.rpt] -max_paths 3
puts "AXIL_PAIR_SYNTH_DONE"
close_project