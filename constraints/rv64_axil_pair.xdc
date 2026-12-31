# 100 MHz example clock for the standalone AXI4-Lite pair synthesis run.
create_clock -period 10.000 -name sys_clk [get_ports clk]
