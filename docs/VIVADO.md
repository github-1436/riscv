# Vivado 2020.2 工程说明

## 工具与目标

- Vivado：**2020.2**（本机路径 `D:\Xilinx\Vivado\2020.2`）
- 器件：`xczu2cg-sfvc784-1-e`
- 开发板：米联客 8X-2CG **C 套餐**
- PS DDR：2GB DDR4，64-bit
- 板上存储：QSPI、8GB eMMC、SD
- PL0 目标时钟：100 MHz

## 当前工程

工程由脚本生成，不在 Git 中保存：

```text
build/vivado/riscv_2cg/riscv_2cg.xpr
```

生成工程需要重新运行脚本；`build/` 已在 `.gitignore` 中忽略。

## 生成命令

在仓库根目录执行：

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\create_project.tcl
```

也可以双击 `.xpr` 用 Vivado GUI 打开已生成的本机工程。

## 生成脚本做什么

`scripts/vivado/create_project.tcl` 依次完成：

1. 分别封装两个自定义 IP，并放入 `build/vivado/ip_repo` 的独立子目录：
   - `rtl/axil/rv64_axil_regs.sv` → `user:user:rv64_axil_regs:1.0`
   - `rtl/memory/rv64_shared_mailbox.sv` → `user:user:rv64_shared_mailbox:1.0`
2. 新建 Vivado 工程，并添加两个自建 IP 仓库路径。
3. 以 `scripts/vivado/milianke8x2cg_zynq_cfg.tcl` 为 PS 预设创建 `zynq_ultra_ps_e:3.3`。
4. 按 C 套餐覆盖：
   - `PSU__DDRC__BUS_WIDTH = 64 Bit`
   - `PSU_DDR_RAM_HIGHADDR = 0x7FFFFFFF`
   - PL0 = 100 MHz
   - 使能 `M_AXI_GP0`，数据宽度 32 bit
   - 使能同步 PL 复位
5. 创建 1 主 3 从 AXI Interconnect、两个 `rv64_axil_regs` 实例、一个 `rv64_shared_mailbox` 实例、同步复位和常量。
6. 分配三个 AXI4-Lite 窗口：
   - RV64 #0：`0xA000_0000`，4KB
   - RV64 #1：`0xA000_1000`，4KB
   - 共享 mailbox：`0xA000_2000`，4KB
7. 生成 wrapper、BD 输出产品和工程文件。

## 当前 Block Design 组成

| 实例 | 说明 |
|---|---|
| `zynq_ultra_ps_e_0` | PS，C 套餐 2GB/64-bit DDR，QSPI + eMMC；PL0 100 MHz |
| `axi_ic` | 1 主 3 从 AXI Interconnect |
| `rv64_axil_0` | 自定义 AXI4-Lite 寄存器 IP，映射到 `0xA000_0000` |
| `rv64_axil_1` | 自定义 AXI4-Lite 寄存器 IP，映射到 `0xA000_1000` |
| `shared_mailbox_0` | 自定义 AXI4-Lite 共享 mailbox IP，映射到 `0xA000_2000`；当前只实现 PS 侧窗口 |
| `proc_sys_reset_0` | 将 PS `pl_resetn0` 同步到 PL 时钟域 |
| `zero32/zero1/one1` | 未接软核时的输入常量和复位常量 |

RV64 软核尚未接入；两个寄存器 IP 的 `core_pc_i`、`core_status_i`、`irq_set_i` 当前接 0，软核输出端口暂未使用。共享 mailbox 的 RV64 访问端口、端口仲裁和 doorbell/IRQ 也尚未实现。

共享 mailbox 的模块说明见 [rtl/memory/README.md](../rtl/memory/README.md)，PS 侧验证结果见 [docs/MODULE_VERIFICATION.md](MODULE_VERIFICATION.md)。

共享 mailbox 还提供了显式参数化文本例化顶层 `rtl/memory/rv64_shared_mailbox_inst_top.sv`（`ADDR_WIDTH=12`、`MEM_WORDS=1024`），可用 `scripts/vivado/synth_shared_mailbox.tcl` 独立综合；其 100MHz 约束位于 `constraints/rv64_shared_mailbox.xdc`。行为级仿真通过该例化顶层检查参数并输出 `SHARED_MAILBOX_PASS`。

## 双实例例化与综合

例化代码：[rtl/axil/rv64_axil_pair_top.sv](../rtl/axil/rv64_axil_pair_top.sv)

该顶层包含两个 `rv64_axil_regs` 实例：

- `u_rv64_axil_0`：`CORE_ID = 0x5256_3634`（ASCII “RV64”），对应 AXI4-Lite 从口 `s0_axi_*` 和 core 侧端口 `core0_*`。
- `u_rv64_axil_1`：`CORE_ID = 0x5256_3635`，对应 AXI4-Lite 从口 `s1_axi_*` 和 core 侧端口 `core1_*`。

两个实例共享 `clk` 和低有效复位 `resetn`；每个实例的 PC、STATUS、IRQ 事件输入以及控制、邮箱、IRQ 输出都引出到顶层，方便后续接入 RV64 软核。该顶层是独立的例化/综合示例，不替代 PS 工程中的两个自定义 IP 实例。

综合脚本：[scripts/vivado/synth_axil_pair.tcl](../scripts/vivado/synth_axil_pair.tcl)

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\synth_axil_pair.tcl
```

约束：[constraints/rv64_axil_pair.xdc](../constraints/rv64_axil_pair.xdc)，对 `clk` 建立 100MHz 时钟。

已在 Vivado 2020.2、`xczu2cg-sfvc784-1-e` 上完成 RTL 综合：

| 项目 | 结果 |
|---|---:|
| 综合状态 | synth_design Complete! |
| 错误/警告 | 0 errors / 0 warnings |
| LUT | 438 |
| FF | 622 |
| BRAM | 0 |
| DSP | 0 |
| Setup WNS @ 100MHz | +8.570 ns |
| Synthesis-stage hold WHS | -0.057 ns（待实现/布线阶段确认） |

本机报告（不提交）：`build/vivado/axil_pair_synth/axil_pair_utilization.rpt`、`axil_pair_timing_summary.rpt`。

注意：本节的综合结果仅用于 RTL 例化检查；正式的后布线时序签核见“主工程实现与后布线时序”一节。

## 主工程实现与后布线时序

实现/时序脚本：[scripts/vivado/impl_riscv_2cg.tcl](../scripts/vivado/impl_riscv_2cg.tcl)

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\impl_riscv_2cg.tcl
```

该脚本打开 `build/vivado/riscv_2cg/riscv_2cg.xpr`，运行综合、opt/place/route（停在 `route_design`，不生成 bitstream），输出后布线时序和资源报告。主工程包含两个 per-core 控制窗口和 `0xA000_2000` 共享 mailbox 窗口。已得到的结果：

| 检查项 | 结果 |
|---|---:|
| 实现状态 | `route_design Complete!` |
| Setup WNS / TNS | +7.061 ns / 0.000 ns |
| Setup failing / total endpoints | 0 / 3770 |
| Hold WHS / THS | +0.030 ns / 0.000 ns |
| Hold failing / total endpoints | 0 / 3770 |
| Pulse width WPWS / TPWS | +3.500 ns / 0.000 ns |
| Pulse width failing / total endpoints | 0 / 1566 |
| 约束结论 | `All user specified timing constraints are met.` |
| check_timing | 无未约束内部端点，无未约束输入/输出 |
| 时钟交互 | `clk_pl_0 -> clk_pl_0`，Clean，WNS +7.06 ns |
| 资源 | 1012 LUT、1485 FF、1 BRAM36、0 DSP |
| Bitstream | `write_bitstream Complete!` |
| XSA | 已导出，包含 `riscv_2cg.bit` |

时钟为 PS `pl_clk0` 100 MHz。报告：

```text
build/vivado/riscv_2cg/timing_reports/timing_summary.rpt
build/vivado/riscv_2cg/timing_reports/setup_paths.rpt
build/vivado/riscv_2cg/timing_reports/hold_paths.rpt
build/vivado/riscv_2cg/timing_reports/utilization.rpt
build/vivado/riscv_2cg/timing_reports/clock_interaction.rpt
```

注意：上述时序签核针对主 PS + AXI4-Lite + 共享 mailbox 工程。前面的 `rv64_axil_pair_top` 是仅综合的文本例化顶层，其 synthesis 阶段 hold 估算值不作为最终时序签核；它没有运行 implementation。

## Bitstream 和 XSA

`scripts/vivado/bitstream_riscv_2cg.tcl` 在已实现/布线的工程上执行 `write_bitstream` 并导出 XSA：

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\bitstream_riscv_2cg.tcl
```

本机已成功生成（`BITSTREAM_READY`）：

```text
build/vivado/riscv_2cg/riscv_2cg.runs/impl_1/system_wrapper.bit
build/vivado/riscv_2cg/riscv_2cg.xsa
```

`riscv_2cg.xsa` 内包含 `riscv_2cg.bit`。bitstream/XSA 是本机 `build/` 生成物，不提交到 Git；PS 启动时需要用这个 XSA 生成匹配的 FSBL/BOOT.BIN，详见 [LINUX_PL_TEST.md](LINUX_PL_TEST.md)。

## AXI4-Lite 信号方向

主 PS/AXI Interconnect 是 AXI4-Lite 主机，`rv64_axil_0` / `rv64_axil_1` 中的 `rv64_axil_regs` 是从机。每个实例的端口方向如下：

| 通道 | 主机 → 从机（模块输入） | 从机 → 主机（模块输出） |
|---|---|---|
| AW 写地址 | `s_axi_awaddr`、`s_axi_awprot`、`s_axi_awvalid` | `s_axi_awready` |
| W 写数据 | `s_axi_wdata`、`s_axi_wstrb`、`s_axi_wvalid` | `s_axi_wready` |
| B 写响应 | `s_axi_bready` | `s_axi_bvalid`、`s_axi_bresp` |
| AR 读地址 | `s_axi_araddr`、`s_axi_arprot`、`s_axi_arvalid` | `s_axi_arready` |
| R 读数据 | `s_axi_rready` | `s_axi_rvalid`、`s_axi_rdata`、`s_axi_rresp` |

注意 AW 写地址通道中，`AWADDR/AWPROT/AWVALID` 是从主机到从机的请求，`AWREADY` 是从从机返回主机；不能把整组 AW 都当作同一方向。`s_axi_aclk`、`s_axi_aresetn` 由系统提供，也不是 AXI 请求/响应方向的一部分。
## 米联客预设说明

`milianke8x2cg_zynq_cfg.tcl` 来自本机米联客 8X-2CG SDK 基础工程中的 PS 预设。该原始预设的 DDR 配置是 32-bit/1GB；对 C 套餐，本工程脚本在 `apply_preset` 后覆盖为 64-bit/2GB。原始预设文件本身不修改，方便对照和追溯。

原预设包含 QSPI、eMMC、SD、UART 等板级 PS 外设配置。PS 其他设置（USB、DP、CAN、MIO 等）直接沿用米联客预设。

## 已知告警

- 封装自定义 IP 时 Vivado 2020.2 给出“SystemVerilog top file is not fully supported”的提示；当前 IP 的 AXI4-Lite 总线、地址块和接口能被识别，生成的工程可正常校验。
- AXI Interconnect 与 PS 的 `AWUSER/ARUSER` 宽度有不匹配提示；AXI4-Lite 路径不使用这些用户位，当前不阻塞。
- C 套餐 DDR 覆盖值尚未用真实 bitstream 在板上验证；首次上板前需根据实际 DDR 校准/启动结果确认。

## 下一步

1. 选择 RV64 处理器核并进行单核综合。
2. 将软核接入两个 `rv64_axil_regs` 实例的 core 侧端口。
3. 使用已生成的 bitstream/XSA 启动 PS Linux，验证两个 per-core AXI4-Lite 控制窗口和 `0xA000_2000` 共享 mailbox 窗口。
