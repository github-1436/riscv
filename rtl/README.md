# RTL 工程结构

本文件描述 `rtl/` 目录的整体工程结构、功能域边界和后续扩展方式。**模块级的功能、寄存器、端口和时序逻辑说明放在各功能域子目录的 README 中**，这里不重复。

## 1. 当前 RTL 目录

```text
rtl/
├── README.md                         # 本文件：RTL 目录级结构说明
├── axil/                             # AXI4-Lite 外设域（已有 RTL）
│   ├── README.md                     # 模块用途、寄存器、端口方向和时序逻辑
│   ├── rv64_axil_regs.sv             # 单核 AXI4-Lite 控制/IRQ 寄存器块（当前含过渡性 MAILBOX）
│   └── rv64_axil_pair_top.sv         # 双实例例化/综合检查顶层
├── memory/                           # 共享 mailbox / memory 域
│   ├── README.md                     # 共享 mailbox PS 侧模块、时序和限制
│   ├── rv64_shared_mailbox.sv        # PS 侧 4KB AXI4-Lite 共享 mailbox 内存窗口
│   └── rv64_shared_mailbox_inst_top.sv # 显式参数化例化/综合检查顶层
└── riscv/                            # RISC-V 域（当前只有结构占位 README）
    ├── README.md
    ├── rv32/                         # RV32 指令集相关模块（占位）
    │   └── README.md
    ├── rv64/                         # RV64 指令集相关模块（占位）
    │   └── README.md
    └── irq/                          # RISC-V 中断相关逻辑（占位）
        └── README.md
```

当前可综合 RTL 包含 `rtl/axil/` 下的两个模块，以及 `rtl/memory/rv64_shared_mailbox.sv`（PS 侧 AXI4-Lite 窗口）。`rtl/riscv/` 及其 `rv32/`、`rv64/`、`irq/` 目前仅用于表达目录分层，不含可综合 RTL；共享 mailbox 的 RV64 访问端口也尚未实现。

## 2. 功能域与分层

| 目录 | 职责 | 当前状态 |
|---|---|---|
| `rtl/axil/` | AXI4-Lite 控制外设，供 PS/主机访问；当前 RTL 含过渡性 per-core MAILBOX，目标移除 | 已有 RTL，已验证 |
| `rtl/riscv/` | RISC-V 软核及其直接相关平台逻辑的总域 | 结构占位，无 RTL |
| `rtl/riscv/rv32/` | RV32 指令集相关的软核封装/模块 | 结构占位，无 RTL |
| `rtl/riscv/rv64/` | RV64 指令集相关的软核封装/模块（V1 第一目标） | 结构占位，无 RTL |
| `rtl/riscv/irq/` | RISC-V 中断控制器/中断汇聚；硬中断和系统级软中断 | 结构占位，无 RTL |
| `rtl/memory/` | 四 CPU 共享 mailbox/BRAM；当前已实现 PS 侧 AXI4-Lite 4KB 窗口，RV64 端口/仲裁待实现 | 已有 PS 侧 RTL，已验证；整体尚未完成 |
| `rtl/system/` | 双核/PS 系统顶层、时钟复位、模块互连（后续建立） | 规划，尚未创建 |

分层规则：

- RISC-V 相关逻辑统一放在 `rtl/riscv/`，并在其下按指令集分 `rv32/`、`rv64/`；中断是 RISC-V 域的一部分，放在 `rtl/riscv/irq/`，**不再单独建立顶层 `rtl/irq/`**。
- AXI4-Lite 外设与 RISC-V 核分域，放在 `rtl/axil/`；软核封装通过端口接入 AXI4-Lite 寄存器块。
- 共享 mailbox/BRAM 放在 `rtl/memory/`；系统顶层如后续需要再建立 `rtl/system/`，不要把互连、软核和中断全部混入一个目录。
- `rtl/memory/` 已存在 PS 侧共享 mailbox；`rtl/system/`、RV64 邮箱访问端口和端口仲裁尚未实现，构建脚本不得假定这些部分已存在。

## 3. 系统级关系（设计目标）

当前 `rtl/axil/` 和 `rtl/memory/` 的 PS 侧模块已实现；下面的软核、RV64 邮箱端口和中断连接是后续集成目标：

```text
                    PS Cortex-A53 / Linux
                            │
                       AXI4-Lite 控制
                            ▼
   ┌──────────────────── AXI Interconnect ────────────────────┐
   │                                                           │
   ▼                                                           ▼
rtl/axil/ 窗口 0                                         rtl/axil/ 窗口 1
   │                                                           │
   ▼                                                           ▼
rtl/riscv/rv64/ RV64 #0 ── 中断 ──  rtl/riscv/irq/  ── 中断 ──  rtl/riscv/rv64/ RV64 #1
   │                                                           │
   └────────────── rtl/memory/ 共享 mailbox / BRAM ─────────────┘
                            │
                  rtl/system/ 顶层集成
```

当前已实现的共享 mailbox 为 PS 侧 AXI4-Lite 4KB 窗口（`0xA000_2000`）；PS 到共享 mailbox 的 AXI4-Lite 连接和 RV64 邮箱端口的目标约束见 [需求文档 4.4 节](../项目需求/需求文档.md)。

职责边界：

- `rtl/axil/`：PS/主机可访问的 AXI4-Lite 寄存器从口；不包含 RV64 核本体和 TCM。
- `rtl/riscv/rv32/`、`rtl/riscv/rv64/`：对应指令集的软核封装和 ISA 相关模块。
- `rtl/riscv/irq/`：RISC-V 硬中断和系统级软中断的汇聚、屏蔽、优先级及应答逻辑。
- `rtl/memory/`：共享 mailbox/BRAM 和必要的存储封装；当前实现 PS 侧 AXI4-Lite 窗口，RV64 端口/仲裁待实现。
- `rtl/system/`：将上述模块与 PS 接口、时钟和复位集成为系统顶层（后续）。

共享 mailbox 的逻辑参与者为 A53 #0、A53 #1、RV64 #0、RV64 #1；A53 双核经同一个 PS AXI4-Lite 邮箱窗口（4KB，地址 `0xA000_2000`）并用 Linux 逻辑通道区分。当前只实现了这个 PS 侧窗口；RV64 双核的独立端口、PS 与 RV64 #0 的防饥饿轮询仲裁、RV64 #1 独立端口以及 doorbell/IRQ 仍待软核选型后实现。默认队列/消息规格和其余约束见 [项目需求/需求文档.md](../项目需求/需求文档.md) 4.4 节。

端序方面，两颗 RV64 固定小端，共享 mailbox 和共享数值数据统一小端；PS 若运行大端 Linux，由 PS 软件访问器转换，PL 不增加双端序桥。详见需求文档 4.3 节和 [rv64 README](riscv/rv64/README.md)。

## 4. 文档约定

- 新增 RTL 使用 SystemVerilog（`.sv`），只使用可综合子集。
- 每个功能域子目录必须有 README，至少说明：
  - 每个文件对应模块的用途；
  - 端口方向、寄存器/接口定义；
  - 时钟、复位、状态更新、输入/输出握手、并发事件优先级等时序逻辑；
  - 与系统其他模块的连接关系、当前状态和限制。
- RTL 根目录 README 只维护整体结构和分层边界，不代替子目录 README 的模块细节。
- 当前模块细节见 [axil/README.md](axil/README.md)、[memory/README.md](memory/README.md)、[riscv/README.md](riscv/README.md)；各 ISA/中断子目录的占位说明也各自位于其 README 中。

## 5. 当前状态

- `rtl/axil/` 已包含可综合 RTL、模块说明和验证记录；`rv64_axil_regs` 已完成定向与随机模块验证并被 PS 主工程例化。当前 RTL 仍包含过渡性 per-core `MAILBOX[0..3]`；目标架构由共享 mailbox 替代并移除。
- `rtl/memory/rv64_shared_mailbox.sv` 已实现 PS 侧 AXI4-Lite 4KB 窗口，并通过 xsim 仿真；RV64 访问端口、端口仲裁和 doorbell/IRQ 尚未实现。
- `rtl/riscv/rv64/`、`rtl/riscv/rv32/`、`rtl/riscv/irq/` 目前只有结构占位 README；RV64 软核选型、ISA 配置和中断实现方案尚未冻结。
- 后续加入 RISC-V RTL 时，应先更新对应子目录 README，再更新本结构表。
