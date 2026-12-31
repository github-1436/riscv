# 共享 mailbox 文本例化顶层的独立综合时序约束。
# 该约束只用于检查模块在 100MHz AXI 时钟下的内部时序；
# 它不替代主 PS 工程的时钟/复位约束，也不约束外部 AXI 端口延迟。
create_clock -period 10.000 -name s_axi_aclk [get_ports s_axi_aclk]
