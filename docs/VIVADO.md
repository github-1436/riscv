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

1. 用 `rtl/rv64_axil_regs.sv` 封装自定义 IP `user:user:rv64_axil_regs:1.0`，放入 `build/vivado/ip_repo`。
2. 新建 Vivado 工程，并添加自建 IP 仓库。
3. 以 `scripts/vivado/milianke8x2cg_zynq_cfg.tcl` 为 PS 预设创建 `zynq_ultra_ps_e:3.3`。
4. 按 C 套餐覆盖：
   - `PSU__DDRC__BUS_WIDTH = 64 Bit`
   - `PSU_DDR_RAM_HIGHADDR = 0x7FFFFFFF`
   - PL0 = 100 MHz
   - 使能 `M_AXI_GP0`，数据宽度 32 bit
   - 使能同步 PL 复位
5. 创建 AXI Interconnect、两个 `rv64_axil_regs` 实例、同步复位和常量。
6. 分配两个 AXI4-Lite 窗口：
   - RV64 #0：`0xA000_0000`，4KB
   - RV64 #1：`0xA000_1000`，4KB
7. 生成 wrapper、BD 输出产品和工程文件。

## 当前 Block Design 组成

| 实例 | 说明 |
|---|---|
| `zynq_ultra_ps_e_0` | PS，C 套餐 2GB/64-bit DDR，QSPI + eMMC；PL0 100 MHz |
| `axi_ic` | 1 主 2 从 AXI Interconnect |
| `rv64_axil_0` | 自定义 AXI4-Lite 寄存器 IP，映射到 `0xA000_0000` |
| `rv64_axil_1` | 自定义 AXI4-Lite 寄存器 IP，映射到 `0xA000_1000` |
| `proc_sys_reset_0` | 将 PS `pl_resetn0` 同步到 PL 时钟域 |
| `zero32/zero1/one1` | 未接软核时的输入常量和复位常量 |

RV64 软核尚未接入；两个寄存器 IP 的 `core_pc_i`、`core_status_i`、`irq_set_i` 当前接 0，软核输出端口暂未使用。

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
3. 生成 bitstream/XSA，启动 PS Linux，验证 AXI4-Lite 寄存器窗口。
