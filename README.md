# 8X-2CG 双 RV64 软核工程

本仓库用于开发基于米联客 **8X-2CG**（XCZU2CG，Zynq UltraScale+ MPSoC）的双 RISC-V 软核最小系统。

V1 目标：PS 双核 Cortex-A53 运行 Linux；PL 实现两个小型 RV64 软核，运行裸机/RTOS 程序；每个软核提供 AXI4-Lite 控制与邮箱接口，使用本地 TCM/BRAM 和共享 BRAM 通信。V1 暂不实现 MMU、cache、L3，不集成 NPU/OpenNPU 完整 IP。

完整需求、接口草案、验收标准和风险说明见 [项目需求/需求文档.md](项目需求/需求文档.md)。

## 当前目录

```text
riscv/
├── README.md                 # 工程与目录结构介绍
└── 项目需求/
    └── 需求文档.md            # V1 项目需求基线
```

当前处于需求和方案阶段，RTL、仿真、PS 驱动和软核软件尚未开始实现。

## 规划目录结构

```text
riscv/
├── README.md                 # 工程与目录结构介绍
├── 项目需求/
│   └── 需求文档.md            # 项目需求、范围、验收标准
├── docs/                     # 架构、寄存器、时序、测试与验收报告
├── rtl/                      # SystemVerilog：双 RV64 子系统、AXI4-Lite、TCM、邮箱等
├── sim/                      # SystemVerilog 测试平台、Verilator 仿真与测试用例
├── sw/
│   ├── ps/                   # PS Linux 驱动、UIO 程序和测试工具
│   └── rv64/                 # RV64 裸机/RTOS 示例程序
├── constraints/              # XDC 约束、PS 配置与板卡配置文件
└── scripts/                  # 构建、下载、运行和回归脚本
```

说明：除 `README.md` 和 `项目需求/` 外，其余目录为后续规划，当前尚未创建。

## 目录职责

| 路径 | 职责 | 当前状态 |
|---|---|---|
| `README.md` | 说明工程目标、目录结构和阅读入口 | 已建立 |
| `项目需求/` | 记录项目需求、范围、接口、验收标准和待确认项 | 已建立 |
| `docs/` | 架构设计、寄存器映射、时序分析、测试与验收记录 | 规划 |
| `rtl/` | RV64 子系统、AXI4-Lite 控制接口、本地 TCM、共享邮箱等 | 规划 |
| `sim/` | Verilator 仿真、单核/双核测试平台和回归用例 | 规划 |
| `sw/ps/` | PS 端 Linux 驱动、UIO 访问程序和测试工具 | 规划 |
| `sw/rv64/` | RV64 裸机/RTOS 示例程序 | 规划 |
| `constraints/` | XDC 约束、PS 配置与板卡相关配置文件 | 规划 |
| `scripts/` | 构建、下载、运行、资源检查和回归脚本 | 规划 |

## 文档入口

- [项目需求文档](项目需求/需求文档.md)：V1 目标、硬件资源约束、AXI4-Lite 寄存器草案、双核架构、存储与缓存策略、验收标准、风险与待确认项。
- README：仅负责工程概览和目录结构说明。

## 工程约定

- 根目录 README 介绍工程与目录结构，完整需求放入 `项目需求/`。
- RTL、仿真、PS 端软件和 RV64 软件分别放置在对应目录，避免源码与生成物混放。
- 新增 RTL 与仿真测试平台使用 SystemVerilog（`.sv`）；RTL 只使用可综合子集。第三方 IP 可保留原语言，但新增顶层、AXI4-Lite 外设、适配层和互连封装使用 SystemVerilog。
- Vivado/Vitis 生成的 `build/`、比特流、日志和临时文件不应提交到仓库。
- 任何引入 MMU、cache、L3 或 NPU 的设计变更，都需要先在需求文档中更新范围并重新做资源评审。
