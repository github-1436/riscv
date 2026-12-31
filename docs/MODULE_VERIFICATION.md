# 模块级验证

## 1. 验证对象与边界

验证对象是单个 `rv64_axil_regs` 寄存器模块（[rtl/axil/rv64_axil_regs.sv](../rtl/axil/rv64_axil_regs.sv)）。当前目标是验证 AXI4-Lite 从接口、寄存器读写、core 侧控制/状态/过渡性 per-core 邮箱/IRQ 信号，不是验证 RV64 软核算法，也不是板级验证。

当前验证使用 Vivado 2020.2 的 xsim，包含两部分：

- `sim/tb_rv64_axil_regs.sv`：定向自检测试。
- `sim/tb_rv64_axil_regs_stress.sv`：随机压力测试 + AXI4-Lite 协议监视器。

尚未完成的验证：

- RV64 软核本体的功能验证（软核尚未选定/接入）。
- 综合后门级仿真或带 SDF 的时序仿真。
- 形式验证、完整覆盖率收集和上板实测。

> 目标架构中 per-core `MAILBOX[0..3]` 会由四 CPU 共享 mailbox 替代并移除；当前 RTL 和测试仍是迁移前版本。共享 mailbox 实现后，需要删除本节中的 per-core 邮箱用例，并为共享 mailbox 建立独立验证。

## 2. 定向测试

测试平台：[sim/tb_rv64_axil_regs.sv](../sim/tb_rv64_axil_regs.sv)

检查内容：

- 复位后 ID、VERSION 及只读保护。
- CONTROL 的 START/HALT/RESET 位和 core 侧输出。
- BOOT_ADDR 的整字写、字节选通写。
- 当前过渡性 MAILBOX0..3 的读写和输出。
- AW 先到、W 先到两种通道时序。
- IRQ 硬件置位、写 1 清除（W1C）、屏蔽和 `irq_o`。
- 未映射地址读为 0、写被忽略，BRESP/RRESP 为 OKAY。

实际结果：

```text
AXIL_REGS_TEST_PASS
```

## 3. 随机压力测试和协议检查

测试平台：[sim/tb_rv64_axil_regs_stress.sv](../sim/tb_rv64_axil_regs_stress.sv)

压力测试包含 512 轮随机操作，每轮：

1. 从 16 个地址槽中选一个，覆盖全部寄存器、只读寄存器、未映射地址和窗口顶部附近地址；
2. 随机生成 32 位写数据、4 位 WSTRB、AW/W 的 0..3 周期额外延迟、BREADY/RREADY 的 0..2 周期反压延迟；
3. 随机改变 `core_pc_i`、`core_status_i` 输入；
4. 先写后读，用独立的参考模型预测读回值并比较；
5. 检查所有 core 侧输出和 IRQ 输出；
6. 统计地址槽覆盖，最后检查 16 个槽是否全部命中。

实际结果：

```text
STRESS_COVERAGE writes=512 reads=512 address_slots=16
AXIL_REGS_STRESS_PASS
```

协议监视器检查以下规则：

- 只有先完成 AW 和 W 握手，才允许出现 BVALID。
- 只有先完成 AR 握手，才允许出现 RVALID。
- BRESP、RRESP 必须恒为 OKAY。
- BVALID 挂起期间，AWREADY/WREADY 必须保持低；RVALID 挂起期间，ARREADY 必须保持低。
- BREADY 反压期间，BVALID/BRESP 不能自行消失或改变。
- RREADY 反压期间，RVALID/RDATA/RRESP 不能自行消失或改变。
- 本周期内握手标志和响应检查使用测试平台驱动的黄金模型，不依赖 DUT 内部层次。

注意：随机压力阶段把 `irq_set_i` 固定为 0；IRQ 的硬件置位、W1C 和屏蔽由定向测试覆盖，两者合并构成当前模块功能验证范围。

## 4. 复现命令

以下命令适用于本机 Vivado 2020.2 环境（仓库根目录 `C:\Users\lenovo\Documents\riscv`）：

```powershell
$vivadoBin = 'D:\Xilinx\Vivado\2020.2\bin'

# 定向测试
$d = 'C:\Users\lenovo\Documents\riscv\build\xsim\axil_regs'
New-Item -ItemType Directory -Force $d | Out-Null
Set-Location $d
& "$vivadoBin\xvlog.bat" --sv ..\..\..\rtl\axil\rv64_axil_regs.sv ..\..\..\sim\tb_rv64_axil_regs.sv
& "$vivadoBin\xelab.bat" tb_rv64_axil_regs -s tb_axil_sim
& "$vivadoBin\xsim.bat" tb_axil_sim -R

# 随机压力测试
$d = 'C:\Users\lenovo\Documents\riscv\build\xsim\axil_regs_stress'
New-Item -ItemType Directory -Force $d | Out-Null
Set-Location $d
& "$vivadoBin\xvlog.bat" --sv ..\..\..\rtl\axil\rv64_axil_regs.sv ..\..\..\sim\tb_rv64_axil_regs_stress.sv
& "$vivadoBin\xelab.bat" tb_rv64_axil_regs_stress -s tb_axil_stress_sim
& "$vivadoBin\xsim.bat" tb_axil_stress_sim -R
```

预期分别输出 `AXIL_REGS_TEST_PASS` 和 `AXIL_REGS_STRESS_PASS`。

## 5. 后续验证项

1. RV64 软核接入后，把 core 侧状态/PC/中断行为加入模块/子系统验证。
2. 为四 CPU 共享 mailbox（4 个逻辑参与者、AXI4-Lite 4KB 窗口、12 条有向队列、每队列深度 4、8B 消息头 + 最大 64B payload）建立独立测试平台，覆盖 PS 逻辑通道、两个 RV64 端口、满/空/队列回绕和并发访问，并进行随机压力测试。
3. 生成 bitstream/XSA 后按 [LINUX_PL_TEST.md](LINUX_PL_TEST.md) 做 PS Linux 访问验证。
4. 在需要时增加门级仿真、完整覆盖率和形式验证。
