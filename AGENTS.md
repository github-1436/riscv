# AGENTS.md — 8X-2CG 双 RV64 项目工作说明

本文件是 DSH 工作区指令，供本仓库的新会话或其他设备上的代理快速接续上下文。详细需求见 [项目需求/需求文档.md](项目需求/需求文档.md)，完整交接状态见 [docs/HANDOFF.md](docs/HANDOFF.md)。

## 当前阶段

- 项目处于需求和方案阶段，尚未开始 RTL、仿真、PS 驱动或 RV64 固件实现。
- V1 不集成 NPU，也不集成 OpenNPU 完整 IP。

## 已确定的硬件与范围

- 开发板：米联客 **8X-2CG**，核心器件 **XCZU2CG-1SFVC784E**（Zynq UltraScale+ MPSoC）。
- PS：双核 Cortex-A53，运行 Linux，作为系统主控台。
- PL 资源上限：47,232 LUT、94,464 FF、240 DSP、150 块 BRAM36（5.3 Mb），无 UltraRAM，无独立 PL DDR。
- PL 内实现两个小型 **RV64** 软核；V1 只运行裸机或轻量 RTOS。
- RV64 不运行 Linux；Linux 只运行在 PS 的 A53 上。
- V1 不实现 MMU、SMP 和缓存一致性。
- V1 不实现任何 cache（包括 L1/L2/L3）；使用本地 ITCM/DTCM（BRAM）和共享 BRAM mailbox。
- 每个 RV64 提供一个 32-bit AXI4-Lite Slave 控制窗口；PS 的 `M_AXI_GP` 通过 AXI Interconnect/SmartConnect 访问两个控制窗口。
- AXI4-Lite 只用于控制、状态、邮箱和中断寄存器，不作为取指、数据主存或大块数据搬运通道。
- 共享 BRAM/mailbox 由 PS 和两个 RV64 交换消息；PS 侧必须使用非缓存映射，V1 不依赖硬件缓存一致性。
- 两个软核先实现为独立核心；先采用轮询状态方式验证通信，中断在基础通路稳定后加入。
- PS 需要能够独立复位、启动、暂停和查询每个 RV64，并通过共享区完成程序加载或启动。

## 编码与实现约定

- 新增 RTL 和仿真测试平台使用 **SystemVerilog**（`.sv`）。
- RTL 只使用可综合的 SystemVerilog 子集，需通过 Vivado 综合和 Verilator 仿真验证。
- 第三方 RV64 核、Xilinx IP 或厂商生成文件可保留原有语言，但新增顶层、AXI4-Lite 外设、适配层和互连封装必须使用 SystemVerilog。
- AXI 互连、AXI BRAM Controller、SmartConnect 等优先使用 Xilinx 标准 IP，不重复手写完整总线互连。
- 初始目标时钟为 PL 100 MHz；实现后 LUT/BRAM 使用率目标不超过约 70%。
- 先综合单个 RV64 核并记录真实 LUT/FF/BRAM/时序数据。若单核已接近或超过约 15K LUT，应重新评估核配置或更换处理器核。

## 不做的内容

- 不在 RV64 上运行 Linux，不做 MMU、Sv39/Sv48、TLB、Linux 用户态或 SMP。
- 不实现 L3 cache；V1 不实现任何 cache。
- 不实现两个 RV64 之间的硬件缓存一致性。
- 不实现完整 NPU、OpenNPU、FP64 双精度浮点 NPU 或大模型推理软件栈。
- 不要求 V1 完成 DDR 大带宽数据面；如需扩展 AXI4 Full/DMA，先更新需求并重新做资源评审。

## 工作方式

- 修改架构、接口、资源或范围前，先阅读并更新 [项目需求/需求文档.md](项目需求/需求文档.md)。
- 做出阶段性决策或完成里程碑后，更新 [docs/HANDOFF.md](docs/HANDOFF.md)。
- RTL、仿真、PS 端软件、RV64 软件分别放入 `rtl/`、`sim/`、`sw/ps/`、`sw/rv64/`；约束和脚本放入 `constraints/`、`scripts/`。
- 不提交 Vivado/Vitis 的 `build/`、比特流、日志和临时文件。
- 不提交 `~/.dsh`、会话缓存、凭据或任何 API 密钥；跨设备接续使用本文件、交接文档和仓库内容，不依赖聊天缓存。
- 根目录 `README.md` 只介绍工程和目录结构；完整需求放在 `项目需求/`。

## 下一步

1. 选择 RV64 核及具体配置（Rocket Chip、CVA6、其他开源核或自研核；确认是否需要 RV64M/FPU）。
2. 确认实际板卡套餐 A/B/C、DDR 容量和 SD/eMMC/QSPI 启动方式。
3. 只综合一个 RV64 核，记录 LUT、FF、BRAM、DSP 和 100 MHz 时序结果。
4. 跑通 PS Linux、UART 和 AXI4-Lite ID/版本寄存器冒烟测试。
5. 再实现单核启动、邮箱接口，最后扩展第二个核和双核 ping-pong。

## 待确认项

- RV64 处理器核的具体选型和配置；是否启用 RV64M、是否使用软浮点。
- 每核 ITCM/DTCM 容量，初始建议每核 32 KB 代码 + 32 KB 数据。
- PS 到软核的程序加载方式：共享 BRAM 启动、Boot ROM、JTAG Debug Module 或组合方案。
- AXI4-Lite 地址映射、共享 BRAM 容量和中断号。
- V1 是否实现基础中断，还是先只做轮询。
