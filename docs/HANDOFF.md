# 项目交接状态

更新时间：2026-12-30

本文件用于跨设备或新会话接续项目上下文。它不是 DSH 会话日志；DSH 的完整聊天历史保存在本机 `%USERPROFILE%\.dsh`，不会随仓库上传。新会话应先阅读 [AGENTS.md](../AGENTS.md)、[项目需求/需求文档.md](../项目需求/需求文档.md) 和本文件。

## 1. 当前进展

已完成：

- 建立 8X-2CG 双 RV64 项目目录和 Git 仓库。
- 根 [README.md](../README.md) 记录工程概览与目录结构。
- [项目需求/需求文档.md](../项目需求/需求文档.md) 记录 V1 需求、范围、接口、验收标准、风险和待确认项。
- 根 [AGENTS.md](../AGENTS.md) 记录代理工作约束和当前决策。
- 新增本交接文档。

尚未开始：

- RV64 核选型与单核综合。
- RTL（SystemVerilog）实现。
- Verilator 仿真和测试。
- PS Linux/UIO 驱动及 AXI4-Lite 访问程序。
- RV64 裸机/RTOS 示例程序。
- 双核集成和板级验证。

## 2. 已确定的关键决策

| 项目 | 决策 |
|---|---|
| 目标平台 | 米联客 8X-2CG，XCZU2CG-1SFVC784E |
| Linux 位置 | PS 双核 Cortex-A53 |
| PL 软核 | 两个小型 RV64，裸机或 RTOS |
| RV64 上跑 Linux | 不做 |
| MMU | V1 不做，使用物理地址 |
| cache | V1 不做 L1/L2/L3；本地 TCM/BRAM + 共享 BRAM |
| 软核控制接口 | 每核一个 32-bit AXI4-Lite Slave 窗口 |
| 控制连接 | PS `M_AXI_GP` → AXI Interconnect/SmartConnect → 两个 AXI4-Lite Slave |
| 数据/邮箱 | 共享 BRAM/mailbox；PS 使用非缓存映射 |
| AXI4-Lite 用途 | 只做控制/状态/邮箱/中断，不做取指和数据搬运 |
| 中断 | 先轮询 STATUS，基础通路稳定后再加入 |
| NPU/OpenNPU | V1 不集成；完整 OpenNPU 放不下本板 |
| 语言 | 新增 RTL 和仿真平台使用 SystemVerilog（`.sv`） |
| 目标时钟 | PL 100 MHz |
| 资源目标 | 实现后 LUT/BRAM 使用率约不超过 70% |

## 3. 当前架构草案

```text
                  ┌──────────── Zynq UltraScale+ PS ────────────┐
                  │  双核 Cortex-A53：运行 Linux                 │
                  │  启动/加载/控制/日志/状态查询                │
                  └────────────── M_AXI_GP ─────────────────────┘
                                    │
                                    ▼
                         AXI Interconnect / SmartConnect
                          │              │              │
                 AXI4-Lite ▼     AXI4-Lite ▼     AXI BRAM Controller
                  RV64 #0 控制口   RV64 #1 控制口        │
                  └──────────────┬──────────────┘        ▼
                                 │                  共享 BRAM / mailbox
                                 │
                    ┌────────────┴────────────┐
                    ▼                         ▼
              RV64 #0 本地 TCM          RV64 #1 本地 TCM
              ITCM/DTCM（BRAM）         ITCM/DTCM（BRAM）
```

每核最小寄存器草案：`ID`、`VERSION`、`CONTROL`、`STATUS`、`PC`、`BOOT_ADDR`、`MAILBOX[0..3]`、`IRQ_STATUS`、`IRQ_ENABLE`。详见 [项目需求/需求文档.md](../项目需求/需求文档.md)。

## 4. 目标硬件约束

- XCZU2CG：47,232 LUT、94,464 FF、240 DSP、150 块 BRAM36（5.3 Mb），无 UltraRAM。
- PS：双核 Cortex-A53 1.2 GHz + 双核 Cortex-R5F 500 MHz。
- 无独立 PL DDR4；外部存储访问经由 PS DDR。
- 板卡套餐影响 PS DDR 容量和启动介质：A 套餐约 1 GB、无 QSPI/eMMC；B/C 套餐约 2 GB，存储配置不同。实施前需按实际板卡确认。

## 5. 主要风险

- 若选择 Linux 级 RV64 核，单核资源可能就很大；本板资源不允许两个重型核，应优先小配置并先综合单核。
- 两个 RV64 核加互连可能接近 LUT/BRAM 预算；不得在未做资源评审时加入 cache、L3、NPU 或复杂总线。
- 共享 BRAM 若被缓存，会出现一致性问题；V1 必须保持共享区非缓存。
- 程序加载/调试路径尚未确定；这会直接影响单核启动效率。
- 板卡套餐差异会影响 DDR、启动介质和 PS 配置，需尽早确认。

## 6. 建议的后续顺序

1. 确定 RV64 处理器核的具体实现和配置，并记录选择理由。
2. 确认实际板卡套餐、PS Linux 启动方式。
3. 先用单个 RV64 核做综合评估：记录 LUT/FF/BRAM/DSP、100 MHz 时序和最高可达频率。
4. 完成 PS Linux + AXI4-Lite ID/版本寄存器冒烟。
5. 完成单核启动、控制、状态和邮箱验证。
6. 再实现第二个核，完成双核 ping-pong 和基础中断。
7. 更新需求、验收记录和资源报告；不要直接开始 NPU 集成。

## 7. 跨设备接续方式

推荐流程：

1. 在新设备克隆/拉取仓库。
2. 用 DSH 打开仓库目录作为工作区。
3. 新建会话；DSH 会读取根目录 `AGENTS.md`，再结合本交接文档和需求文档获得项目上下文。
4. 先确认当前选型和资源数据，再继续实现。

注意：

- 仓库不含 DSH 会话缓存、附件、模型上下文或 API 凭据。
- 不要把 `%USERPROFILE%\.dsh` 上传到 GitHub。
- 只有项目决策、代码和文档会随仓库迁移；历史对话需要另外迁移 DSH profile/session 数据，且不应进入公开仓库。
