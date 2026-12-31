# 为 8X-2CG 双 RV64 开发板创建 Vivado 2020.2 工程。
# 用法（在仓库根目录）：vivado -mode batch -source scripts/vivado/create_project.tcl
#
# 生成的工程：build/vivado/riscv_2cg/riscv_2cg.xpr
# 生成的 IP 仓库：build/vivado/ip_repo
#
# 本工程当前的 V1 硬件：
#   - XCZU2CG-1SFVC784E，C 套餐：2GB 64 位 DDR4，QSPI + eMMC
#   - PS Cortex-A53 运行 Linux，M_AXI_GP0 使能
#   - AXI Interconnect -> 两个 AXI4-Lite 控制窗口：0xA000_0000 / 0xA000_1000
#   - AXI Interconnect -> 共享 mailbox AXI4-Lite 窗口：0xA000_2000
# RV64 软核本体尚未接入；两个 AXI4-Lite 寄存器块先作为控制窗口占位，
# 共享 mailbox 当前只实现 PS 侧 AXI4-Lite 内存窗口，RV64 访问端口后续加入。

set script_dir  [file dirname [file normalize [info script]]]
set repo_root   [file normalize [file join $script_dir .. ..]]
set build_root  [file join $repo_root build vivado]
set project_name riscv_2cg
set project_dir [file join $build_root $project_name]
set ip_repo     [file join $build_root ip_repo]
set preset_file [file join $script_dir milianke8x2cg_zynq_cfg.tcl]
set rtl_file    [file join $repo_root rtl axil rv64_axil_regs.sv]
set mailbox_rtl_file [file join $repo_root rtl memory rv64_shared_mailbox.sv]
set part        xczu2cg-sfvc784-1-e

proc fail {message} {
    puts stderr "PROJECT_GENERATION_ERROR: $message"
    exit 1
}

if {![file exists $rtl_file]} { fail "missing RTL file $rtl_file" }
if {![file exists $mailbox_rtl_file]} { fail "missing mailbox RTL file $mailbox_rtl_file" }
if {![file exists $preset_file]} { fail "missing Milianke PS preset $preset_file" }

# 只清理 build/vivado 下由本脚本生成的产物，不修改任何源码、约束或厂商预设，
# 因此修改 RTL 后可以重复运行本脚本。
file delete -force $project_dir
file delete -force $ip_repo
file delete -force [file join $build_root _ip_pkg_rv64_axil_regs]
file delete -force [file join $build_root _ip_pkg_rv64_shared_mailbox]
file mkdir $build_root
file mkdir $ip_repo

# ---------------------------------------------------------------------------
# 1. 把 AXI4-Lite 控制寄存器块和共享 mailbox 分别封装为 Vivado 自定义 IP。
#    封装会把普通 SV 端口名识别成 IP-XACT AXI4-Lite 接口（s_axi）和 4KB 地址块；
#    没有这一步，IP Integrator 无法把该模块加入 PS 地址映射。
# ---------------------------------------------------------------------------
set ip_specs [list \
    [list rv64_axil_regs $rtl_file \
        {RV64 AXI4-Lite Control Registers} \
        {AXI4-Lite control, status and interrupt registers for one RV64 soft core; current RTL contains transitional per-core MAILBOX.}] \
    [list rv64_shared_mailbox $mailbox_rtl_file \
        {RV64 Shared Mailbox (PS AXI4-Lite)} \
        {4KB AXI4-Lite shared mailbox memory for four-CPU communication; PS-side window.}] \
]

foreach ip_spec $ip_specs {
    lassign $ip_spec ip_top ip_src ip_display_name ip_description
    set ip_pkg_name "_ip_pkg_${ip_top}"
    set ip_pkg_dir  [file join $build_root $ip_pkg_name]
    set ip_out_dir  [file join $ip_repo $ip_top]
    file delete -force $ip_pkg_dir
    file delete -force $ip_out_dir
    create_project -force $ip_pkg_name $ip_pkg_dir -part $part
    add_files -norecurse $ip_src
    set_property top $ip_top [current_fileset]
    update_compile_order -fileset sources_1
    ipx::package_project -root_dir $ip_out_dir -vendor user -library user -taxonomy /UserIP -force -import_files
    set core [ipx::current_core]
    set_property display_name $ip_display_name $core
    set_property description $ip_description $core
    ipx::create_xgui_files $core
    ipx::update_checksums $core
    ipx::save_core $core
    close_project
}

# ---------------------------------------------------------------------------
# 2. 创建主工程并加载刚生成的自定义 IP 仓库
# ---------------------------------------------------------------------------
create_project -force $project_name $project_dir -part $part
set_property ip_repo_paths [list \
    [file join $ip_repo rv64_axil_regs] \
    [file join $ip_repo rv64_shared_mailbox] \
] [current_project]
update_ip_catalog -rebuild

# ---------------------------------------------------------------------------
# 3. 构建 Block Design：PS + AXI 互连 + 两个控制窗口 + 共享 mailbox 窗口
# ---------------------------------------------------------------------------
create_bd_design system
source $preset_file

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.3 zynq_ultra_ps_e_0]
# 米联客预设描述 8X-2CG 板卡系列，其原始 DDR 设置是 32 位/1GB。
# 下面的覆盖参数把 PS 适配到用户实际的 C 套餐，并建立本项目所需的 PS->PL 控制通路。
# 把这些覆盖集中在同一处，方便在 Vivado Tcl 控制台审计板级假设。
set ps_cfg [apply_preset $ps]
set_property -dict $ps_cfg $ps

# C 套餐覆盖参数及本工程使用的 PS->PL 控制通路：
# 总线宽度和内存容量采用 C 套餐值（2GB、64 位 DDR4）；
# GP0 限定为 32 位，因为后续 AXI4-Lite 寄存器通路是 32 位。
set_property -dict [list \
    CONFIG.PSU__DDRC__BUS_WIDTH {64 Bit} \
    CONFIG.PSU_DDR_RAM_HIGHADDR {0x7FFFFFFF} \
    CONFIG.PSU__MAXIGP0__DATA_WIDTH {32} \
    CONFIG.PSU__USE__M_AXI_GP0 {1} \
    CONFIG.PSU__USE__CLK0 {1} \
    CONFIG.PSU__CRL_APB__PL0_REF_CTRL__FREQMHZ {100} \
    CONFIG.PSU__FPGA_PL0_ENABLE {1} \
    CONFIG.PSU__USE__FABRIC__RST {1} \
    CONFIG.PSU__NUM_FABRIC_RESETS {2} \
    CONFIG.PSU__USE__RST0 {1} \
] $ps

set axi_ic [create_bd_cell -type ip -vlnv xilinx.com:ip:axi_interconnect:2.1 axi_ic]
set_property -dict [list CONFIG.NUM_MI {3} CONFIG.NUM_SI {1}] $axi_ic

set core0 [create_bd_cell -type ip -vlnv user:user:rv64_axil_regs:1.0 rv64_axil_0]
set core1 [create_bd_cell -type ip -vlnv user:user:rv64_axil_regs:1.0 rv64_axil_1]
set shared_mailbox [create_bd_cell -type ip -vlnv user:user:rv64_shared_mailbox:1.0 shared_mailbox_0]

set zero32 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 zero32]
set_property -dict [list CONFIG.CONST_WIDTH {32} CONFIG.CONST_VAL {0}] $zero32
set zero1 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 zero1]
set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {0}] $zero1
set one1 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 one1]
set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {1}] $one1

# 把 PS 的低有效复位同步到 100MHz PL AXI 时钟域。
# PS 的 pl_resetn0 相对 PL 时钟是异步复位；直接驱动 AXI 复位引脚会触发 BD
# 严重警告并影响恢复时序。proc_sys_reset 为所有 AXI 模块产生与时钟同步的外设复位。
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]

# AXI 主通路：PS GP0（在本 IP 中映射为 M_AXI_HPM0_FPD）-> AXI Interconnect -> 三个从设备。
connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD] [get_bd_intf_pins axi_ic/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_ic/M00_AXI] [get_bd_intf_pins rv64_axil_0/s_axi]
connect_bd_intf_net [get_bd_intf_pins axi_ic/M01_AXI] [get_bd_intf_pins rv64_axil_1/s_axi]
connect_bd_intf_net [get_bd_intf_pins axi_ic/M02_AXI] [get_bd_intf_pins shared_mailbox_0/s_axi]

# PS 输出的一路 100MHz PL 时钟和一路低有效复位。
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
    [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_fpd_aclk] \
    [get_bd_pins proc_sys_reset_0/slowest_sync_clk] \
    [get_bd_pins axi_ic/ACLK] [get_bd_pins axi_ic/S00_ACLK] \
    [get_bd_pins axi_ic/M00_ACLK] [get_bd_pins axi_ic/M01_ACLK] [get_bd_pins axi_ic/M02_ACLK] \
    [get_bd_pins rv64_axil_0/s_axi_aclk] [get_bd_pins rv64_axil_1/s_axi_aclk] \
    [get_bd_pins shared_mailbox_0/s_axi_aclk]

connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins zero1/dout] [get_bd_pins proc_sys_reset_0/aux_reset_in] [get_bd_pins proc_sys_reset_0/mb_debug_sys_rst]
connect_bd_net [get_bd_pins one1/dout] [get_bd_pins proc_sys_reset_0/dcm_locked]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] \
    [get_bd_pins axi_ic/ARESETN] [get_bd_pins axi_ic/S00_ARESETN] \
    [get_bd_pins axi_ic/M00_ARESETN] [get_bd_pins axi_ic/M01_ARESETN] [get_bd_pins axi_ic/M02_ARESETN] \
    [get_bd_pins rv64_axil_0/s_axi_aresetn] [get_bd_pins rv64_axil_1/s_axi_aresetn] \
    [get_bd_pins shared_mailbox_0/s_axi_aresetn]

# 接入真正 RV64 软核之前，先把 core 状态、PC 和 IRQ 事件输入接 0。
connect_bd_net [get_bd_pins zero32/dout] \
    [get_bd_pins rv64_axil_0/core_pc_i] [get_bd_pins rv64_axil_0/core_status_i] \
    [get_bd_pins rv64_axil_0/irq_set_i] \
    [get_bd_pins rv64_axil_1/core_pc_i] [get_bd_pins rv64_axil_1/core_status_i] \
    [get_bd_pins rv64_axil_1/irq_set_i]

# 两个未来 RV64 软核的控制窗口。PS HPM0_FPD 在当前配置中的可用地址空间是
# 0xA000_0000..0xAFFF_FFFF；如果把窗口放在 0x4000_0000，PS 地址空间会拒绝。
# 每个窗口占用一个 4KB AXI4-Lite 寄存器页。
assign_bd_address -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
    [get_bd_addr_segs rv64_axil_0/s_axi/reg0] -offset 0xA0000000 -range 0x00001000
assign_bd_address -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
    [get_bd_addr_segs rv64_axil_1/s_axi/reg0] -offset 0xA0001000 -range 0x00001000
assign_bd_address -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
    [get_bd_addr_segs shared_mailbox_0/s_axi/reg0] -offset 0xA0002000 -range 0x00001000

validate_bd_design
save_bd_design

# ---------------------------------------------------------------------------
# 4. 生成 HDL wrapper 和输出产物。wrapper 由 make_wrapper 写在 .gen 目录下；
#    generate_target 会展开仿真和实现所需的 PS/AXI/IP 全部输出产物。
# ---------------------------------------------------------------------------
make_wrapper -files [get_files system.bd] -top
set wrapper_file [file join $project_dir "${project_name}.gen" sources_1 bd system hdl system_wrapper.v]
if {![file exists $wrapper_file]} { fail "wrapper not found: $wrapper_file" }
add_files -norecurse $wrapper_file
set_property top system_wrapper [current_fileset]
generate_target all [get_files system.bd]
update_compile_order -fileset sources_1

set xpr_file [file join $project_dir ${project_name}.xpr]
close_project
puts "PROJECT_READY: $xpr_file"
