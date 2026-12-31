# Standalone example timing constraint for the two-instance AXI-Lite wrapper.
# This is not the PS main-project constraint set: it only asks Vivado to analyze
# the example top at the same 100 MHz target as the PL AXI clock. Input/output
# delays are intentionally not specified because this wrapper exposes raw test
# ports rather than board I/O; implementation-level I/O constraints belong to
# the future core/board integration.
create_clock -period 10.000 -name sys_clk [get_ports clk]
