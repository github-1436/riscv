# 共享 mailbox / memory 模块说明

本目录（`rtl/memory/`）用于四 CPU 共享 mailbox、共享 BRAM 和数据缓冲。当前已实现共享 mailbox 的 **PS 侧 AXI4-Lite 4KB 内存窗口**；RV64 访问端口、端口仲裁和 doorbell/IRQ 按当前里程碑暂缓。

## 1. 模块一览

| 文件 | 模块 | 作用 | 当前状态 |
|---|---|---|---|
| `rv64_shared_mailbox.sv` | `rv64_shared_mailbox` | 4 个逻辑 CPU 共享 mailbox 的 PS 侧 AXI4-Lite 内存窗口 | 已实现并验证 PS 侧 AXI4-Lite |
| `rv64_shared_mailbox_inst_top.sv` | `rv64_shared_mailbox_inst_top` | 显式参数化文本例化顶层，用于独立综合和行为级仿真 | 已实现；不是主工程顶层 |

> 当前模块**不包含** RV64 #0/RV64 #1 访问端口、PS 与 RV64 #0 的 BRAM 端口仲裁、硬件队列调度、doorbell 或中断。这些功能在软核选型/接入时再加入。

## 2. `rv64_shared_mailbox`

文件：[rv64_shared_mailbox.sv](rv64_shared_mailbox.sv)

> 目标 IP：`user:user:rv64_shared_mailbox:1.0`。PS 侧已实现地址为 `0xA000_2000`，窗口大小 4KB。

### 2.1 功能

- 32 位、4KB AXI4-Lite Slave。
- 地址使用 `s_axi_awaddr[11:2]` / `s_axi_araddr[11:2]` 选择 1024 个 32 位字，地址低 2 位忽略。
- 写通道支持 `WSTRB` 字节选通；未选通字节保持原值。
- AW 和 W 可独立、不同周期到达。
- 读、写各维护一个未完成事务；BVALID/RVALID 在握手前保持。
- `BRESP`、`RRESP` 恒为 OKAY。
- 存储内容不做复位清零；软件必须先初始化共享 mailbox/队列，再读取使用。
- 当前只提供 PS 侧 AXI4-Lite 一个访问流；12 条有向队列、深度 4、8B 消息头、最大 64B payload 等由软件按需求 4.4 节维护，不在硬件中实现队列调度。

### 2.2 参数

| 参数 | 默认值 | 说明 |
|---|---|---|
| `ADDR_WIDTH` | `12` | AXI4-Lite 字节地址宽度，对应 4KB 窗口 |
| `MEM_WORDS` | `1024` | 32 位存储字数；默认与 `ADDR_WIDTH=12` 匹配 |

### 2.3 端口

- `s_axi_aclk`、`s_axi_aresetn`：PL 时钟和异步低有效复位。
- AXI4-Lite Slave 端口：`s_axi_aw*`、`s_axi_w*`、`s_axi_b*`、`s_axi_ar*`、`s_axi_r*`。
- `s_axi_awprot`、`s_axi_arprot` 当前不使用。
- 当前没有 core 侧端口；后续 RV64 端口不得通过修改 `rv64_axil_regs` 的 per-core MAILBOX 来模拟共享 mailbox。

### 2.4 时序逻辑

**时钟与复位**

- 所有 AXI 协议状态在 `s_axi_aclk` 上升沿更新。
- `s_axi_aresetn` 为异步低有效复位；复位清 `aw_pending`、`w_pending`、`BVALID`、`RVALID`。
- `mem` 不复位；复位后内容未知，必须由软件初始化。

**写通道**

- `AWREADY = !aw_pending && !BVALID`；`WREADY = !w_pending && !BVALID`。
- AW 握手保存地址到 `awaddr_q`；W 握手保存数据/选通到 `wdata_q/wstrb_q`。
- AW/W 两个 pending 同时有效后的下一个时钟沿提交字节写，清 pending 并置 `BVALID`。
- `BVALID` 保持到 `BVALID && BREADY`，随后清除。
- 写入在独立的无复位 `always_ff` 中，保证 Vivado 可把 1024×32 bit 存储推断为 Block RAM。

**读通道**

- `ARREADY = !RVALID`。
- AR 握手时读取 BRAM 到 `RDATA`，并在下一周期置 `RVALID`。
- `RDATA`、`RVALID` 保持到 `RVALID && RREADY`，随后清 `RVALID`。
- 读、写通道可并行存在；读回 BRAM 的旧值/新值语义以当前单写口/读口实现为准，软件应对共享数据结构使用队列协议和内存屏障。

**地址与数据**

- PS 侧地址必须按 32 位对齐；低 2 位不参与字选择。
- 字节地址 `0x000`–`0xFFC` 对应 1024 个字。
- 当前实现不返回总线错误；所有响应为 OKAY。

**并发与特殊场景**

- 模块只有一个时钟 `s_axi_aclk`，没有内部 CDC；`s_axi_aresetn` 的释放应由系统同步到该时钟域，主工程使用 `proc_sys_reset_0`。
- AXI 读、写在同一个周期访问同一字地址时，综合后的 BRAM 写端口为 `READ_FIRST`：读响应返回写入前旧值，写提交在下一周期对新读可见。该行为已由专项仿真验证。
- AXI 读、写是两个独立通道，协议不规定两者的相对顺序；软件队列协议仍必须避免对同一个槽位并发读写，并保持 head/tail 单写者和内存屏障。
- A53 #0/#1 同时访问同一个 PS AXI4-Lite 窗口时，由 Linux 驱动加锁；模块只保证单个 AXI 事务序列，不提供多字原子操作。
- 写状态机在 `aw_pending`/`w_pending` 有效时不接受新的 AW/W；读状态机在 `RVALID` 挂起时不接受新的 AR。这两种组合状态不会形成新的握手。
- 复位清控制状态和 BVALID/RVALID，不初始化 BRAM；未完成的写在复位断言边界不保证被撤销，软件必须在复位后重新初始化队列。

## 3. 验证

测试平台：[sim/tb_rv64_shared_mailbox.sv](../../sim/tb_rv64_shared_mailbox.sv)。测试平台通过 `rv64_shared_mailbox_inst_top` 显式例化被测模块。

Vivado 2020.2 xsim 结果：

```text
INST_PARAMS ADDR_WIDTH=12 MEM_WORDS=1024
SHARED_MAILBOX_COVERAGE writes=538 reads=521 address_slots=16
SHARED_MAILBOX_PASS
```

覆盖项目：

- 整字写读、字节选通写读、零选通写；
- 地址 0x3FC/0xFFC 边界访问；
- AW 先到、W 先到、B 读响应反压和 R 读响应反压；
- 同周期同地址读写：读返回旧值，下一周期新读可见；
- 512 轮随机写读，16 个地址槽覆盖；
- AXI4-Lite 协议监视器：BVALID/RVALID 请求前提、响应恒 OKAY、反压期间握手/数据保持。

### 3.1 显式例化的参数与时序对比

例化顶层固定参数：

```text
ADDR_WIDTH = 12
MEM_WORDS  = 1024
```

与 Block Design 中 `shared_mailbox_0` 的 IP-XCI 参数一致：

```text
PARAM_VALUE.ADDR_WIDTH      = 12
PARAM_VALUE.MEM_WORDS       = 1024
BUSIFPARAM_VALUE.S_AXI.FREQ_HZ = 100000000
```

`scripts/vivado/synth_shared_mailbox.tcl` 使用 `constraints/rv64_shared_mailbox.xdc`（10 ns = 100MHz）对例化顶层做独立综合。结果：

```text
1 × RAMB36E2
8 LUT
50 FF
Setup WNS = +8.895 ns
Pulse width WPWS = +4.457 ns
Hold WHS = -0.059 ns（仅综合阶段估算，50 failing endpoints）
```

该例化顶层只做端口透传，综合阶段的 hold 负值与其他未布局布线示例顶层一样，不作为最终签核。主工程完成 implementation/布线后的结果为 Setup WNS +7.061ns、Hold WHS +0.030ns、Pulse WPWS +3.500ns，全部约束满足；因此 100MHz 例化时序参数正确。直接模块综合结果为 9 LUT、50 FF、1 BRAM36，与例化顶层的结果基本一致。

直接模块独立综合（Vivado 2020.2，`xczu2cg-sfvc784-1-e`）：

```text
1 × RAMB36E2 (1024 × 32 bit)
约 9 LUT、50 FF
```

完整 PS + AXI Interconnect 工程的资源和时序结果见 [docs/HANDOFF.md](../../docs/HANDOFF.md) 与 [docs/VIVADO.md](../../docs/VIVADO.md)。

## 4. RV64 侧后续工作

后续软核选型后增加：

- RV64 #0/RV64 #1 独立访问端口；
- PS AXI4-Lite 桥与 RV64 #0 共享 BRAM 端口的带防饥饿轮询仲裁；
- RV64 #1 独立 BRAM 端口；
- hardware doorbell/中断（如 V1 后续需要）。

在这些功能加入前，共享 mailbox 只能由 PS 侧 AXI4-Lite 测试/使用，不能把它当作已完成的四 CPU 通信硬件。

> 实现差距：当前 PS-only 版本使用 simple dual-port BRAM（A 口写、B 口读），PS AXI4-Lite 的读、写各占一个 BRAM 端口，因此**没有剩余 BRAM 端口**直接接入 RV64。需求 4.4 的最终“PS 与 RV64 #0 共享一个 BRAM 端口、RV64 #1 使用另一个端口”方案，需要先改成 true dual-port BRAM，并把 PS 的读/写通道通过仲裁器汇聚到一个端口，再接 RV64 #0。该重构、RV64 访问端口和端口仲裁尚未实现。
