# 8X-2CG 双 RV64 软核工程

本仓库用于开发基于米联客 **8X-2CG C 套餐**（XCZU2CG，Zynq UltraScale+ MPSoC）的双 RISC-V 软核最小系统。C 套餐配置为 2GB 64-bit DDR4、QSPI + 8GB eMMC + SD。

V1 目标：PS 双核 Cortex-A53 运行 Linux；PL 实现两个小型 RV64 软核，运行裸机/RTOS 程序；每个软核提供 AXI4-Lite 控制与邮箱接口，使用本地 TCM/BRAM 和共享 BRAM 通信。V1 暂不实现 MMU、cache、L3，不集成 NPU/OpenNPU 完整 IP。

完整需求、接口和验收标准见 [项目需求/需求文档.md](项目需求/需求文档.md)。换设备或新建会话时，先阅读 [AGENTS.md](AGENTS.md) 和 [docs/HANDOFF.md](docs/HANDOFF.md)。

## 当前目录

```text
riscv/
├── README.md                      # 工程与目录结构介绍
├── AGENTS.md                      # DSH 工作区指令与当前项目约束
├── .gitignore                     # 构建产物与本地 DSH 数据忽略规则
├── docs/
│   ├── HANDOFF.md                 # 项目交接状态与跨设备接续说明
│   ├── VIVADO.md                  # Vivado 2020.2 工程生成与当前工程说明
│   ├── MODULE_VERIFICATION.md      # 模块级验证范围、测试与结果
│   ├── LINUX_PL_TEST.md           # PS Linux 访问/验证 PL 的步骤
│   ├── 3-2-03_米联客2022版AXI4总线专题.pdf  # 米联客 AXI4 总线参考资料
│   └── assets/                    # 电路图 SVG 源文件与 PNG 预览
├── 项目需求/
│   └── 需求文档.md                 # V1 项目需求基线
├── rtl/
│   ├── README.md                  # RTL 目录级结构与分层说明
│   ├── axil/                      # AXI4-Lite 外设域
│   │   ├── README.md              # 模块用途、寄存器与时序逻辑
│   │   ├── rv64_axil_regs.sv      # 单核 AXI4-Lite 控制/IRQ 寄存器（当前含过渡性 MAILBOX）
│   │   └── rv64_axil_pair_top.sv  # 双实例例化/综合用顶层
│   ├── memory/                    # 共享 mailbox / memory 域
│   │   ├── README.md              # PS 侧共享 mailbox 模块说明
│   │   ├── rv64_shared_mailbox.sv # PS 侧 4KB AXI4-Lite 共享 mailbox
│   │   └── rv64_shared_mailbox_inst_top.sv  # 显式参数化例化/综合检查顶层
│   └── riscv/                     # RISC-V 域（目前只有分层 README 占位）
│       ├── README.md
│       ├── rv32/
│       │   └── README.md
│       ├── rv64/
│       │   └── README.md
│       └── irq/
│           └── README.md
├── sim/
│   ├── tb_rv64_axil_regs.sv       # AXI4-Lite 寄存器定向自检测试平台
│   ├── tb_rv64_axil_regs_stress.sv  # 随机压力测试 + AXI4-Lite 协议监视器
│   └── tb_rv64_shared_mailbox.sv  # 共享 mailbox PS 侧 AXI4-Lite 测试平台
├── constraints/
│   ├── rv64_axil_pair.xdc         # 双实例综合用 100MHz 时钟约束
│   └── rv64_shared_mailbox.xdc    # 共享 mailbox 例化综合用 100MHz 时钟约束
└── scripts/
    └── vivado/
        ├── create_project.tcl     # Vivado 2020.2 PS+AXI 工程生成脚本
        ├── synth_axil_pair.tcl    # 双实例例化综合脚本
        ├── synth_shared_mailbox.tcl # 共享 mailbox 例化综合脚本
        ├── impl_riscv_2cg.tcl     # 主工程实现/布线/时序验证脚本
        ├── bitstream_riscv_2cg.tcl # 主工程 bitstream/XSA 导出脚本
        └── milianke8x2cg_zynq_cfg.tcl  # 米联客 8X-2CG PS 预设
```

当前进度：PS + AXI4-Lite + 共享 mailbox 基础 Vivado 工程已生成；AXI4-Lite 寄存器模块已通过 xsim 定向测试和随机压力测试；双实例例化顶层已在 Vivado 2020.2 综合通过；共享 mailbox 的 PS 侧 AXI4-Lite 4KB 窗口已实现并验证；PS 主工程已完成实现/布线，后布线时序全部满足，且已生成本机 bitstream/XSA。RV64 软核、RV64 mailbox 访问端口/仲裁、PS Linux/UIO 驱动、四 CPU 通信协议和 per-core MAILBOX 迁移尚未实现。

## 已生成的工程

Vivado 2020.2 工程生成在本机（不纳入 Git）：

```text
build/vivado/riscv_2cg/riscv_2cg.xpr
```

工程包含 PS、AXI Interconnect、同步复位、两个 AXI4-Lite 控制窗口和一个共享 mailbox AXI4-Lite 窗口，地址为：

```text
RV64 #0 控制窗口：0xA000_0000 - 0xA000_0FFF
RV64 #1 控制窗口：0xA000_1000 - 0xA000_1FFF
共享 mailbox 窗口：0xA000_2000 - 0xA000_2FFF
```

重新生成命令（在仓库根目录执行）：

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\create_project.tcl
```

详细说明见 [docs/VIVADO.md](docs/VIVADO.md)。

## 后续规划目录

```text
riscv/
└── sw/
    ├── ps/                        # PS Linux 驱动、UIO 程序和测试工具
    └── rv64/                      # RV64 裸机/RTOS 示例程序
```

说明：`sw/` 尚未创建；Vivado/xsim 生成物位于 `build/`，由脚本重新生成，不纳入 Git。

## 目录职责

| 路径 | 职责 | 当前状态 |
|---|---|---|
| `README.md` | 说明工程目标、目录结构和阅读入口 | 已建立 |
| `AGENTS.md` | 供 DSH 自动读取的项目约束、范围和工作方式 | 已建立 |
| `项目需求/` | 记录项目需求、范围、接口、验收标准和待确认项 | 已建立 |
| `docs/` | 交接状态、Vivado 工程说明及后续设计/验收记录 | 已建立 |
| `rtl/` | SystemVerilog RTL；AXI4-Lite 寄存器块、双实例例化顶层 | 已建立 |
| `sim/` | SystemVerilog 定向/随机测试平台与仿真 | 已建立 |
| `scripts/vivado/` | Vivado 工程生成、例化综合、实现时序脚本和 PS 预设 | 已建立 |
| `sw/ps/` | PS 端 Linux 驱动、UIO 访问程序和测试工具 | 规划 |
| `sw/rv64/` | RV64 裸机/RTOS 示例程序 | 规划 |
| `constraints/` | XDC 约束与板卡相关配置文件 | 已建立综合用时钟约束 |
| `build/` | Vivado/xsim 生成物 | 本机生成，不提交 |

## 例化与综合

双实例例化顶层 `rtl/axil/rv64_axil_pair_top.sv` 已用 Vivado 2020.2 在 `xczu2cg-sfvc784-1-e` 上完成综合检查（0 errors、0 warnings）：438 LUT、622 FF、0 BRAM、0 DSP；100MHz setup WNS +8.570ns。综合阶段的 hold 估计为 -0.057ns，需要在后续实现/布线阶段确认。

综合命令：

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\synth_axil_pair.tcl
```

报告位于本机 `build/vivado/axil_pair_synth/`（不提交），详细说明见 [docs/VIVADO.md](docs/VIVADO.md)。

## 主工程时序验证

对 PS + AXI4-Lite + 共享 mailbox 主工程运行 Vivado 2020.2 综合、opt/place/route 后，后布线时序结果：

| 检查项 | 结果 |
|---|---:|
| Setup WNS / TNS | +7.061 ns / 0.000 ns |
| Setup failing / total endpoints | 0 / 3770 |
| Hold WHS / THS | +0.030 ns / 0.000 ns |
| Hold failing / total endpoints | 0 / 3770 |
| Pulse width WPWS / TPWS | +3.500 ns / 0.000 ns |
| Pulse width failing / total endpoints | 0 / 1566 |
| 约束结论 | `All user specified timing constraints are met.` |
| check_timing | 无未约束内部端点，无未约束输入/输出 |
| 资源 | 1012 LUT、1485 FF、1 BRAM36、0 DSP |

主时钟为 PS `pl_clk0` 100 MHz；时钟交互报告显示 `clk_pl_0 -> clk_pl_0` 为 Clean。实现运行到 `route_design` 并完成 `write_bitstream`，XSA 已导出（本机路径见 [docs/HANDOFF.md](docs/HANDOFF.md)，不提交到 Git）。

时序报告位于本机 `build/vivado/riscv_2cg/timing_reports/`（不提交），重新运行：

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\impl_riscv_2cg.tcl
```

bitstream/XSA 生成脚本为 `scripts/vivado/bitstream_riscv_2cg.tcl`；本机已生成：

```text
build/vivado/riscv_2cg/riscv_2cg.runs/impl_1/system_wrapper.bit
build/vivado/riscv_2cg/riscv_2cg.xsa
```

## 模块级验证

`rv64_axil_regs` 的模块级验证已完成：

- 定向测试：`AXIL_REGS_TEST_PASS`。
- 随机压力测试：512 次写 + 512 次读，16 个地址槽全部覆盖，随机数据和字节选通、AW/W 延迟、B/R 反压、core 输入随机化；输出 `AXIL_REGS_STRESS_PASS`。
- 协议监视器检查 BVALID/RVALID 请求前提、BRESP/RRESP、VALID 挂起期间握手信号等，无失败。

共享 mailbox 的 PS 侧 4KB AXI4-Lite 窗口也已完成模块级验证：通过显式参数化例化顶层 `rv64_shared_mailbox_inst_top` 检查 `ADDR_WIDTH=12`、`MEM_WORDS=1024`；538 次写、521 次读、16 个地址槽，并验证同周期同地址读写返回旧值的 READ_FIRST 行为，输出 `SHARED_MAILBOX_PASS`。直接模块独立综合推断 1 块 RAMB36E2、约 9 LUT、50 FF；例化顶层独立综合为 1 块 RAMB36E2、约 8 LUT、50 FF，100MHz setup WNS +8.895ns（仅综合阶段，hold 负值不作最终签核）。

详细测试范围、复现命令和未覆盖项见 [docs/MODULE_VERIFICATION.md](docs/MODULE_VERIFICATION.md)。

## 文档入口

- [项目需求文档](项目需求/需求文档.md)：V1 目标、C 套餐硬件资源、AXI4-Lite 寄存器定义、双核架构、存储与缓存策略、验收标准、风险与待确认项。
- [RTL 工程结构](rtl/README.md)：RTL 按功能域分层的结构、规划目录和系统级关系。
- [AXI4-Lite 模块说明](rtl/axil/README.md)：每个 AXI4-Lite 模块的功能、寄存器、端口方向和时序逻辑。
- [共享 mailbox 模块说明](rtl/memory/README.md)：PS 侧 4KB AXI4-Lite 窗口、BRAM、时序、验证和 RV64 后续端口。
- [AXI4-Lite 写寄存器电路图](rtl/axil/README.md#26-写寄存器电路图)：`merge_strobes` 的单字节触发器切片和四字节并行结构。
- [AGENTS.md](AGENTS.md)：DSH 工作区指令，记录已定约束、编码规范、下一步和禁止事项。
- [docs/HANDOFF.md](docs/HANDOFF.md)：当前进度、架构、风险和跨设备接续方法。
- [docs/VIVADO.md](docs/VIVADO.md)：Vivado 2020.2 工程生成方法、当前工程内容和已知告警。
- [docs/MODULE_VERIFICATION.md](docs/MODULE_VERIFICATION.md)：模块级定向/随机测试、参考模型和协议检查结果。
- [docs/LINUX_PL_TEST.md](docs/LINUX_PL_TEST.md)：通过 `/dev/mem` 或 UIO 从 PS Linux 测试 PL AXI4-Lite 的步骤。
- [AXI4 总线专题 PDF](docs/3-2-03_米联客2022版AXI4总线专题.pdf)：米联客 2022 版 AXI4 总线参考资料。

## 工程约定

- 根目录 README 介绍工程与目录结构，完整需求放入 `项目需求/`。
- 新增 RTL 与仿真测试平台使用 SystemVerilog（`.sv`）；RTL 只使用可综合子集。第三方 IP 可保留原语言，但新增顶层、AXI4-Lite 外设、适配层和互连封装使用 SystemVerilog。
- Vivado/Vitis 生成的 `build/`、比特流、日志和临时文件不提交到仓库。
- 不提交 DSH 缓存、`~/.dsh`、会话记录或 API 凭据；跨设备上下文通过仓库内的指令和交接文档接续。
- 任何引入 MMU、cache、L3 或 NPU 的设计变更，都需要先在需求文档中更新范围并重新做资源评审。
