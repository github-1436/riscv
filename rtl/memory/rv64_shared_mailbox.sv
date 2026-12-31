`timescale 1ns/1ps

// 四 CPU 共享 mailbox 的 PS 侧 AXI4-Lite 内存窗口（当前阶段实现）。
//
// 当前模块只实现 PS 侧 4KB AXI4-Lite Slave：
//   - 地址：s_axi_awaddr/s_axi_araddr[11:0]，按字寻址 1024 x 32 bit；
//   - 写通道支持 WSTRB 字节选通；
//   - AW/W 可独立到达，B/R 支持反压；
//   - 存储内容不复位，队列初始化由软件负责。
//
// RV64 #0/#1 的访问端口、PS 与 RV64 #0 的 BRAM 端口轮询仲裁、doorbell/IRQ
// 按当前里程碑暂缓，后续在选定软核接口后再加入。本模块不实现硬件队列调度；
// 12 条有向队列、深度 4、8B 消息头和最大 64B payload 由软件协议维护。
module rv64_shared_mailbox #(
    parameter int ADDR_WIDTH = 12,
    parameter int MEM_WORDS = 1024
) (
    input  logic                    s_axi_aclk,
    input  logic                    s_axi_aresetn,

    input  logic [ADDR_WIDTH-1:0]   s_axi_awaddr,
    input  logic [2:0]              s_axi_awprot,
    input  logic                    s_axi_awvalid,
    output logic                    s_axi_awready,
    input  logic [31:0]             s_axi_wdata,
    input  logic [3:0]              s_axi_wstrb,
    input  logic                    s_axi_wvalid,
    output logic                    s_axi_wready,
    output logic [1:0]              s_axi_bresp,
    output logic                    s_axi_bvalid,
    input  logic                    s_axi_bready,

    input  logic [ADDR_WIDTH-1:0]   s_axi_araddr,
    input  logic [2:0]              s_axi_arprot,
    input  logic                    s_axi_arvalid,
    output logic                    s_axi_arready,
    output logic [31:0]             s_axi_rdata,
    output logic [1:0]              s_axi_rresp,
    output logic                    s_axi_rvalid,
    input  logic                    s_axi_rready
);

    // 4KB mailbox 本体。当前只有一个 AXI4-Lite 访问流：一个写端口 + 一个读端口。
    // 不具备复位初始化；复位后内容未知，软件必须先初始化队列后才能使用。
    (* ram_style = "block" *) logic [31:0] mem [0:MEM_WORDS-1];

    logic                    aw_pending;
    logic                    w_pending;
    logic [ADDR_WIDTH-1:0]   awaddr_q;
    logic [31:0]             wdata_q;
    logic [3:0]              wstrb_q;
    logic [31:0]             mem_rdata_q;
    logic                    unused_prot;

    assign unused_prot = ^{s_axi_awprot, s_axi_arprot};

    assign s_axi_awready = !aw_pending && !s_axi_bvalid;
    assign s_axi_wready  = !w_pending  && !s_axi_bvalid;
    assign s_axi_bresp   = 2'b00;
    assign s_axi_arready = !s_axi_rvalid;
    assign s_axi_rresp   = 2'b00;
    assign s_axi_rdata   = mem_rdata_q;

    // AXI4-Lite 写状态机：AW/W 分别捕获，在两个 pending 同时有效后提交写入。
    // 新请求只有在 B 响应完成且两个 pending 均为空时才会被接受。
    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            aw_pending   <= 1'b0;
            w_pending    <= 1'b0;
            awaddr_q     <= '0;
            wdata_q      <= 32'h0000_0000;
            wstrb_q      <= 4'h0;
            s_axi_bvalid <= 1'b0;
        end else begin
            if (s_axi_awvalid && s_axi_awready) begin
                aw_pending <= 1'b1;
                awaddr_q   <= s_axi_awaddr;
            end

            if (s_axi_wvalid && s_axi_wready) begin
                w_pending <= 1'b1;
                wdata_q   <= s_axi_wdata;
                wstrb_q   <= s_axi_wstrb;
            end

            if (aw_pending && w_pending) begin
                aw_pending   <= 1'b0;
                w_pending    <= 1'b0;
                s_axi_bvalid <= 1'b1;
            end

            if (s_axi_bvalid && s_axi_bready) begin
                s_axi_bvalid <= 1'b0;
            end
        end
    end

    // BRAM 写入单独放在无复位的 always_ff 中，避免异步复位过程阻止 Vivado
    // 将 1024 x 32 bit 存储推断为 Block RAM。WSTRB 的四个位分别控制字节写使能。
    always_ff @(posedge s_axi_aclk) begin
        if (aw_pending && w_pending) begin
            if (wstrb_q[0]) mem[awaddr_q[ADDR_WIDTH-1:2]][7:0]   <= wdata_q[7:0];
            if (wstrb_q[1]) mem[awaddr_q[ADDR_WIDTH-1:2]][15:8]  <= wdata_q[15:8];
            if (wstrb_q[2]) mem[awaddr_q[ADDR_WIDTH-1:2]][23:16] <= wdata_q[23:16];
            if (wstrb_q[3]) mem[awaddr_q[ADDR_WIDTH-1:2]][31:24] <= wdata_q[31:24];
        end
    end

    // AXI4-Lite 读状态。AR 握手时读取 BRAM；读响应未完成前 ARREADY 拉低，
    // RDATA 和 RVALID 一直保持到 RREADY 握手。
    always_ff @(posedge s_axi_aclk) begin
        if (s_axi_arvalid && s_axi_arready) begin
            mem_rdata_q <= mem[s_axi_araddr[ADDR_WIDTH-1:2]];
        end
    end

    always_ff @(posedge s_axi_aclk or negedge s_axi_aresetn) begin
        if (!s_axi_aresetn) begin
            s_axi_rvalid <= 1'b0;
        end else begin
            if (s_axi_arvalid && s_axi_arready) begin
                s_axi_rvalid <= 1'b1;
            end else if (s_axi_rvalid && s_axi_rready) begin
                s_axi_rvalid <= 1'b0;
            end
        end
    end

endmodule
