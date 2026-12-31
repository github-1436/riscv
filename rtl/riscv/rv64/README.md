# rv64（占位）

本目录将放置 **RV64 指令集**相关的 RISC-V 软核封装/模块，是 V1 的第一目标。当前为结构占位，没有可综合 RTL。

计划内容：

- RV64 软核本体或软核封装、启动/复位接口；
- 本地 ITCM/DTCM 或软核专用存储接口；
- 与 [`../../axil/rv64_axil_regs.sv`](../../axil/rv64_axil_regs.sv) 相接的 core 侧 PC、STATUS、START/HALT/RESET、BOOT_ADDR 和 IRQ 端口；
- 与 [`../../memory/rv64_shared_mailbox.sv`](../../memory/rv64_shared_mailbox.sv) 相接的 RV64 邮箱访问端口（待实现）；
- 具体 ISA 配置和时序说明。

约束：

- RV64 软核选型（Rocket Chip/CVA6/其他/自研）、RV64M/FPU 等配置尚未冻结。
- RISC-V 中断逻辑放在 [`../irq/`](../irq/README.md)，作为 RISC-V 域的一部分。
- V1 的两颗 RV64 固定小端，共享 mailbox 和共享数值数据统一采用小端字布局；PS 若运行大端 Linux，由 PS 软件处理端序转换。
- 寄存器内字节交换可选地按标准 `Zbb rev8` 实现（标准编码与语义，不修改 GCC）；不增加自定义端序指令，也不在 PL 数据通路增加双端序桥。
- 本目录 README 在加入 RTL 时必须更新，说明每个文件对应模块的用途和时序逻辑。
