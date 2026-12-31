# PS + AXI4-Lite + shared mailbox 主工程的 bitstream/XSA 生成脚本。
# 先运行 impl_riscv_2cg.tcl 完成实现/布线，或直接运行本脚本（它会继续到 write_bitstream）。
# 用法（仓库根目录）：
#   vivado -mode batch -source scripts/vivado/bitstream_riscv_2cg.tcl

set script_dir [file dirname [file normalize [info script]]]
set repo_root  [file normalize [file join $script_dir .. ..]]
set project_name riscv_2cg
set project_dir [file join $repo_root build vivado $project_name]
set project_file [file join $project_dir ${project_name}.xpr]
set xsa_file [file join $project_dir ${project_name}.xsa]

if {![file exists $project_file]} {
    puts stderr "BITSTREAM_ERROR: project not found: $project_file"
    exit 1
}

open_project $project_file
set impl_run [get_runs impl_1]
set impl_status [get_property STATUS $impl_run]
puts "IMPL_STATUS_BEFORE=$impl_status"

set bit_candidates [glob -nocomplain \
    [file join $project_dir "${project_name}.runs" impl_1 "*.bit"]]
if {[llength $bit_candidates] == 0} {
    launch_runs impl_1 -to_step write_bitstream -jobs 8
    wait_on_run impl_1
    set bit_candidates [glob -nocomplain \
        [file join $project_dir "${project_name}.runs" impl_1 "*.bit"]]
}

set impl_status [get_property STATUS [get_runs impl_1]]
puts "IMPL_STATUS_AFTER=$impl_status"

open_run impl_1

if {[llength $bit_candidates] == 0} {
    puts stderr "BITSTREAM_ERROR: no .bit file found"
    exit 1
}
foreach bit_file $bit_candidates {
    puts "BIT_FILE=$bit_file"
}

write_hw_platform -fixed -include_bit -force -file $xsa_file
if {![file exists $xsa_file]} {
    puts stderr "BITSTREAM_ERROR: XSA not created: $xsa_file"
    exit 1
}
puts "XSA_FILE=$xsa_file"
puts "BITSTREAM_READY"

close_project
