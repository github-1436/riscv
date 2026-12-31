# RISC-V 域

本目录（`rtl/riscv/`）用于放置 RISC-V 软核及其直接相关的平台逻辑。**当前只有结构占位 README，尚未加入可综合的 RISC-V RTL。**

## 子目录

```text
rtl/riscv/
├── README.md        # 本文件
├── rv32/            # RV32 指令集相关模块（占位）
├── rv64/            # RV64 指令集相关模块（占位）
└── irq/             # RISC-V 中断相关逻辑（占位）
```

| 目录 | 职责 | 当前状态 |
|---|---|---|
| `rv32/` | RV32 软核封装及其 ISA 相关逻辑 | 占位，无 RTL |
| `rv64/` | RV64 软核封装及其 ISA 相关逻辑；V1 第一目标 | 占位，无 RTL |
| `irq/` | RISC-V 中断控制器和中断汇聚，包含硬中断及系统级软中断相关逻辑 | 占位，无 RTL |

## 分层约定

- RISC-V 相关逻辑全部放在 `rtl/riscv/` 下；**中断属于 RISC-V 域的一部分**，放在 `rtl/riscv/irq/`，不再单独建顶层 `rtl/irq/`。
- RISC-V 域下按具体指令集划分 `rv32/`、`rv64/`；具体核心配置（例如 RV64I/M/其他扩展、是否带 FPU）写在对应子目录的 README/配置中。
- AXI4-Lite 外设属于独立外设域，放在 `rtl/axil/`，通过端口接入 `rtl/riscv/` 中的软核封装。
- 后续如加入共享 mailbox、TCM 以外存储或系统顶层，再建立 `rtl/memory/`、`rtl/system/`；不要让 RISC-V 核、指令集子模块和中断逻辑混在一个目录。

## 当前状态

- `rv32/`、`rv64/`、`irq/` 目前只包含 README，没有可综合 RTL，构建脚本不应引用不存在的模块。
- RV64 软核选型、硬/软中断方案和 `rv64/irq` 接口尚未冻结。
- AXI4-Lite 侧已实现并验证的模块在 [`../axil/`](../axil/README.md)。
- RTL 整体结构与规划边界见 [`../README.md`](../README.md)。
