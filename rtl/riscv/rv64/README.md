# rv64（占位）

本目录将放置 **RV64 指令集**相关的 RISC-V 软核封装/模块，是 V1 的第一目标。当前为结构占位，没有可综合 RTL。

计划内容：

- RV64 软核本体或软核封装、启动/复位接口；
- 本地 ITCM/DTCM 或软核专用存储接口；
- 与 [`../../axil/rv64_axil_regs.sv`](../../axil/rv64_axil_regs.sv) 相接的 core 侧 PC、STATUS、START/HALT/RESET、BOOT_ADDR、MAILBOX 和 IRQ 端口；
- 具体 ISA 配置和时序说明。

约束：

- RV64 软核选型（Rocket Chip/CVA6/其他/自研）、RV64M/FPU 等配置尚未冻结。
- RISC-V 中断逻辑放在 [`../irq/`](../irq/README.md)，作为 RISC-V 域的一部分。
- 本目录 README 在加入 RTL 时必须更新，说明每个文件对应模块的用途和时序逻辑。
