# 用 PS Linux 测试 PL AXI4-Lite

## 1. 当前前提

当前 `riscv_2cg` 工程已完成实现/布线（`route_design Complete!`），并已生成 bitstream 和 XSA：

```text
build/vivado/riscv_2cg/riscv_2cg.runs/impl_1/system_wrapper.bit
build/vivado/riscv_2cg/riscv_2cg.xsa
```

它们是本机 `build/` 产物，不纳入 Git；尚未在真实 C 套餐板上启动 Linux 验证。下面第一步是用该 XSA 生成匹配的启动文件。

PS 的 M_AXI_GP0（IP 中为 `M_AXI_HPM0_FPD` 地址空间）、PL0 时钟和复位，需要由与 XSA 匹配的 FSBL/psu_init 配置。不要假设只在原来的米联客 Linux 中加载一个 PL bitstream 就能直接使用本工程的 0xA0000000 地址窗口；建议用新 XSA 重新生成 FSBL/BOOT.BIN（或按米联客流程重建 PetaLinux）后再测。

### 1.1 PS 与 PL 端序约定

- PS 的两个 A53 核运行同一个 Linux 实例，端序由整个 Linux 镜像/用户态 ABI 决定，可配置为小端或大端。
- PL 的两颗 RV64 固定小端；V1 不实现 RISC-V MBE/SBE/UBE 运行时切换，也不在 PL 数据通路增加双端序桥。
- AXI4-Lite 寄存器固定按小端布局。PS 运行大端 Linux 时，由 Linux 软件使用 `readl()/writel()`、`ioread32()/iowrite32()` 或显式 `le32toh()/htole32()` 转换；不要反转 RTL 的 `WSTRB`、地址或寄存器位序。
- 共享 mailbox/共享 BRAM 的数值字统一小端。A53 #0 和 A53 #1 是两个逻辑参与者，通过 Linux per-CPU 逻辑通道共用同一个 PS AXI4-Lite 邮箱窗口；RV64 #0/RV64 #1 各用独立端口。共享 mailbox 的 PS 侧窗口已实现为 `0xA000_2000–0xA000_2FFF`（4KB），RV64 访问端口/仲裁和 doorbell/IRQ 后续实现；目标架构中 per-core AXI4-Lite `MAILBOX[0..3]` 由共享 mailbox 替代并移除，当前仍为过渡性 legacy。
- RV64 的启动镜像和程序数据始终按 RISC-V 小端生成。PS 即使运行大端 Linux，写原始镜像时也应使用字节复制（如 `memcpy_toio()`），不能按大端整字重新排列整个镜像。
- 可选按标准 `Zbb rev8` 扩展实现寄存器内字节交换；不增加自定义指令、不修改 GCC，且它不是端序支持的必要条件。

完整约定见 [项目需求/需求文档.md](../项目需求/需求文档.md) 4.3 节。

## 2. 生成 bitstream/XSA

本机已经生成 bitstream/XSA；如果 RTL 或 Block Design 发生变化，可按以下步骤重建。

1. 用 Vivado 2020.2 打开 `build/vivado/riscv_2cg/riscv_2cg.xpr`。
2. 在 Implementation 完成后执行 **Generate Bitstream**。
3. 在 Vivado 中导出硬件（Export Hardware），勾选 Include Bitstream，得到 XSA。
4. 用该 XSA 生成与当前 PS 配置匹配的 FSBL/BOOT.BIN（或 PetaLinux 镜像），启动 Linux。

命令行重建方式：

```powershell
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\create_project.tcl
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\impl_riscv_2cg.tcl
& 'D:\Xilinx\Vivado\2020.2\bin\vivado.bat' -mode batch -source scripts\vivado\bitstream_riscv_2cg.tcl
```

`impl_riscv_2cg.tcl` 只运行到 `route_design` 并输出时序报告；`bitstream_riscv_2cg.tcl` 完成 `write_bitstream` 并导出 XSA。

## 3. 快速验证：/dev/mem 或 busybox devmem

Linux 启动并且当前 PL 设计已经加载后，先确认寄存器窗口可以访问。当前工程地址：

```text
RV64 #0 控制窗口：0xA000_0000 - 0xA000_0FFF
RV64 #1 控制窗口：0xA000_1000 - 0xA000_1FFF
共享 mailbox AXI4-Lite：0xA000_2000 - 0xA000_2FFF
```

如果系统带有 `busybox devmem` 或独立 `devmem` 工具：

```sh
# ID 和 VERSION：当前两个 AXI4-Lite 实例都使用默认 CORE_ID
busybox devmem 0xA0000000 32     # 期望 0x52563634 ("RV64")
busybox devmem 0xA0000004 32     # 期望 0x00010000
busybox devmem 0xA0001000 32     # 期望 0x52563634
busybox devmem 0xA0001004 32     # 期望 0x00010000

# BOOT_ADDR 写后读回（偏移 0x014）
busybox devmem 0xA0000014 32 0x12345678
busybox devmem 0xA0000014 32     # 期望 0x12345678

# RV64 #1 的 MAILBOX0 写后读回（偏移 0x020）
busybox devmem 0xA0001020 32 0xCAFEBABE
busybox devmem 0xA0001020 32     # 期望 0xCAFEBABE

# 共享 mailbox 的 PS 侧 4KB AXI4-Lite 窗口（当前是 raw memory，还没有软件队列协议）
busybox devmem 0xA0002000 32 0x11223344
busybox devmem 0xA0002000 32     # 期望 0x11223344
```

注意：

- 当前两个寄存器实例的 `CORE_ID` 都是默认值 `0x52563634`，通过控制窗口地址区分；以后如果给第二个实例设置不同 `CORE_ID`，相应调整期望值。
- 只读寄存器（ID、VERSION、STATUS、PC）写入会被忽略；未映射地址读为 0、写被忽略，不会产生总线错误。
- 当前 RV64 软核尚未接入，STATUS/PC 输入和 IRQ 事件输入都接 0，CONTROL/MAILBOX 写入只做寄存器回读，不会控制真实软核；共享 mailbox 窗口当前只提供 PS 侧 raw memory，不包含 RV64 访问端口或队列硬件。
- `/dev/mem` 需要内核启用 `CONFIG_DEVMEM`，并可能受 `CONFIG_STRICT_DEVMEM` 或 `iomem=relaxed` 等启动参数限制。如果 `/dev/mem` 无法映射，改用 UIO。
- 上述 `devmem` 命令默认按小端用户态访问。若 PS 运行大端 Linux，裸 32 位访问会看到字节反转的数值（例如 ID `0x52563634` 会读成 `0x34365652`）；应改用内核驱动中的 `readl()/writel()`，或在用户态显式使用 `le32toh()/htole32()`。RV64 启动镜像仍按 RISC-V 小端字节流写入。
- 上面的 `0xA0001020` MAILBOX0 示例针对当前 RTL 的过渡性 per-core mailbox。共享 mailbox 的 PS 侧 AXI4-Lite 窗口（`0xA000_2000–0xA000_2FFF`）已加入工程；目标迁移完成时 per-core MAILBOX[0..3] 会被移除，相关测试应迁移到共享 mailbox；当前队列由软件按需求 4.4 节维护，硬件尚未实现队列调度。

## 4. 正式方式：设备树 + UIO

UIO 适合后续作为 Linux 用户态驱动接口。当前硬件没有把 IRQ 引出到 PS，因此先验证寄存器映射和轮询读写即可。

建议在设备树/overlay 中增加三个 4KB 节点（节点名可按板级命名调整）：

```dts
/ {
    amba_pl: amba_pl {
        compatible = "simple-bus";
        #address-cells = <2>;
        #size-cells = <2>;
        ranges;

        rv64_axil_0: rv64_axil@a0000000 {
            compatible = "generic-uio";
            reg = <0x0 0xA0000000 0x0 0x1000>;
        };

        rv64_axil_1: rv64_axil@a0001000 {
            compatible = "generic-uio";
            reg = <0x0 0xA0001000 0x0 0x1000>;
        };

        shared_mailbox: mailbox@a0002000 {
            compatible = "generic-uio";
            reg = <0x0 0xA0002000 0x0 0x1000>;
        };
    };
};
```

使用通用 UIO 平台驱动时，需要内核启用：

```text
CONFIG_UIO=y
CONFIG_UIO_PDRV_GENIRQ=y
```

并确保 `uio_pdrv_genirq` 能匹配 `generic-uio`（例如启动参数加 `uio_pdrv_genirq.of_id=generic-uio`）。绑定成功后通常出现 `/dev/uio0`、`/dev/uio1`、`/dev/uio2`（实际编号以枚举结果为准），可用 `/sys/class/uio/uioX/name` 和 `/sys/class/uio/uioX/maps/map0/addr` 核对节点。共享 mailbox 当前是 raw memory，UIO 访问只验证 AXI4-Lite 窗口，不实现队列协议。

用户态映射的核心代码形态：

```c
#include <fcntl.h>
#include <stdint.h>
#include <sys/mman.h>
#include <unistd.h>

int fd = open("/dev/uio0", O_RDWR | O_SYNC);
volatile uint32_t *regs = mmap(NULL, 0x1000, PROT_READ | PROT_WRITE,
                               MAP_SHARED, fd, 0);
uint32_t id = regs[0x000 / 4];        /* 0x52563634 */
regs[0x014 / 4] = 0x12345678;        /* BOOT_ADDR 测试写 */
uint32_t boot = regs[0x014 / 4];     /* 读回应为 0x12345678 */
```

UIO 节点顺序由设备树枚举结果决定；实际操作前用 `/sys/class/uio/uioX/maps/map0/addr` 确认 `0xA0000000` 对应哪个 `uioX`，不要只凭 `/dev/uio0` 的编号判断。

上述 UIO 示例直接解引用 `volatile uint32_t *`，属于裸访问。PS 运行大端 Linux 时不能直接套用：读回值需要 `le32toh()`，写入值需要先 `htole32()`；更稳妥的是改为内核驱动，通过 `readl()/writel()` 访问。`ID=0x52563634` 的验收值不变，但大端裸读会看到 `0x34365652`。

## 5. 验收检查

- [ ] `devmem` 或 UIO 能读到 ID=`0x52563634`、VERSION=`0x00010000`。
- [ ] RV64 #0、RV64 #1 和共享 mailbox 三个 4KB AXI4-Lite 窗口均无总线错误。
- [ ] BOOT_ADDR 和过渡性 per-core MAILBOX0..3 写入后能正确读回。
- [ ] 共享 mailbox 的 `0xA000_2000` 窗口 raw word 写入后能正确读回；队列协议和 RV64 端口验证属于后续阶段。
- [ ] 写只读/未映射地址不导致挂死或异常。
- [ ] 后续接入 RV64 后，再验证 STATUS、PC、CONTROL 和 IRQ。
