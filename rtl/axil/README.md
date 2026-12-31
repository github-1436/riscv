# AXI4-Lite 外设模块说明

本目录（`rtl/axil/`）只存放 **AXI4-Lite 外设**相关的 SystemVerilog RTL：给每个 RV64 软核准备的控制寄存器块（当前含过渡性 per-core MAILBOX），以及一个双实例例化/综合检查顶层。RV64 软核本体、TCM、共享 mailbox 和中断控制器放在 `rtl/` 的其他子目录中；共享 mailbox 的 PS 侧实现当前位于 `rtl/memory/`，详见 [rtl/README.md](../README.md)。

## 1. 模块一览

| 文件 | 模块 | 作用 | 当前在主工程中的使用方式 |
|---|---|---|---|
| `rv64_axil_regs.sv` | `rv64_axil_regs` | 单个 RV64 软核的 AXI4-Lite 控制、状态和中断寄存器；当前含过渡性 MAILBOX | 封装为自定义 IP，在 PS Block Design 中例化两个实例 |
| `rv64_axil_pair_top.sv` | `rv64_axil_pair_top` | 两个 `rv64_axil_regs` 的文本例化/综合检查顶层 | 独立例化综合用，不在主 PS Block Design 中 |

> 当前 `rtl/` 下**没有 RV64 软核本体、TCM、共享 BRAM/mailbox 实体、中断控制器或 cache/MMU 逻辑**。这些模块在软核选型和后续集成阶段再加入。

> 目标架构中，四 CPU 共享 mailbox 使用独立的 AXI4-Lite 邮箱模块（4KB 窗口，地址 `0xA000_2000`）。其 PS 侧已由 `rtl/memory/rv64_shared_mailbox.sv` 实现；RV64 访问端口、端口仲裁和 doorbell/IRQ 尚未实现。`rv64_axil_regs` 的 per-core `MAILBOX[0..3]` 将被替代并移除；当前 RTL 和测试仍保留过渡性 MAILBOX，迁移尚未完成。

## 2. `rv64_axil_regs`

文件：[rv64_axil_regs.sv](rv64_axil_regs.sv)

### 2.1 功能

`rv64_axil_regs` 是一个 32 位 AXI4-Lite Slave，提供单核控制寄存器组：

- PS/主设备通过 AXI4-Lite 读写寄存器；
- 向软核输出 START/HALT/RESET、BOOT_ADDR、中断信号；当前过渡版本还输出 4 个 per-core MAILBOX，目标版本将移除；
- 从软核接收 PC、STATUS 和 IRQ 事件输入；
- 支持 `WSTRB` 字节选通写；
- 支持读/写反压（VALID 挂起至 READY）；
- 支持 AW 和 W 在不同时钟周期到达；
- 将 `irq_set_i` 作为硬件事件输入，`IRQ_STATUS` 支持写 1 清除（W1C）。

该模块不是 RV64 的指令/数据存储器总线，真正的软核和 TCM 不在此模块内。

### 2.2 参数

| 参数 | 默认值 | 说明 |
|---|---|---|
| `CORE_ID` | `32'h5256_3634` | ID 寄存器读数；默认是 ASCII “RV64” |
| `VERSION` | `32'h0001_0000` | VERSION 寄存器读数 |

### 2.3 寄存器映射

地址窗口为 4KB，只使用低 12 位地址；数据宽度 32 位。

| 偏移 | 名称 | 访问 | 复位值 | 说明 |
|---|---|---|---|---|
| `0x000` | `ID` | 只读 | `CORE_ID` | 核心/寄存器模块标识 |
| `0x004` | `VERSION` | 只读 | `VERSION` | 寄存器接口版本 |
| `0x008` | `CONTROL` | 读写 | 0 | bit0 START、bit1 HALT、bit2 RESET；其他位保留 |
| `0x00C` | `STATUS` | 只读 | — | 来自 `core_status_i`；bit0 running、bit1 halted、bit2 fault 为当前约定，具体由软核定义 |
| `0x010` | `PC` | 只读 | — | 来自 `core_pc_i` |
| `0x014` | `BOOT_ADDR` | 读写 | 0 | 启动地址 |
| `0x020` | `MAILBOX0` | 读写 | 0 | PS 与软核之间的消息寄存器 |
| `0x024` | `MAILBOX1` | 读写 | 0 | 同上 |
| `0x028` | `MAILBOX2` | 读写 | 0 | 同上 |
| `0x02C` | `MAILBOX3` | 读写 | 0 | 同上 |
| `0x030` | `IRQ_STATUS` | 读写/W1C | 0 | 硬件通过 `irq_set_i` 置位；软件写 1 清除；同周期置位优先于清除 |
| `0x034` | `IRQ_ENABLE` | 读写 | 0 | 中断使能 |

> `0x020`–`0x02C` 的 MAILBOX0..3 是当前过渡实现。目标架构中这些寄存器由独立共享 mailbox 替代并移除，对应地址保留；共享 mailbox 使用另一个 4KB AXI4-Lite 窗口。

行为约定：

- `IRQ_STATUS` 支持按位写 1 清除；同一周期内若硬件置位和软件清除同时发生，置位优先，避免丢失新事件。
- `irq_o = |(IRQ_STATUS & IRQ_ENABLE)`，即状态和使能按位与后做归约或。
- `CONTROL[0]=START`、`CONTROL[1]=HALT`、`CONTROL[2]=RESET` 以电平形式输出给软核。
- 未映射地址读为 0、写忽略；只读寄存器写忽略；BRESP/RRESP 恒为 OKAY。
- 写通道支持字节选通；未选通字节保持原值。
- 最多一个未完成写和一个未完成读；AW/W 独立捕获，BVALID/RVALID 在对应 READY 握手前保持。

### 2.4 端口与方向

AXI4-Lite 从机接口（主机 = PS/AXI Interconnect，从机 = 本模块）：

| 方向 | 信号 |
|---|---|
| 主机 → 从机（本模块输入） | `s_axi_awaddr`、`s_axi_awprot`、`s_axi_awvalid`、`s_axi_wdata`、`s_axi_wstrb`、`s_axi_wvalid`、`s_axi_bready`、`s_axi_araddr`、`s_axi_arprot`、`s_axi_arvalid`、`s_axi_rready` |
| 从机 → 主机（本模块输出） | `s_axi_awready`、`s_axi_wready`、`s_axi_bresp`、`s_axi_bvalid`、`s_axi_arready`、`s_axi_rdata`、`s_axi_rresp`、`s_axi_rvalid` |

`AW` 写地址请求由主机发往从机：`AWADDR/AWPROT/AWVALID` 是输入，`AWREADY` 由从机返回。时钟 `s_axi_aclk` 和复位 `s_axi_aresetn` 由系统输入，不属于 AXI 读写请求通道方向。

core 侧信号方向（不是 AXI 主从关系）：

| 方向 | 信号 |
|---|---|
| 软核 → 寄存器模块 | `core_pc_i`、`core_status_i`、`irq_set_i` |
| 寄存器模块 → 软核 | `core_start_o`、`core_halt_o`、`core_reset_o`、`boot_addr_o`、`mailbox0_o`..`mailbox3_o`、`irq_o` |

### 2.5 时序逻辑

**时钟与复位**

- 所有寄存器、pending 标志和 AXI 响应都在 `s_axi_aclk` 上升沿更新。
- `s_axi_aresetn` 为异步低有效复位；复位清空 `aw_pending`、`w_pending`、`BVALID`、`RVALID` 和所有软件可见寄存器。`ID`、`VERSION` 是参数常量，不随复位变化。

**写通道（最多一笔未完成写）**

- `AWREADY = !aw_pending && !BVALID`，`WREADY = !w_pending && !BVALID`。
- 当 `AWVALID && AWREADY` 时，锁存 `s_axi_awaddr` 到 `awaddr_q`，并置 `aw_pending=1`。
- 当 `WVALID && WREADY` 时，锁存 `s_axi_wdata`、`s_axi_wstrb` 到 `wdata_q/wstrb_q`，并置 `w_pending=1`。
- AW 和 W 可以在同一拍或不同拍完成握手。两个 pending 位都有效的下一个时钟沿提交写操作：根据寄存器地址更新可写寄存器，清两个 pending 位，并置 `BVALID=1`。
- `BVALID` 一直保持到 `BVALID && BREADY` 握手；握手后的下一个时钟沿清 `BVALID`。`BRESP` 恒为 OKAY。
- 先到通道的 READY 会因其 pending 位置 1 而拉低，因此后到的另一通道不会覆盖已经锁存的地址或数据。
- 写提交只更新 `WSTRB` 选中的字节；未选通字节保持原值。

**读通道（最多一笔未完成读）**

- `ARREADY = !RVALID`。
- `ARVALID && ARREADY` 握手时，组合读出的寄存器值在上升沿锁存到 `s_axi_rdata`，并置 `RVALID=1`。
- `RVALID` 和 `RDATA` 一直保持到 `RVALID && RREADY` 握手；握手后的下一个时钟沿清 `RVALID`。`RRESP` 恒为 OKAY。
- `RVALID` 挂起期间 `ARREADY` 为低，不接收第二笔读地址。

**IRQ 与寄存器更新时序**

- `IRQ_STATUS` 在每个时钟沿执行：`IRQ_STATUS <= (IRQ_STATUS & ~W1C_CLEAR) | irq_set_i`。其中 `W1C_CLEAR` 只在写地址为 `IRQ_STATUS` 且对应 `WSTRB` 字节有效时生成。
- 同一周期硬件置位和软件 W1C 清除同时发生时，置位优先，避免新事件丢失。
- `IRQ_ENABLE` 在写提交沿更新；`irq_o` 是组合输出 `|(IRQ_STATUS & IRQ_ENABLE)`，不额外打拍。
- `CONTROL` 写提交时只取合并后的低 3 位；其他可写寄存器按字节选通更新。只读或未映射地址不会更新任何状态，但仍会完成 AXI 写响应。

**周期级示例**

| 时钟事件 | 行为 |
|---|---|
| T0 | AW 握手，`aw_pending` 置 1，`AWREADY` 拉低 |
| T1 | W 握手，`w_pending` 置 1；此时两个 pending 均为 1 |
| T2 | 提交写操作，清两个 pending，置 `BVALID=1` |
| T3 | `BREADY=1` 时完成 B 握手，下一沿清 `BVALID` |
| T0（读） | AR 握手，锁存读数据，置 `RVALID=1` |
| T1（读） | `RREADY=1` 时完成 R 握手，下一沿清 `RVALID` |

### 2.6 写寄存器电路图

`merge_strobes` 是纯组合逻辑，对每个字节做一个 MUX2；真正的寄存器写发生在 `always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn)` 中。以 `BOOT_ADDR` 为例，单字节触发器切片如下：

![merge_strobes 单字节触发器切片](../../docs/assets/merge_strobes_register_slice.png)

图中 `LD` 是概念上的加载使能：`LD = aw_pending && w_pending && (awaddr_q == ADDR_BOOT_ADDR)`。RTL 中它由 `if (aw_pending && w_pending)` 和地址 `case` 分支表达，不是单独引出的端口。`LD=1` 时，该字节切片在 `s_axi_aclk` 上升沿采样 `merged[7:0]`；`LD=0` 时保持。`wstrb_q[0]=0` 时，MUX 选回 Q 反馈的旧值；`wstrb_q[0]=1` 时选 `wdata_q[7:0]`。这种同步加载使能加数据选择通常会被综合器推断为带 CE 的 DFF，而不是门控时钟；`s_axi_aresetn` 为异步低有效复位。

32 位寄存器由四个独立的字节切片并行组成，共用同一个加载使能、时钟和异步复位：

![merge_strobes 四字节并行结构](../../docs/assets/merge_strobes_register_4byte.png)

四个字节切片分别由 `wstrb_q[0..3]` 选择是否使用 `wdata_q` 对应字节。所有使用 `merge_strobes` 的可写寄存器在写提交拍执行同一套结构；`CONTROL` 只使用合并结果低 3 位，`IRQ_STATUS` 的 W1C 清除掩码也由 `wstrb_q` 按字节门控。

### 2.7 实现约束

- 使用异步低有效复位；复位时协议状态和软件可见寄存器都清零。
- 使用 SystemVerilog 可综合子集，Vivado 2020.2 综合/仿真已验证。
- 该模块已被封装为 `user:user:rv64_axil_regs:1.0` 自定义 IP。

### 2.8 并发和时钟域注意

- 模块内部只有 `s_axi_aclk` 一个时钟域，没有内部 CDC。`s_axi_aresetn` 的释放应由系统同步到该时钟域，主工程由 `proc_sys_reset_0` 完成同步释放。
- AXI 读、写是两个独立通道。同一周期写某寄存器并读同一寄存器时，读数据锁存的是写沿之前的旧值；协议不保证两个通道的相对顺序，软件不应依赖同周期读写产生的新值。
- `core_pc_i`、`core_status_i`、`irq_set_i` 当前按 `s_axi_aclk` 同步输入使用。当前主工程将它们接 0；接入真实 RV64 时，如果软核使用不同时钟，必须在软核封装内增加 CDC 或同步器，不能直接跨时钟连接。
- 读、写状态机的 pending/BVALID/RVALID 组合逻辑不存在同周期同时置位和清零的路径；反压期间不会接受新的同方向请求。

## 3. `rv64_axil_pair_top`

文件：[rv64_axil_pair_top.sv](rv64_axil_pair_top.sv)

### 3.1 功能

`rv64_axil_pair_top` 是一个用于 RTL 例化/综合检查的顶层：

- 例化两个 `rv64_axil_regs`：`u_rv64_axil_0` 和 `u_rv64_axil_1`；
- 两个实例有独立的 AXI4-Lite 从口 `s0_axi_*` / `s1_axi_*`；
- 两个实例有独立的 core 侧端口 `core0_*` / `core1_*`；
- 两个实例共享 `clk` 和低有效复位 `resetn`，但寄存器状态互不共享；
- `u_rv64_axil_0.CORE_ID = 32'h5256_3634`，`u_rv64_axil_1.CORE_ID = 32'h5256_3635`，便于区分两个窗口。

### 3.2 使用范围

这个顶层是**文本例化示例**，用于：

- 证明两个寄存器模块可以同时例化、编译和综合；
- 作为以后把真正的 RV64 软核接进来的参考端口列表；
- 提供独立综合检查的资源基线。

主 PS Block Design 不使用这个顶层作为顶层；主工程使用两个封装后的 `rv64_axil_regs` IP 实例，通过 AXI Interconnect 连接。独立综合约束为 `constraints/rv64_axil_pair.xdc`，综合结果为 438 LUT、622 FF、0 BRAM、0 DSP。

### 3.3 时序特性

`rv64_axil_pair_top` 本身**没有触发器、状态机或附加时序逻辑**，只是把两个子模块按端口连线。两个实例共享 `clk` 和 `resetn`，但各自维护独立的 AXI pending/valid 状态和寄存器，因此一个窗口的读写不会改变另一个窗口的状态。除子模块内部时序外，该顶层不引入额外时钟周期延迟；系统集成时需要在 Block Design 中为每个 AXI4-Lite 窗口连接正确的时钟和同步复位。

## 4. 当前系统集成关系

PS 工程中的 AXI4-Lite 控制窗口：

```text
PS Cortex-A53（Linux，AXI4-Lite 主机）
        │
   AXI Interconnect
        ├─ 0xA000_0000 窗口 → rv64_axil_0（rv64_axil_regs 实例）
        ├─ 0xA000_1000 窗口 → rv64_axil_1（rv64_axil_regs 实例）
        └─ 0xA000_2000 窗口 → shared_mailbox_0（rv64_shared_mailbox 实例）
```

当前状态：

- 两个 per-core 窗口和共享 mailbox 窗口各 4KB，已在 Vivado 2020.2 主工程中映射；
- 主工程两个 IP 实例目前都使用默认 `CORE_ID = 0x52563634`，软件通过地址区分窗口；
- `core_pc_i`、`core_status_i`、`irq_set_i` 在主工程中暂时接 0；
- 两个实例的 core 控制/IRQ 输出（当前含过渡性 MAILBOX 输出）尚未连接到真实 RV64 软核；
- 当前工程已加入共享 mailbox 的 0xA000_2000 AXI4-Lite 窗口；per-core MAILBOX0..3 仍作为过渡寄存器保留，目标迁移尚未完成；
- 主工程已完成实现/布线时序验证，并已生成 bitstream/XSA；本机产物位于 `build/vivado/riscv_2cg/`，不纳入 Git。

## 5. 验证

| 测试平台 | 内容 | 结果 |
|---|---|---|
| `sim/tb_rv64_axil_regs.sv` | 定向功能测试：寄存器、只读/未映射、WSTRB、AW/W 不同周期、IRQ W1C/屏蔽 | `AXIL_REGS_TEST_PASS` |
| `sim/tb_rv64_axil_regs_stress.sv` | 512 次写/512 次读随机压力、16 地址槽、参考模型、B/R 反压和 AXI4-Lite 协议监视器 | `AXIL_REGS_STRESS_PASS` |

当前测试仍包含过渡性 per-core `MAILBOX[0..3]` 用例；共享 mailbox 接入、旧寄存器移除时，需要同步更新测试平台和期望结果。

详细验证范围、复现命令和未覆盖项见 [模块级验证](../../docs/MODULE_VERIFICATION.md)。

## 6. 计划中的 RTL 模块（尚未实现）

后续在选定 RV64 软核后，建议增加以下模块/接口：

- RV64 软核封装（连接本地 ITCM/DTCM、控制/状态/IRQ 和 AXI4-Lite 寄存器接口）；
- 共享 mailbox 的 RV64 访问端口、PS/RV64 端口仲裁和可选 doorbell/IRQ（PS 侧 4KB AXI4-Lite 窗口已实现，默认队列/消息规格见需求 4.4 节）；
- 双核顶层（将两个软核和 PS 控制窗口连接起来）。

目前这些模块均不在本目录中，不应在文档或构建脚本中假定它们已存在。

## 7. 相关文档

- [RTL 目录索引](../README.md)
- [项目需求文档](../../项目需求/需求文档.md)
- [模块级验证](../../docs/MODULE_VERIFICATION.md)
- [Vivado 工程说明](../../docs/VIVADO.md)
- [PS Linux 测试 PL](../../docs/LINUX_PL_TEST.md)
