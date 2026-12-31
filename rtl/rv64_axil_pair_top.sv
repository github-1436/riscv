`timescale 1ns/1ps

// Synthesis and integration example for two per-core AXI4-Lite register blocks.
// Each "sN_axi_*" port is an AXI4-Lite slave window for one RV64 core.
// Core-side inputs/outputs are exposed so the future RV64 core wrappers can be
// connected without changing the AXI4-Lite register semantics.
//
// This is a textual-instantiation wrapper for RTL elaboration/synthesis checks.
// The main PS project uses the same register block as a packaged IP and connects
// the two instances through AXI Interconnect instead of these top-level ports.
// The CORE_ID parameters are deliberately different so software can tell the
// two register banks apart when bringing up two cores.
module rv64_axil_pair_top (
    input  logic        clk,
    input  logic        resetn,

    // AXI4-Lite slave window 0 (future RV64 #0 control)
    input  logic [11:0] s0_axi_awaddr,
    input  logic [2:0]  s0_axi_awprot,
    input  logic        s0_axi_awvalid,
    output logic        s0_axi_awready,
    input  logic [31:0] s0_axi_wdata,
    input  logic [3:0]  s0_axi_wstrb,
    input  logic        s0_axi_wvalid,
    output logic        s0_axi_wready,
    output logic [1:0]  s0_axi_bresp,
    output logic        s0_axi_bvalid,
    input  logic        s0_axi_bready,
    input  logic [11:0] s0_axi_araddr,
    input  logic [2:0]  s0_axi_arprot,
    input  logic        s0_axi_arvalid,
    output logic        s0_axi_arready,
    output logic [31:0] s0_axi_rdata,
    output logic [1:0]  s0_axi_rresp,
    output logic        s0_axi_rvalid,
    input  logic        s0_axi_rready,

    // Core-side 0
    input  logic [31:0] core0_pc_i,
    input  logic [31:0] core0_status_i,
    input  logic [31:0] core0_irq_set_i,
    output logic        core0_start_o,
    output logic        core0_halt_o,
    output logic        core0_reset_o,
    output logic [31:0] core0_boot_addr_o,
    output logic [31:0] core0_mailbox0_o,
    output logic [31:0] core0_mailbox1_o,
    output logic [31:0] core0_mailbox2_o,
    output logic [31:0] core0_mailbox3_o,
    output logic        core0_irq_o,

    // AXI4-Lite slave window 1 (future RV64 #1 control)
    input  logic [11:0] s1_axi_awaddr,
    input  logic [2:0]  s1_axi_awprot,
    input  logic        s1_axi_awvalid,
    output logic        s1_axi_awready,
    input  logic [31:0] s1_axi_wdata,
    input  logic [3:0]  s1_axi_wstrb,
    input  logic        s1_axi_wvalid,
    output logic        s1_axi_wready,
    output logic [1:0]  s1_axi_bresp,
    output logic        s1_axi_bvalid,
    input  logic        s1_axi_bready,
    input  logic [11:0] s1_axi_araddr,
    input  logic [2:0]  s1_axi_arprot,
    input  logic        s1_axi_arvalid,
    output logic        s1_axi_arready,
    output logic [31:0] s1_axi_rdata,
    output logic [1:0]  s1_axi_rresp,
    output logic        s1_axi_rvalid,
    input  logic        s1_axi_rready,

    // Core-side 1
    input  logic [31:0] core1_pc_i,
    input  logic [31:0] core1_status_i,
    input  logic [31:0] core1_irq_set_i,
    output logic        core1_start_o,
    output logic        core1_halt_o,
    output logic        core1_reset_o,
    output logic [31:0] core1_boot_addr_o,
    output logic [31:0] core1_mailbox0_o,
    output logic [31:0] core1_mailbox1_o,
    output logic [31:0] core1_mailbox2_o,
    output logic [31:0] core1_mailbox3_o,
    output logic        core1_irq_o
);

    // Core 0 register window. Only the START/HALT/RESET bits, mailbox values,
    // and IRQ outputs cross into this future soft-core wrapper.
    rv64_axil_regs #(
        .CORE_ID (32'h5256_3634),
        .VERSION (32'h0001_0000)
    ) u_rv64_axil_0 (
        .s_axi_aclk    (clk),
        .s_axi_aresetn (resetn),
        .s_axi_awaddr  (s0_axi_awaddr),
        .s_axi_awprot  (s0_axi_awprot),
        .s_axi_awvalid (s0_axi_awvalid),
        .s_axi_awready (s0_axi_awready),
        .s_axi_wdata   (s0_axi_wdata),
        .s_axi_wstrb   (s0_axi_wstrb),
        .s_axi_wvalid  (s0_axi_wvalid),
        .s_axi_wready  (s0_axi_wready),
        .s_axi_bresp   (s0_axi_bresp),
        .s_axi_bvalid  (s0_axi_bvalid),
        .s_axi_bready  (s0_axi_bready),
        .s_axi_araddr  (s0_axi_araddr),
        .s_axi_arprot  (s0_axi_arprot),
        .s_axi_arvalid (s0_axi_arvalid),
        .s_axi_arready (s0_axi_arready),
        .s_axi_rdata   (s0_axi_rdata),
        .s_axi_rresp   (s0_axi_rresp),
        .s_axi_rvalid  (s0_axi_rvalid),
        .s_axi_rready  (s0_axi_rready),
        .core_pc_i     (core0_pc_i),
        .core_status_i (core0_status_i),
        .irq_set_i     (core0_irq_set_i),
        .core_start_o  (core0_start_o),
        .core_halt_o   (core0_halt_o),
        .core_reset_o  (core0_reset_o),
        .boot_addr_o   (core0_boot_addr_o),
        .mailbox0_o    (core0_mailbox0_o),
        .mailbox1_o    (core0_mailbox1_o),
        .mailbox2_o    (core0_mailbox2_o),
        .mailbox3_o    (core0_mailbox3_o),
        .irq_o         (core0_irq_o)
    );

    // Core 1 register window. It uses its own AXI4-Lite slave ports and core-
    // side signals; there is no shared state with core 0 in this block.
    rv64_axil_regs #(
        .CORE_ID (32'h5256_3635),
        .VERSION (32'h0001_0000)
    ) u_rv64_axil_1 (
        .s_axi_aclk    (clk),
        .s_axi_aresetn (resetn),
        .s_axi_awaddr  (s1_axi_awaddr),
        .s_axi_awprot  (s1_axi_awprot),
        .s_axi_awvalid (s1_axi_awvalid),
        .s_axi_awready (s1_axi_awready),
        .s_axi_wdata   (s1_axi_wdata),
        .s_axi_wstrb   (s1_axi_wstrb),
        .s_axi_wvalid  (s1_axi_wvalid),
        .s_axi_wready  (s1_axi_wready),
        .s_axi_bresp   (s1_axi_bresp),
        .s_axi_bvalid  (s1_axi_bvalid),
        .s_axi_bready  (s1_axi_bready),
        .s_axi_araddr  (s1_axi_araddr),
        .s_axi_arprot  (s1_axi_arprot),
        .s_axi_arvalid (s1_axi_arvalid),
        .s_axi_arready (s1_axi_arready),
        .s_axi_rdata   (s1_axi_rdata),
        .s_axi_rresp   (s1_axi_rresp),
        .s_axi_rvalid  (s1_axi_rvalid),
        .s_axi_rready  (s1_axi_rready),
        .core_pc_i     (core1_pc_i),
        .core_status_i (core1_status_i),
        .irq_set_i     (core1_irq_set_i),
        .core_start_o  (core1_start_o),
        .core_halt_o   (core1_halt_o),
        .core_reset_o  (core1_reset_o),
        .boot_addr_o   (core1_boot_addr_o),
        .mailbox0_o    (core1_mailbox0_o),
        .mailbox1_o    (core1_mailbox1_o),
        .mailbox2_o    (core1_mailbox2_o),
        .mailbox3_o    (core1_mailbox3_o),
        .irq_o         (core1_irq_o)
    );

endmodule
