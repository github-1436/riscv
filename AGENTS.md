# AGENTS.md — 8X-2CG 双 RV64 项目工作说明

本文件是 DSH 工作区指令，供本仓库的新会话或其他设备上的代理快速接续上下文。详细需求见 [项目需求/需求文档.md](项目需求/需求文档.md)，完整交接状态见 [docs/HANDOFF.md](docs/HANDOFF.md)，Vivado 工程说明见 [docs/VIVADO.md](docs/VIVADO.md)。

## 当前阶段

- 需求与方案已形成；Vivado 2020.2 基础工程、AXI4-Lite 寄存器模块和自检测试平台已建立。
- `rtl/axil/rv64_axil_regs.sv` 已通过 xsim 自检测试（ID/版本、读写、字节选通、AW/W 分离、邮箱、IRQ、W1C）。
- 新增随机压力测试 `sim/tb_rv64_axil_regs_stress.sv`：512 次写/512 次读、16 地址槽、随机 AW/W 延迟与 B/R 反压、参考模型和 AXI4-Lite 协议监视器；输出 `AXIL_REGS_STRESS_PASS`。
- 已生成 PS + AXI Interconnect + 两个 per-core AXI4-Lite 控制窗口 + 共享 mailbox AXI4-Lite 窗口的 Vivado 工程：`build/vivado/riscv_2cg/riscv_2cg.xpr`（生成物，不提交）。
- 已生成双实例例化顶层 `rtl/axil/rv64_axil_pair_top.sv` 和综合脚本；Vivado 2020.2 综合通过（0 errors、0 warnings；438 LUT、622 FF、0 BRAM、0 DSP；100MHz setup WNS +8.570ns；synthesis 阶段 hold -0.057ns 待实现阶段收敛）。
- 主 PS + 共享 mailbox 工程已完成综合、opt/place/route，并完成 bitstream 生成和 XSA 导出；后布线时序全部满足（Setup WNS +7.061ns、Hold WHS +0.030ns、Pulse WPWS +3.500ns，0 failing endpoints，无未约束端点）。
- RV64 软核尚未选型/接入；共享 mailbox 的 PS 侧 AXI4-Lite 窗口已实现并通过 xsim；RV64 访问端口/仲裁、doorbell/IRQ、PS Linux/UIO 驱动、四 CPU 通信协议和 per-core MAILBOX 迁移尚未实现。
- V1 不集成 NPU，也不集成 OpenNPU 完整 IP。

## 已确定的硬件与范围

- 开发板：米联客 **8X-2CG C 套餐**，核心器件 **XCZU2CG-1SFVC784E**（Zynq UltraScale+ MPSoC）。
- PS：双核 Cortex-A53，运行 Linux，作为系统主控台；PS DDR4 为 **2GB、64-bit**（4 × 512MB）。
- 板上存储：QSPI Flash、8GB eMMC、SD 卡。
- PL 资源上限：47,232 LUT、94,464 FF、240 DSP、150 块 BRAM36（5.3 Mb），无 UltraRAM，无独立 PL DDR。
- PL 内实现两个小型 **RV64** 软核；V1 只运行裸机或轻量 RTOS。
- RV64 不运行 Linux；Linux 只运行在 PS 的 A53 上。
- V1 不实现 MMU、SMP 和缓存一致性。
- V1 不实现任何 cache（包括 L1/L2/L3）；使用本地 ITCM/DTCM（BRAM）和共享 BRAM mailbox。
- 每个 RV64 提供一个 32-bit AXI4-Lite Slave 控制窗口；PS 的 `M_AXI_GP0`（IP 中映射为 `M_AXI_HPM0_FPD`）经 AXI Interconnect 访问两个 per-core 控制窗口和一个 4KB 共享 mailbox AXI4-Lite 窗口（`0xA000_2000`）。
- 已分配控制窗口：RV64 #0 在 `0xA000_0000`，RV64 #1 在 `0xA000_1000`，每个 4KB。
- AXI4-Lite 只用于控制、状态、共享 mailbox 和中断寄存器；共享 mailbox 只承载控制消息，不作为取指、数据主存或大块数据搬运通道。
- 共享 mailbox 包含 4 个逻辑 CPU 参与者：A53 #0、A53 #1、RV64 #0、RV64 #1。A53 双核属于同一个 Linux SMP 实例，经同一个 PS AXI4-Lite 邮箱窗口访问，由 Linux 软件 per-CPU 逻辑通道区分；RV64 #0/#1 各用独立端口。物理访问端口规划为 3 个，共享邮箱使用共享 BRAM；PS AXI4-Lite 桥默认与 RV64 #0 共享一个 BRAM 端口，采用带防饥饿的轮询仲裁，RV64 #1 使用独立端口。当前只实现 PS 侧窗口；RV64 端口、端口仲裁和 doorbell/IRQ 尚未实现。
- 共享 mailbox 的 V1 通用默认规格：4KB、32-bit、1 块 BRAM36；12 条有向队列，每队列深度 4；每条消息 8B 消息头 + 最大 64B payload（槽位 80B）；队列管理由软件维护，V1 使用轮询，A53 #0/A53 #1 之间默认走 Linux IPC。per-core AXI4-Lite 的 `MAILBOX[0..3]` 由共享 mailbox 替代并移除；当前 RTL 仍保留过渡性寄存器，迁移前标记为 legacy。PS 侧必须使用非缓存映射，V1 不依赖硬件缓存一致性。
- V1 两颗 RV64 固定小端；AXI4-Lite 控制寄存器、共享 mailbox 和共享数值数据统一采用小端 32 位字布局。PS 若运行大端 Linux，由 PS 软件转换；PL 不增加双端序桥。寄存器级字节交换可按标准 `Zbb rev8` 扩展实现（不改 GCC），但不作为端序支持的必要条件，也不增加自定义端序指令。
- 两个软核先实现为独立核心；先采用轮询状态方式验证通信，中断在基础通路稳定后加入。
- PS 需要能够独立复位、启动、暂停和查询每个 RV64，并通过共享区完成程序加载或启动。

## 编码与实现约定

- 新增 RTL 和仿真测试平台使用 **SystemVerilog**（`.sv`），RTL 只使用可综合子集。
- 第三方 RV64 核、Xilinx IP 或厂商生成文件可保留原有语言，但新增顶层、AXI4-Lite 外设、适配层和互连封装必须使用 SystemVerilog。
- AXI 互连、复位、常量、BRAM 控制器等优先使用 Xilinx 标准 IP，不重复手写完整总线互连。
- 当前目标工具为 **Vivado 2020.2**；目标器件 `xczu2cg-sfvc784-1-e`；初始目标时钟为 PL 100 MHz；实现后 LUT/BRAM 使用率目标不超过约 70%。
- 先综合单个 RV64 核并记录真实 LUT/FF/BRAM/时序数据。若单核已接近或超过约 15K LUT，应重新评估核配置或更换处理器核。
- `rv64_axil_regs` 已封装为 Vivado 自定义 IP 并接入 PS AXI 互连；新增核接口时不要破坏已有寄存器语义，除非同步更新需求、RTL、测试平台和文档。目标架构已决定由共享 mailbox 替代 per-core `MAILBOX[0..3]`，迁移时需同时删除旧寄存器并更新 IP、测试和文档；当前 RTL 尚未执行该迁移。

## 当前 AXI4-Lite 寄存器块

- RTL：`rtl/axil/rv64_axil_regs.sv`；测试平台：`sim/tb_rv64_axil_regs.sv`。
- 当前 RTL 寄存器：`ID`、`VERSION`、`CONTROL`、`STATUS`、`PC`、`BOOT_ADDR`、`MAILBOX[0..3]`、`IRQ_STATUS`、`IRQ_ENABLE`。其中 `MAILBOX[0..3]` 是过渡性 per-core 寄存器，目标架构将移除并改由共享 mailbox 的 AXI4-Lite 窗口提供。
- 软件控制位：`CONTROL[0]=START`、`CONTROL[1]=HALT`、`CONTROL[2]=RESET`；`STATUS` 和 `PC` 分别来自软核输入 `core_status_i` / `core_pc_i`。
- 当前工程中两个实例的 `core_pc_i/core_status_i/irq_set_i` 均接 0，软核输出暂未连接；接入 RV64 时需要连接这些端口。
- 复位由 `proc_sys_reset_0` 从 PS `pl_resetn0` 同步到 PL 100 MHz 时钟域。

## 当前共享 mailbox

- RTL：`rtl/memory/rv64_shared_mailbox.sv`；模块文档：`rtl/memory/README.md`；IP：`user:user:rv64_shared_mailbox:1.0`。
- 显式参数化例化顶层：`rtl/memory/rv64_shared_mailbox_inst_top.sv`；独立综合脚本：`scripts/vivado/synth_shared_mailbox.tcl`；约束：`constraints/rv64_shared_mailbox.xdc`。行为仿真已通过该例化顶层检查 `ADDR_WIDTH=12`、`MEM_WORDS=1024`；独立综合为 1 块 RAMB36E2、约 8 LUT、50 FF，100MHz setup WNS +8.895ns（仅综合阶段 hold -0.059ns，不作最终签核）。
- PS 侧窗口：`0xA000_2000`，4KB、32-bit AXI4-Lite；底层为 1024×32 BRAM，独立综合推断 1 块 RAMB36E2。
- 当前只实现 PS 侧 AXI4-Lite 访问；RV64 #0/#1 访问端口、PS/RV64#0 端口仲裁、doorbell/IRQ 尚未实现，必须在接入 RV64 前补上。
- 测试平台：`sim/tb_rv64_shared_mailbox.sv`；xsim 输出 `SHARED_MAILBOX_PASS`，覆盖 538 次写/521 次读、16 个地址槽、字节选通、B/R 反压和同周期同地址读写（READ_FIRST 返回旧值）。
- `rv64_axil_regs` 的 per-core `MAILBOX[0..3]` 仍是过渡实现；共享 mailbox 全部接入后移除并更新 IP、测试和文档。
- 当前 `rv64_shared_mailbox` 为 PS-only simple dual-port 实现：A 写口、B 读口都给了 PS AXI4-Lite；此时不能再直接挂 RV64。后续实现 4.4 节的三主机方案前，必须先改成 true dual-port，并把 PS 的读、写通道仲裁到共享 BRAM 端口。

## 不做的内容

- 不在 RV64 上运行 Linux，不做 MMU、Sv39/Sv48、TLB、Linux 用户态或 SMP。
- 不实现 L3 cache；V1 不实现任何 cache。
- 不实现两个 RV64 之间的硬件缓存一致性。
- 不实现完整 NPU、OpenNPU、FP64 双精度浮点 NPU 或大模型推理软件栈。
- 不要求 V1 完成 DDR 大带宽数据面；如需扩展 AXI4 Full/DMA，先更新需求并重新做资源评审。

## 工作方式

- 修改架构、接口、资源或范围前，先阅读并更新 [项目需求/需求文档.md](项目需求/需求文档.md)。
- 做出阶段性决策或完成里程碑后，更新 [docs/HANDOFF.md](docs/HANDOFF.md)。
- RTL 按功能域分层放入 `rtl/<domain>/`：当前 AXI4-Lite 外设在 `rtl/axil/`；RISC-V 域在 `rtl/riscv/`，其下按指令集分 `rv32/`、`rv64/`，中断属于 RISC-V 域并放在 `rtl/riscv/irq/`，不要另建顶层 `rtl/irq/`。`rtl/README.md` 说明整体 RTL 结构，每个子目录 README 说明本目录模块用途与时序逻辑。仿真、PS 端软件、RV64 软件分别放入 `sim/`、`sw/ps/`、`sw/rv64/`；约束和脚本放入 `constraints/`、`scripts/`。
- 例化综合检查可运行 `scripts/vivado/synth_axil_pair.tcl`；报告在本机 `build/vivado/axil_pair_synth/`，不提交。
- 不提交 Vivado/Vitis 的 `build/`、比特流、日志和临时文件；重新生成工程用 `scripts/vivado/create_project.tcl`。
- 米联客参考工程来源是用户本机的 `D:\私人\Milianke8X-2CG`；不要把该目录整包提交进仓库，只提交有明确用途的预设/脚本。
- 不提交 `~/.dsh`、会话缓存、凭据或任何 API 密钥；跨设备接续使用本文件、交接文档和仓库内容，不依赖聊天缓存。
- `docs/` 下所有文件（包括 PDF 等参考资料）都必须纳入 Git；提交前检查 `git status --short`，不能留下未跟踪的 docs 文件。
- 根目录 `README.md` 只介绍工程和目录结构；完整需求放在 `项目需求/`。

## 下一步

1. 选择 RV64 核及具体配置（Rocket Chip、CVA6、其他开源核或自研核；确认是否需要 RV64M/FPU）。
2. 只综合一个 RV64 核，记录 LUT、FF、BRAM、DSP 和 100 MHz 时序结果。
3. 将第一个软核接入 `rv64_axil_0` 的 `core_pc_i/core_status_i/irq_set_i` 和对应控制输出，并在 PL 本地 BRAM 中完成裸机启动。
4. 使用已生成的 bitstream/XSA 启动 PS Linux；通过 UIO 或 `/dev/mem` 验证 ID/VERSION、`0xA000_2000` 共享 mailbox 的 AXI4-Lite 读写和 IRQ。
5. 再接入第二个软核，补齐 RV64 邮箱访问端口和端口仲裁，完成四 CPU 逻辑参与者共享 mailbox（AXI4-Lite、4KB 默认规格）的双核 ping-pong 和 PS 访问验证，同时执行 per-core MAILBOX 移除迁移；之后才评估 cache/NPU 等扩展。

## 待确认项

- RV64 处理器核的具体选型和配置；是否启用 RV64M、是否使用软浮点。
- 每核 ITCM/DTCM 容量，初始建议每核 32 KB 代码 + 32 KB 数据。
- PS 到软核的程序加载方式：共享 BRAM 启动、Boot ROM、JTAG Debug Module 或组合方案。
- 四 CPU 共享 mailbox 的中断号、RV64 侧访问端口接口和 PS/BRAM 仲裁验证；AXI4-Lite 邮箱窗口已实现为 `0xA000_2000`，V1 默认容量/队列/消息规格已见需求 4.4 节。AXI4-Lite 控制窗口为 `0xA000_0000` / `0xA000_1000`。
- V1 是否实现基础中断，还是先只做轮询。
