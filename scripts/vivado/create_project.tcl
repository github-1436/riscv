# Create a Vivado 2020.2 project for the 8X-2CG dual-RV64 development board.
# Usage: vivado -mode batch -source scripts/vivado/create_project.tcl
#
# Generated project: build/vivado/riscv_2cg/riscv_2cg.xpr
# Generated IP repo: build/vivado/ip_repo
#
# V1 hardware in this project:
#   - XCZU2CG-1SFVC784E, C package: 2GB 64-bit DDR4, QSPI + eMMC
#   - PS Cortex-A53 Linux host with M_AXI_GP0 enabled
#   - AXI Interconnect -> two AXI4-Lite control windows at 0xA000_0000 / 0xA000_1000
# The RV64 cores themselves are not connected yet; their AXI-Lite register
# blocks are present as placeholders for the future core wrappers.

set script_dir  [file dirname [file normalize [info script]]]
set repo_root   [file normalize [file join $script_dir .. ..]]
set build_root  [file join $repo_root build vivado]
set project_name riscv_2cg
set project_dir [file join $build_root $project_name]
set ip_repo     [file join $build_root ip_repo]
set preset_file [file join $script_dir milianke8x2cg_zynq_cfg.tcl]
set rtl_file    [file join $repo_root rtl rv64_axil_regs.sv]
set part        xczu2cg-sfvc784-1-e

proc fail {message} {
    puts stderr "PROJECT_GENERATION_ERROR: $message"
    exit 1
}

if {![file exists $rtl_file]} { fail "missing RTL file $rtl_file" }
if {![file exists $preset_file]} { fail "missing Milianke PS preset $preset_file" }

# Remove only generated build outputs under build/vivado. No source, constraint
# or vendor preset is touched, so the script can be rerun after changing RTL.
file delete -force $project_dir
file delete -force $ip_repo
file delete -force [file join $build_root _ip_pkg_project]
file mkdir $build_root
file mkdir $ip_repo

# ---------------------------------------------------------------------------
# 1. Package the AXI4-Lite register block as a Vivado IP.
#    Packaging is what turns the plain SV port names into an IP-XACT AXI4-Lite
#    interface (s_axi) plus a 4KB address block. Without it IP Integrator cannot
#    assign the block into the PS address map.
# ---------------------------------------------------------------------------
create_project -force _ip_pkg_project [file join $build_root _ip_pkg_project] -part $part
add_files -norecurse $rtl_file
set_property top rv64_axil_regs [current_fileset]
update_compile_order -fileset sources_1
ipx::package_project -root_dir $ip_repo -vendor user -library user -taxonomy /UserIP -force -import_files
set core [ipx::current_core]
set_property display_name {RV64 AXI4-Lite Control Registers} $core
set_property description {AXI4-Lite control, status, mailbox and interrupt registers for one RV64 soft core.} $core
ipx::create_xgui_files $core
ipx::update_checksums $core
ipx::save_core $core
close_project

# ---------------------------------------------------------------------------
# 2. Create the main project and enable the custom IP repository
# ---------------------------------------------------------------------------
create_project -force $project_name $project_dir -part $part
set_property ip_repo_paths [list $ip_repo] [current_project]
update_ip_catalog -rebuild

# ---------------------------------------------------------------------------
# 3. Build the block design: PS + AXI interconnect + two AXI-Lite windows
# ---------------------------------------------------------------------------
create_bd_design system
source $preset_file

set ps [create_bd_cell -type ip -vlnv xilinx.com:ip:zynq_ultra_ps_e:3.3 zynq_ultra_ps_e_0]
# The vendor preset describes the 8X-2CG board family (its original DDR setting
# is 32-bit/1GB). The overrides below adapt it to the user's C package and to the
# PS-to-PL control path required by this project. Keep these overrides in one block so the
# board-specific assumptions are easy to audit in the Vivado Tcl console.
set ps_cfg [apply_preset $ps]
set_property -dict $ps_cfg $ps

# C-package overrides and the PS->PL control path used by this project.
# bus width and RAM size are C-package values (2GB, 64-bit DDR4).
# GP0 is constrained to 32-bit because the AXI4-Lite register path is 32-bit.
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
set_property -dict [list CONFIG.NUM_MI {2} CONFIG.NUM_SI {1}] $axi_ic

set core0 [create_bd_cell -type ip -vlnv user:user:rv64_axil_regs:1.0 rv64_axil_0]
set core1 [create_bd_cell -type ip -vlnv user:user:rv64_axil_regs:1.0 rv64_axil_1]

set zero32 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 zero32]
set_property -dict [list CONFIG.CONST_WIDTH {32} CONFIG.CONST_VAL {0}] $zero32
set zero1 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 zero1]
set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {0}] $zero1
set one1 [create_bd_cell -type ip -vlnv xilinx.com:ip:xlconstant:1.1 one1]
set_property -dict [list CONFIG.CONST_WIDTH {1} CONFIG.CONST_VAL {1}] $one1

# Synchronize the PS active-low reset into the 100 MHz PL AXI clock domain.
# PS pl_resetn0 is an asynchronous reset relative to the PL clock; driving AXI
# reset pins directly would trigger BD critical warnings and poor recovery timing.
# proc_sys_reset gives a clock-synchronous peripheral reset for all AXI blocks.
set rst [create_bd_cell -type ip -vlnv xilinx.com:ip:proc_sys_reset:5.0 proc_sys_reset_0]

# AXI master path: PS GP0 (maps to M_AXI_HPM0_FPD in this IP) -> interconnect -> two slaves.
connect_bd_intf_net [get_bd_intf_pins zynq_ultra_ps_e_0/M_AXI_HPM0_FPD] [get_bd_intf_pins axi_ic/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins axi_ic/M00_AXI] [get_bd_intf_pins rv64_axil_0/s_axi]
connect_bd_intf_net [get_bd_intf_pins axi_ic/M01_AXI] [get_bd_intf_pins rv64_axil_1/s_axi]

# One 100 MHz PL clock and one active-low reset from the PS.
connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_clk0] \
    [get_bd_pins zynq_ultra_ps_e_0/maxihpm0_fpd_aclk] \
    [get_bd_pins proc_sys_reset_0/slowest_sync_clk] \
    [get_bd_pins axi_ic/ACLK] [get_bd_pins axi_ic/S00_ACLK] \
    [get_bd_pins axi_ic/M00_ACLK] [get_bd_pins axi_ic/M01_ACLK] \
    [get_bd_pins rv64_axil_0/s_axi_aclk] [get_bd_pins rv64_axil_1/s_axi_aclk]

connect_bd_net [get_bd_pins zynq_ultra_ps_e_0/pl_resetn0] [get_bd_pins proc_sys_reset_0/ext_reset_in]
connect_bd_net [get_bd_pins zero1/dout] [get_bd_pins proc_sys_reset_0/aux_reset_in] [get_bd_pins proc_sys_reset_0/mb_debug_sys_rst]
connect_bd_net [get_bd_pins one1/dout] [get_bd_pins proc_sys_reset_0/dcm_locked]
connect_bd_net [get_bd_pins proc_sys_reset_0/peripheral_aresetn] \
    [get_bd_pins axi_ic/ARESETN] [get_bd_pins axi_ic/S00_ARESETN] \
    [get_bd_pins axi_ic/M00_ARESETN] [get_bd_pins axi_ic/M01_ARESETN] \
    [get_bd_pins rv64_axil_0/s_axi_aresetn] [get_bd_pins rv64_axil_1/s_axi_aresetn]

# Until the RV64 cores are connected, tie core status, PC and IRQ event inputs low.
connect_bd_net [get_bd_pins zero32/dout] \
    [get_bd_pins rv64_axil_0/core_pc_i] [get_bd_pins rv64_axil_0/core_status_i] \
    [get_bd_pins rv64_axil_0/irq_set_i] \
    [get_bd_pins rv64_axil_1/core_pc_i] [get_bd_pins rv64_axil_1/core_status_i] \
    [get_bd_pins rv64_axil_1/irq_set_i]

# Control windows for the two future RV64 cores. The PS HPM0_FPD aperture is
# 0xA000_0000..0xAFFF_FFFF on this setup; assigning at 0x4000_0000 is rejected by
# the PS address-space apertures. Each window is one 4KB AXI4-Lite register page.
assign_bd_address -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
    [get_bd_addr_segs rv64_axil_0/s_axi/reg0] -offset 0xA0000000 -range 0x00001000
assign_bd_address -target_address_space [get_bd_addr_spaces zynq_ultra_ps_e_0/Data] \
    [get_bd_addr_segs rv64_axil_1/s_axi/reg0] -offset 0xA0001000 -range 0x00001000

validate_bd_design
save_bd_design

# ---------------------------------------------------------------------------
# 4. Generate the HDL wrapper and output products. The wrapper is produced under
#    the .gen directory by make_wrapper; generate_target expands all PS/AXI/IP
#    output products needed by simulation and implementation.
# ---------------------------------------------------------------------------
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