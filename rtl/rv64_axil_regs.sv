`timescale 1ns/1ps

// 单核 AXI4-Lite 控制与邮箱寄存器模块。
//
// 寄存器映射（32 位数据，4KB 地址窗口）：
//   0x000 ID          只读  核心标识（"RV64" = 0x5256_3634）
//   0x004 VERSION     只读  寄存器接口版本
//   0x008 CONTROL     读写  bit0 START、bit1 HALT、bit2 RESET
//   0x00C STATUS      只读  来自 core_status_i
//   0x010 PC          只读  来自 core_pc_i
//   0x014 BOOT_ADDR   读写
//   0x020..0x02C      读写  MAILBOX0..MAILBOX3
//   0x030 IRQ_STATUS  写 1 清除；硬件事件通过 irq_set_i 置位
//   0x034 IRQ_ENABLE  读写  中断输出为 |(IRQ_STATUS & IRQ_ENABLE)
//
// AXI4-Lite 从机接口信号方向（主机 = PS/AXI 互连，从机 = 本模块）：
//   主机 -> 从机（本模块输入）：
//     s_axi_awaddr, s_axi_awprot, s_axi_awvalid,
//     s_axi_wdata, s_axi_wstrb, s_axi_wvalid, s_axi_bready,
//     s_axi_araddr, s_axi_arprot, s_axi_arvalid, s_axi_rready
//   从机 -> 主机（本模块输出）：
//     s_axi_awready, s_axi_wready,
//     s_axi_bresp, s_axi_bvalid,
//     s_axi_arready,
//     s_axi_rdata, s_axi_rresp, s_axi_rvalid
//   时钟 s_axi_aclk 和复位 s_axi_aresetn 由系统输入，不属于读写请求通道方向。
//
// core 侧信号方向（相对本寄存器模块，不是 AXI 主从关系）：
//   软核 -> 寄存器模块：core_pc_i, core_status_i, irq_set_i
//   寄存器模块 -> 软核：core_start_o, core_halt_o, core_reset_o,
//                       boot_addr_o, mailbox0_o..mailbox3_o, irq_o
//// 实现说明：
// - 该模块是小型 AXI4-Lite 从设备，不是 RV64 的指令/数据存储总线；
//   真正的软核和 TCM 位于本寄存器模块之外。
// - AXI4-Lite 不要求 AW 和 W 在同一时钟周期到达；本模块分别捕获两个通道，
//   只有地址和数据都到达后才真正提交写操作。
// - 最多同时存在一个未完成写操作和一个未完成读操作。这样无需写缓冲队列，
//   也便于 PS Linux 驱动确定响应顺序。
// - BRESP/RRESP 恒为 OKAY。对只读或未映射地址的写操作会被忽略而不是报总线错误，
//   便于系统启动阶段从软件侧排查问题。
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

    // 按字对齐的寄存器偏移。只译码 s_axi_*addr[11:0]，
    // 因此整个寄存器块恰好占用一个 4KB AXI4-Lite 地址窗口。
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

    // 写通道的保持状态。AW 和 W 独立捕获，在两个 pending 位都有效时一起提交。
    // 寄存后的副本也允许两个通道以任意先后顺序到达。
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
    logic        unused_prot;   // 有意忽略 AXI 保护位

    integer i;

    // 根据 WSTRB 将 32 位写数据合并到旧值。所有可写寄存器都使用同一个合并函数，
    // 避免 PS 侧字节写入时误改其他字节。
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

    // AXIPROT 不使用：该寄存器块没有安全/特权状态。
    // 用异或归约消耗未用输入，避免 lint 警告。
    assign unused_prot = ^{s_axi_awprot, s_axi_arprot};

    // 前一次响应尚未完成时，不再接收新的地址或数据节拍。一个通道被捕获后，
    // 只有另一个通道继续保持 READY，直到写操作提交。这就是本模块单 outstanding
    // 写通道的全部流控逻辑。
    assign s_axi_awready = !aw_pending && !s_axi_bvalid;
    assign s_axi_wready  = !w_pending  && !s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;
    // 读通道：只要已有读响应未完成，ARREADY 立即拉低。
    assign s_axi_arready = !s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;

    // core 侧字段均为电平信号。START/HALT/RESET 由 PS 软件通过 CONTROL 写入，
    // 供后续 RV64 封装使用；STATUS 和 PC 则以只读输入形式反向送回本模块。
    assign core_start_o = control_q[0];
    assign core_halt_o  = control_q[1];
    assign core_reset_o = control_q[2];
    assign boot_addr_o  = boot_addr_q;
    assign mailbox0_o   = mailbox_q[0];
    assign mailbox1_o   = mailbox_q[1];
    assign mailbox2_o   = mailbox_q[2];
    assign mailbox3_o   = mailbox_q[3];
    assign irq_o        = |(irq_status_q & irq_enable_q);

    // 计算 CONTROL 的写后值（只实现低 3 位），并生成 IRQ 的 W1C 清除掩码。
    // 清除掩码必须同时匹配写地址；写其他寄存器时绝不能清除中断位。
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

    // 组合读多路选择器。AR 握手时把结果锁存到 RDATA，使其在 RREADY 到来前保持稳定。
    // 未实现偏移返回 0 而不是 X。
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

    // 主要时序逻辑。使用异步低有效复位，使 PS 在 PL 时钟尚未运行时也能保持本模块复位。
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            // 协议状态和所有软件可见字段复位为 0；ID/VERSION 是参数常量，无需复位。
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
            // 独立捕获 AW/W 通道：先到达的通道会被保持，直到另一通道被接受。
            // 对应的 READY 由 pending 位拉低，因此已捕获的地址或数据不会被覆盖。
            if (s_axi_awvalid && s_axi_awready) begin
                aw_pending <= 1'b1;
                awaddr_q   <= s_axi_awaddr;
            end
            if (s_axi_wvalid && s_axi_wready) begin
                w_pending <= 1'b1;
                wdata_q   <= s_axi_wdata;
                wstrb_q   <= s_axi_wstrb;
            end

            // 地址和数据都到齐后才提交写操作。对只读或未映射地址仍会返回 BVALID，
            // 但 default 分支不会更新任何寄存器。提交时清除两个 pending 位并生成响应，
            // 使下一笔事务不受上一笔影响。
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

            // 更新 IRQ_STATUS：硬件事件是来自软核的电平输入，软件通过写 1 清除指定位。
            // 若同一周期既有置位又有清除，则置位优先，避免确认旧事件时丢失新事件。
            irq_status_q <= (irq_status_q & ~irq_clear_mask) | irq_set_i;

            // 读通道：在 AR 握手时采样 read_data，并保持 RDATA/RVALID 直到 RREADY。
            // 故意不支持在同一周期清除 RVALID 并接收新 AR（RVALID 为高时 ARREADY 为低），
            // 从而避免出现第二个未完成读操作。
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rdata  <= read_data;
                s_axi_rvalid <= 1'b1;
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
