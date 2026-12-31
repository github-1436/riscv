# 项目交接状态

更新时间：2026-12-31

本文件用于跨设备或新会话接续项目上下文。它不是 DSH 会话日志；DSH 的完整聊天历史保存在本机 `%USERPROFILE%\.dsh`，不会随仓库上传。新会话应先阅读 [AGENTS.md](../AGENTS.md)、[项目需求/需求文档.md](../项目需求/需求文档.md) 和本文件。

## 1. 当前进展

已完成：

- 建立 8X-2CG 双 RV64 项目目录和 Git 仓库；根 [README.md](../README.md) 记录目录结构。
- [项目需求/需求文档.md](../项目需求/需求文档.md) 记录 V1 需求、范围、寄存器、验收标准、风险和待确认项。
- 根 [AGENTS.md](../AGENTS.md) 记录代理工作约束和当前决策。
- 在 `rtl/axil/rv64_axil_regs.sv` 实现单核 AXI4-Lite 控制/状态/邮箱/中断寄存器块。
- 在 `sim/tb_rv64_axil_regs.sv` 编写定向自检测试平台；Vivado 2020.2 xsim 测试通过（`AXIL_REGS_TEST_PASS`）。
- 新增 `sim/tb_rv64_axil_regs_stress.sv`：512 次写/512 次读随机压力、16 地址槽覆盖、参考模型比较、B/R 反压和 AXI4-Lite 协议监视器；xsim 通过（`AXIL_REGS_STRESS_PASS`）。
- 新增 [docs/MODULE_VERIFICATION.md](../docs/MODULE_VERIFICATION.md) 和 [docs/LINUX_PL_TEST.md](../docs/LINUX_PL_TEST.md)，记录模块验证范围和 PS Linux 测 PL 的步骤；`docs/` 下所有文件（包括 AXI4 总线 PDF）均已纳入 Git。
- RTL 目录已按功能域分层：`rtl/README.md` 描述整体 RTL 结构与规划边界，AXI4-Lite 模块在 `rtl/axil/`，共享 mailbox 的 PS 侧模块在 `rtl/memory/`，并分别维护模块 README。
- `rtl/riscv/` 已建立 RISC-V 域结构占位：按指令集分 `rv32/`、`rv64/`，中断放在 `rtl/riscv/irq/`，明确中断属于 RISC-V 域；目前这些目录只有 README，没有可综合 RTL。
- 从本机米联客 8X-2CG SDK 基础工程提取 PS 预设，保存为 `scripts/vivado/milianke8x2cg_zynq_cfg.tcl`；目标板为 C 套餐，PS DDR 调整为 2GB/64-bit。
- 用 `scripts/vivado/create_project.tcl` 生成 Vivado 2020.2 基础工程：`build/vivado/riscv_2cg/riscv_2cg.xpr`；Block Design 校验通过，目标已生成。
- 新增双实例例化顶层 `rtl/axil/rv64_axil_pair_top.sv`、约束 `constraints/rv64_axil_pair.xdc` 和综合脚本 `scripts/vivado/synth_axil_pair.tcl`；Vivado 2020.2 综合该顶层通过。
- 主 PS 工程（含第三个共享 mailbox 窗口）已运行 Vivado 2020.2 综合、opt/place/route（`route_design Complete!`）；后布线时序全部满足：Setup WNS +7.061ns、Hold WHS +0.030ns、Pulse WPWS +3.500ns，0 failing endpoints，无未约束端点。实现时序脚本为 `scripts/vivado/impl_riscv_2cg.tcl`。
- [docs/VIVADO.md](../docs/VIVADO.md) 记录工程生成指令、当前工程组成、例化综合、后布线时序结果和已知告警。
- 共享 mailbox 的 PS 侧 RTL `rtl/memory/rv64_shared_mailbox.sv` 已实现：4KB、32-bit AXI4-Lite、1024×32 BRAM；xsim 通过（`SHARED_MAILBOX_PASS`，538 次写/521 次读，16 个地址槽）；同周期同地址读写专项测试确认 READ_FIRST 返回旧值；单模块 out-of-context 综合为 1 块 RAMB36E2、约 9 LUT、50 FF。IP `user:user:rv64_shared_mailbox:1.0` 已加入工程并映射到 `0xA000_2000`。
- 新增显式参数化例化顶层 `rtl/memory/rv64_shared_mailbox_inst_top.sv`、约束 `constraints/rv64_shared_mailbox.xdc` 和独立综合脚本 `scripts/vivado/synth_shared_mailbox.tcl`。行为仿真通过该例化顶层并打印 `INST_PARAMS ADDR_WIDTH=12 MEM_WORDS=1024`；独立综合为 1 块 RAMB36E2、约 8 LUT、50 FF，100MHz setup WNS +8.895ns、Pulse +4.457ns；仅综合阶段 hold WHS -0.059ns 不作最终签核。Block Design 的 IP-XCI 参数确认 `ADDR_WIDTH=12`、`MEM_WORDS=1024`、`S_AXI.FREQ_HZ=100000000`。
- 已生成 bitstream 和 XSA：`build/vivado/riscv_2cg/riscv_2cg.runs/impl_1/system_wrapper.bit`（5,568,786 bytes）和 `build/vivado/riscv_2cg/riscv_2cg.xsa`（796,429 bytes，内含 `riscv_2cg.bit`）。二者为本机 `build/` 产物，不纳入 Git；生成脚本为 `scripts/vivado/bitstream_riscv_2cg.tcl`。
- 需求文档已冻结四 CPU 共享 mailbox 方案：PS 侧 AXI4-Lite 4KB 窗口已实现（`0xA000_2000`），RV64 两个独立访问端口/3 个物理端口规划；1 块 BRAM36；默认 12 条有向队列、每队列深度 4、8B 消息头 + 最大 64B payload；队列由软件维护，A53 #0/A53 #1 之间默认走 Linux IPC。per-core `MAILBOX[0..3]` 目标移除，当前 RTL 仅保留为过渡实现。

尚未开始/尚未集成：

- RV64 核选型与单核综合。
- 共享 mailbox 当前只用 simple dual-port BRAM 的写口/读口服务 PS，两个 BRAM 端口都已被占用；后续接入 RV64 #0/#1 前必须重构为 true dual-port，并把 PS AXI4-Lite 读、写通道汇聚到共享端口后做端口仲裁。
- 两个 RV64 实际 RTL 接入、启动和复位链路。
- PS Linux/UIO 驱动和 AXI4-Lite 访问程序。
- RV64 #0/#1 共享 mailbox 访问端口、端口仲裁、doorbell/IRQ、四 CPU 通信协议，以及 per-core `MAILBOX[0..3]` 移除迁移。
- RV64 裸机/RTOS 示例程序。
- PS Linux 启动与板级验证。

## 2. 已确定的关键决策

| 项目 | 决策 |
|---|---|
| 目标平台 | 米联客 8X-2CG **C 套餐**，XCZU2CG-1SFVC784E |
| PS DDR | 2GB DDR4、64-bit（4×512MB）；工程中已按 C 套餐覆盖 Milianke 预设 |
| 板上存储 | QSPI Flash、8GB eMMC、SD 卡 |
| Linux 位置 | PS 双核 Cortex-A53 |
| PL 软核 | 两个小型 RV64，裸机或 RTOS |
| RV64 上跑 Linux | 不做 |
| MMU | V1 不做，使用物理地址 |
| cache | V1 不做 L1/L2/L3；本地 TCM/BRAM + 共享 BRAM |
| 软核控制接口 | 每核一个 32-bit AXI4-Lite Slave 窗口 |
| 控制连接 | PS `M_AXI_GP0`（IP 中映射为 `M_AXI_HPM0_FPD`）→ AXI Interconnect → 两个 per-core AXI4-Lite 控制 Slave + 一个共享 mailbox AXI4-Lite Slave |
| 控制窗口地址 | RV64 #0：`0xA000_0000`；RV64 #1：`0xA000_1000`；共享 mailbox：`0xA000_2000`；每个 4KB |
| 复位 | PS `pl_resetn0` 经 `proc_sys_reset_0` 同步到 100 MHz PL 时钟域 |
| 数据/邮箱 | 共享 mailbox：AXI4-Lite 4KB 窗口（`0xA000_2000`，PS 侧已实现）；共享程序/数据 BRAM；PS 使用非缓存映射 |
| 共享 mailbox 参与者 | 4 个逻辑 CPU：A53 #0、A53 #1、RV64 #0、RV64 #1 |
| 共享 mailbox 访问端口 | 物理端口规划 3 个：PS AXI4-Lite（A53 双核共用）+ RV64 #0/RV64 #1 各自独立端口；当前只实现 PS 侧端口，RV64 端口/仲裁待实现；A53 双核由 Linux per-CPU 逻辑通道区分 |
| 共享 mailbox 默认规格 | 4KB、32-bit、1 块 BRAM36；12 条有向队列、每队列深度 4；8B 消息头 + 最大 64B payload（80B 槽位）；软件维护队列，V1 轮询；A53 #0/A53 #1 默认 Linux IPC |
| 共享 mailbox 仲裁 | PS AXI4-Lite 桥默认与 RV64 #0 共享 BRAM 端口，带防饥饿的轮询仲裁；RV64 #1 使用独立端口；PS 可由 AXI4-Lite READY 反压等待 |
| per-core MAILBOX | 目标由共享 mailbox 替代并移除；当前 RTL 仍保留过渡性 `MAILBOX[0..3]`，迁移待实现 |
| RV64 端序 | 两颗 RV64 固定小端；AXI4-Lite、共享 mailbox 和共享数值数据统一小端；PS 若运行大端 Linux，由其软件访问器转换；PL 不增加双端序桥 |
| PS 端序 | A53 双核运行同一个 Linux，可小端或大端；A53 #0/#1 由 Linux 逻辑通道区分；PS 大端时由其软件转换 AXI4-Lite、共享 mailbox 和数值结果 |
| 字节交换扩展 | 可选按标准 `Zbb rev8` 实现；不增加自定义指令、不修改 GCC，不作为端序支持的必要条件 |
| AXI4-Lite 用途 | 只做控制/状态/中断和共享 mailbox 控制消息，不做取指、主存或大块数据搬运 |
| 中断 | 先轮询 STATUS，基础通路稳定后再加入 |
| NPU/OpenNPU | V1 不集成；完整 OpenNPU 放不下本板 |
| 语言 | 新增 RTL 和仿真平台使用 SystemVerilog（`.sv`） |
| 工具链 | Vivado 2020.2，器件 `xczu2cg-sfvc784-1-e` |
| 目标时钟 | PL 100 MHz |
| 资源目标 | 实现后 LUT/BRAM 使用率约不超过 70% |

## 3. 当前工程组成

生成工程：`build/vivado/riscv_2cg/riscv_2cg.xpr`（`build/` 已加入 `.gitignore`，不提交）。

Block Design `system` 包含：

- `zynq_ultra_ps_e_0`：米联客 PS 预设；C 套餐 DDR 2GB/64-bit；`M_AXI_HPM0_FPD` 使能，PL0 为 100 MHz。
- `axi_ic`：1 主 3 从 AXI Interconnect，连接 PS GP0 到两个控制从口和一个共享 mailbox 从口。
- `rv64_axil_0`、`rv64_axil_1`：自定义 IP `user:user:rv64_axil_regs:1.0`，分别映射到 `0xA000_0000` 和 `0xA000_1000`。
- `shared_mailbox_0`：自定义 IP `user:user:rv64_shared_mailbox:1.0`，映射到 `0xA000_2000`；当前只实现 PS 侧 4KB AXI4-Lite 窗口。
- `proc_sys_reset_0`：同步 PS 复位；`zero32/zero1/one1` 提供未接软核时的输入常量和复位锁定。
- 两个寄存器实例的 `core_pc_i`、`core_status_i`、`irq_set_i` 当前接 0；`core_*_o` 输出尚未接软核。
- 当前 RTL 仍保留过渡性 per-core `MAILBOX[0..3]`；共享 mailbox 的 AXI4-Lite 窗口已加入当前 Block Design。

当前架构：

```text
PS Cortex-A53 (Linux)
   └─ M_AXI_HPM0_FPD (GP0, 32-bit)
          │
      AXI Interconnect
       ├─ AXI4-Lite → rv64_axil_0 (0xA000_0000)
       ├─ AXI4-Lite → rv64_axil_1 (0xA000_1000)
       └─ AXI4-Lite → shared_mailbox_0 (0xA000_2000)
```

`rv64_axil_regs` 当前已实现：ID/版本、CONTROL、STATUS、PC、BOOT_ADDR、过渡性 MAILBOX[0..3]、IRQ_STATUS（W1C）、IRQ_ENABLE；Control 位为 START/HALT/RESET（bit0/1/2），RX 输入为 `core_pc_i`/`core_status_i`，IRQ 事件输入为 `irq_set_i`。共享 mailbox 接入时移除 MAILBOX[0..3]；详见需求文档。`rv64_shared_mailbox` 当前已实现 PS 侧 4KB AXI4-Lite 窗口，RV64 访问端口/仲裁和 doorbell/IRQ 未实现。

## 4. 目标硬件约束

- XCZU2CG：47,232 LUT、94,464 FF、240 DSP、150 块 BRAM36（5.3 Mb），无 UltraRAM。
- PS：双核 Cortex-A53 1.2 GHz + 双核 Cortex-R5F 500 MHz。
- C 套餐 PS DDR4：2GB、64-bit；独立 PL DDR4 不支持，外部存储经由 PS DDR。
- 板上存储：QSPI Flash、8GB eMMC、SD 卡。
- PL 可用时钟输入 100 MHz；本工程 PS PL0 输出设为 100 MHz。

## 5. 已运行验证

- AXI4-Lite 寄存器模块使用 Vivado 2020.2 xsim 编译、elaborate、运行自检，结果为 `AXIL_REGS_TEST_PASS`。
- 当前测试覆盖：复位后 ID/VERSION、只读保护、CONTROL 输出、BOOT_ADDR 字节选通、4 个过渡性 per-core 邮箱寄存器、AW 先到/W 先到、IRQ 置位/W1C/屏蔽、未映射地址；共享 mailbox 接入后需迁移这些邮箱测试。
- 随机压力测试覆盖：512 次写 + 512 次读、16 个地址槽、0~15 的随机 WSTRB、AW/W 0..3 周期延迟、B/R 0..2 周期反压、随机 core 状态/PC；与独立参考模型比较，协议监视器无失败。
- 共享 mailbox PS 侧测试 `sim/tb_rv64_shared_mailbox.sv` 通过：538 次写、521 次读、16 个地址槽，`SHARED_MAILBOX_PASS`；同周期同地址读写测试确认读回旧值、下一周期新读可见；单模块 out-of-context 综合为 1 块 RAMB36E2、约 9 LUT、50 FF。
- Vivado 2020.2 已成功重新生成 PS Block Design（Milianke 2021.1 生成脚本去除版本检查后，使用 2020.2 内置的 `zynq_ultra_ps_e:3.3`）。
- Block Design 校验和目标生成成功；已知告警包括 AWUSER/ARUSER 宽度提示和自定义 IP 封装时“SystemVerilog top 未完全支持”的提示，均未阻塞生成。
- 双实例例化顶层 `rv64_axil_pair_top` 使用 Vivado 2020.2 在 `xczu2cg-sfvc784-1-e` 上综合通过：0 errors/0 warnings；438 LUT、622 FF、0 BRAM、0 DSP；100MHz setup WNS +8.570ns；synthesis 阶段 hold WHS -0.057ns（这是仅综合、未布局布线的估算值，不作为最终时序签核；主工程后布线时序另见下条）。
- 综合报告位于本机 `build/vivado/axil_pair_synth/`（不提交）。
- 主 PS + AXI4-Lite + 共享 mailbox 工程 `riscv_2cg` 已完成实现/布线到 `route_design`；后布线时序满足：Setup WNS +7.061ns / TNS 0、Hold WHS +0.030ns / THS 0、Pulse WPWS +3.500ns / TPWS 0，0 failing endpoints，3770 setup/hold 端点全部通过；check_timing 无未约束内部端点、无未约束输入/输出；时钟交互 `clk_pl_0 -> clk_pl_0` 为 Clean。资源 1012 LUT、1485 FF、1 BRAM36、0 DSP。
- 主工程时序报告位于本机 `build/vivado/riscv_2cg/timing_reports/`（不提交）。

尚未运行：

- PS Linux 启动、UIO/devmem 访问、上板 AXI4-Lite 测试。

## 6. 主要风险

- 若选择 Linux 级 RV64 核，单核资源可能就很大；本板资源不允许两个重型核，应优先小配置并先综合单核。
- 两个 RV64 核加互连可能接近 LUT/BRAM 预算；不得在未做资源评审时加入 cache、L3、NPU 或复杂总线。
- 共享 BRAM 若被缓存，会出现一致性问题；V1 必须保持共享区非缓存。
- 程序加载/调试路径尚未确定；这会直接影响单核启动效率。
- C 套餐 DDR 2GB/64-bit 是依据硬件手册对米联客 A/B 预设做的覆盖；尚未在真实 C 板上用 bitstream 验证 DDR，首次上板前需确认 DDR 参数和启动流程。
- Milianke 预设中存在 eMMC/QSPI 等 C 套餐相关配置，但原基础预设仍有 32-bit/1GB DDR 设置；本工程只应通过脚本覆盖，不要直接修改 vendor 预设。

## 7. 建议的后续顺序

1. 确定 RV64 处理器核的具体实现和配置，并记录选择理由。
2. 先综合单个 RV64 核：记录 LUT/FF/BRAM/DSP、100 MHz 时序和最高可达频率。
3. 将第一个软核控制/状态/PC/IRQ 端口接入 `rv64_axil_0`，完成本地 BRAM 裸机启动。
4. 使用已生成的 bitstream/XSA 启动 PS Linux，并通过 UIO 或 `/dev/mem` 验证两个 per-core 控制窗口和 `0xA000_2000` 共享 mailbox 窗口。
5. 接入第二个 RV64，完成四 CPU 共享 mailbox（AXI4-Lite、4KB 默认规格）、双核 ping-pong、基础中断，并移除过渡性 per-core MAILBOX。
6. 再考虑共享程序/数据 BRAM、DMA/数据通路和后续扩展；不要直接开始 NPU。

## 8. 跨设备接续方式

推荐流程：

1. 在新设备克隆/拉取仓库并安装 Vivado 2020.2。
2. 在仓库根目录运行 `scripts/vivado/create_project.tcl` 重新生成工程；`build/` 不随 Git 迁移。
3. 用 Vivado 打开工程，或直接运行仿真/综合流程。
4. 新开 DSH 会话；DSH 会读取根目录 `AGENTS.md`，再结合本交接文档和需求文档获得项目上下文。

注意：

- 仓库不含 DSH 会话缓存、附件、模型上下文或 API 凭据。
- 不要把 `%USERPROFILE%\.dsh` 上传到 GitHub。
- 只有项目决策、代码和文档会随仓库迁移；历史对话需要另外迁移 DSH profile/session 数据，且不应进入公开仓库。
