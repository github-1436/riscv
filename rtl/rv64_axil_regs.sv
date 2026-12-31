`timescale 1ns/1ps

// Per-core AXI4-Lite control and mailbox register block.
// Register map (32-bit data, 4 KB window):
//   0x000 ID          RO  core identifier ("RV64" = 0x5256_3634)
//   0x004 VERSION     RO  register interface version
//   0x008 CONTROL     RW  bit0 START, bit1 HALT, bit2 RESET
//   0x00C STATUS      RO  core_status_i
//   0x010 PC          RO  core_pc_i
//   0x014 BOOT_ADDR   RW
//   0x020..0x02C      RW  MAILBOX0..MAILBOX3
//   0x030 IRQ_STATUS  RW1C, hardware events set bits through irq_set_i
//   0x034 IRQ_ENABLE  RW  IRQ output is |(IRQ_STATUS & IRQ_ENABLE)
// Unmapped offsets read as zero and ignore writes. Responses are always OKAY.
module rv64_axil_regs #(
    parameter logic [31:0] CORE_ID = 32'h5256_3634,
    parameter logic [31:0] VERSION = 32'h0001_0000
) (
    input  logic        s_axi_aclk,
    input  logic        s_axi_aresetn,
    input  logic [11:0] s_axi_awaddr,
    input  logic [2:0]  s_axi_awprot,
    input  logic        s_axi_awvalid,
    output logic        s_axi_awready,
    input  logic [31:0] s_axi_wdata,
    input  logic [3:0]  s_axi_wstrb,
    input  logic        s_axi_wvalid,
    output logic        s_axi_wready,
    output logic [1:0]  s_axi_bresp,
    output logic        s_axi_bvalid,
    input  logic        s_axi_bready,
    input  logic [11:0] s_axi_araddr,
    input  logic [2:0]  s_axi_arprot,
    input  logic        s_axi_arvalid,
    output logic        s_axi_arready,
    output logic [31:0] s_axi_rdata,
    output logic [1:0]  s_axi_rresp,
    output logic        s_axi_rvalid,
    input  logic        s_axi_rready,
    input  logic [31:0] core_pc_i,
    input  logic [31:0] core_status_i,
    input  logic [31:0] irq_set_i,
    output logic        core_start_o,
    output logic        core_halt_o,
    output logic        core_reset_o,
    output logic [31:0] boot_addr_o,
    output logic [31:0] mailbox0_o,
    output logic [31:0] mailbox1_o,
    output logic [31:0] mailbox2_o,
    output logic [31:0] mailbox3_o,
    output logic        irq_o
);

    localparam logic [11:0] ADDR_ID         = 12'h000;
    localparam logic [11:0] ADDR_VERSION    = 12'h004;
    localparam logic [11:0] ADDR_CONTROL    = 12'h008;
    localparam logic [11:0] ADDR_STATUS     = 12'h00C;
    localparam logic [11:0] ADDR_PC         = 12'h010;
    localparam logic [11:0] ADDR_BOOT_ADDR  = 12'h014;
    localparam logic [11:0] ADDR_MAILBOX0   = 12'h020;
    localparam logic [11:0] ADDR_MAILBOX1   = 12'h024;
    localparam logic [11:0] ADDR_MAILBOX2   = 12'h028;
    localparam logic [11:0] ADDR_MAILBOX3   = 12'h02C;
    localparam logic [11:0] ADDR_IRQ_STATUS = 12'h030;
    localparam logic [11:0] ADDR_IRQ_ENABLE = 12'h034;

    logic        aw_pending;
    logic        w_pending;
    logic [11:0] awaddr_q;
    logic [31:0] wdata_q;
    logic [3:0]  wstrb_q;
    logic [2:0]  control_q;
    logic [31:0] boot_addr_q;
    logic [31:0] mailbox_q [0:3];
    logic [31:0] irq_status_q;
    logic [31:0] irq_enable_q;
    logic [31:0] irq_clear_mask;
    logic [31:0] control_next;
    logic [31:0] read_data;
    logic        unused_prot;

    integer i;

    function automatic logic [31:0] merge_strobes(
        input logic [31:0] old_value,
        input logic [31:0] new_value,
        input logic [3:0]  strobes
    );
        logic [31:0] merged;
        begin
            merged = old_value;
            if (strobes[0]) merged[7:0]   = new_value[7:0];
            if (strobes[1]) merged[15:8]  = new_value[15:8];
            if (strobes[2]) merged[23:16] = new_value[23:16];
            if (strobes[3]) merged[31:24] = new_value[31:24];
            merge_strobes = merged;
        end
    endfunction

    assign unused_prot = ^{s_axi_awprot, s_axi_arprot};

    assign s_axi_awready = !aw_pending && !s_axi_bvalid;
    assign s_axi_wready  = !w_pending  && !s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_arready = !s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;

    assign core_start_o = control_q[0];
    assign core_halt_o  = control_q[1];
    assign core_reset_o = control_q[2];
    assign boot_addr_o  = boot_addr_q;
    assign mailbox0_o   = mailbox_q[0];
    assign mailbox1_o   = mailbox_q[1];
    assign mailbox2_o   = mailbox_q[2];
    assign mailbox3_o   = mailbox_q[3];
    assign irq_o        = |(irq_status_q & irq_enable_q);

    always_comb begin
        control_next = merge_strobes({29'b0, control_q}, wdata_q, wstrb_q);

        irq_clear_mask = 32'h0000_0000;
        if (aw_pending && w_pending && (awaddr_q == ADDR_IRQ_STATUS)) begin
            if (wstrb_q[0]) irq_clear_mask[7:0]   = wdata_q[7:0];
            if (wstrb_q[1]) irq_clear_mask[15:8]  = wdata_q[15:8];
            if (wstrb_q[2]) irq_clear_mask[23:16] = wdata_q[23:16];
            if (wstrb_q[3]) irq_clear_mask[31:24] = wdata_q[31:24];
        end
    end

    always_comb begin
        read_data = 32'h0000_0000;
        case (s_axi_araddr)
            ADDR_ID:         read_data = CORE_ID;
            ADDR_VERSION:    read_data = VERSION;
            ADDR_CONTROL:    read_data = {29'b0, control_q};
            ADDR_STATUS:     read_data = core_status_i;
            ADDR_PC:         read_data = core_pc_i;
            ADDR_BOOT_ADDR:  read_data = boot_addr_q;
            ADDR_MAILBOX0:   read_data = mailbox_q[0];
            ADDR_MAILBOX1:   read_data = mailbox_q[1];
            ADDR_MAILBOX2:   read_data = mailbox_q[2];
            ADDR_MAILBOX3:   read_data = mailbox_q[3];
            ADDR_IRQ_STATUS: read_data = irq_status_q;
            ADDR_IRQ_ENABLE: read_data = irq_enable_q;
            default:         read_data = 32'h0000_0000;
        endcase
    end

    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            aw_pending    <= 1'b0;
            w_pending     <= 1'b0;
            awaddr_q      <= 12'h000;
            wdata_q       <= 32'h0000_0000;
            wstrb_q       <= 4'h0;
            s_axi_bvalid  <= 1'b0;
            s_axi_rvalid  <= 1'b0;
            s_axi_rdata   <= 32'h0000_0000;
            control_q     <= 3'b000;
            boot_addr_q   <= 32'h0000_0000;
            irq_status_q  <= 32'h0000_0000;
            irq_enable_q  <= 32'h0000_0000;
            for (i = 0; i < 4; i = i + 1) begin
                mailbox_q[i] <= 32'h0000_0000;
            end
        end else begin
            // Independent AW/W channel capture.
            if (s_axi_awvalid && s_axi_awready) begin
                aw_pending <= 1'b1;
                awaddr_q   <= s_axi_awaddr;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                w_pending <= 1'b1;
                wdata_q   <= s_axi_wdata;
                wstrb_q   <= s_axi_wstrb;
            end

            // Apply the write when both write address and write data are held.
            if (aw_pending && w_pending) begin
                case (awaddr_q)
                    ADDR_CONTROL:    control_q    <= control_next[2:0];
                    ADDR_BOOT_ADDR:  boot_addr_q  <= merge_strobes(boot_addr_q, wdata_q, wstrb_q);
                    ADDR_MAILBOX0:   mailbox_q[0] <= merge_strobes(mailbox_q[0], wdata_q, wstrb_q);
                    ADDR_MAILBOX1:   mailbox_q[1] <= merge_strobes(mailbox_q[1], wdata_q, wstrb_q);
                    ADDR_MAILBOX2:   mailbox_q[2] <= merge_strobes(mailbox_q[2], wdata_q, wstrb_q);
                    ADDR_MAILBOX3:   mailbox_q[3] <= merge_strobes(mailbox_q[3], wdata_q, wstrb_q);
                    ADDR_IRQ_ENABLE: irq_enable_q <= merge_strobes(irq_enable_q, wdata_q, wstrb_q);
                    default: ;
                endcase
                aw_pending   <= 1'b0;
                w_pending    <= 1'b0;
                s_axi_bvalid <= 1'b1;
            end

            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end

            // Hardware events set IRQ bits; W1C clears them; set wins on a tie.
            irq_status_q <= (irq_status_q & ~irq_clear_mask) | irq_set_i;

            // Read channel: accept one read, then hold data until RREADY.
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rdata  <= read_data;
                s_axi_rvalid <= 1'b1;
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
