# 双实例 AXI4-Lite 例化顶层的独立示例时序约束。
# 这不是 PS 主工程的约束集：它只要求 Vivado 按与 PL AXI 时钟相同的 100MHz
# 目标分析示例顶层。没有指定输入/输出延迟，因为该例化顶层引出的是原始调试端口，
# 而不是板级 I/O；真正的 implementation 级 I/O 约束应留给后续 core/板级集成。
create_clock -period 10.000 -name sys_clk [get_ports clk]
