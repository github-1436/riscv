`timescale 1ns/1ps

// 用于 rv64_axil_regs 的自检 AXI4-Lite 主设备测试平台。
// 它只驱动 AXI4-Lite 从接口并观察 core 侧的 status/PC/IRQ 输入，因此测试通过
// 表示寄存器模块本身行为正确，不依赖真实 RV64 软核实现。每个检查都会累加
// "errors"；只有全部检查通过，仿真才正常结束，否则调用 $fatal 报错。
// AXI 信号方向（主机 = 测试平台，从机 = DUT rv64_axil_regs）：
//   主机 -> 从机：AWADDR/AWPROT/AWVALID、WDATA/WSTRB/WVALID、BREADY、
//                 ARADDR/ARPROT/ARVALID、RREADY
//   从机 -> 主机：AWREADY、WREADY、BVALID/BRESP、ARREADY、RVALID/RDATA/RRESP
module tb_rv64_axil_regs;

    logic        clk;
    logic        resetn;

    logic [11:0] awaddr;
    logic [2:0]  awprot;
    logic        awvalid;
    logic        awready;
    logic [31:0] wdata;
    logic [3:0]  wstrb;
    logic        wvalid;
    logic        wready;
    logic [1:0]  bresp;
    logic        bvalid;
    logic        bready;

    logic [11:0] araddr;
    logic [2:0]  arprot;
    logic        arvalid;
    logic        arready;
    logic [31:0] rdata;
    logic [1:0]  rresp;
    logic        rvalid;
    logic        rready;

    logic [31:0] core_pc_i;
    logic [31:0] core_status_i;
    logic [31:0] irq_set_i;
    logic        core_start_o;
    logic        core_halt_o;
    logic        core_reset_o;
    logic [31:0] boot_addr_o;
    logic [31:0] mailbox0_o;
    logic [31:0] mailbox1_o;
    logic [31:0] mailbox2_o;
    logic [31:0] mailbox3_o;
    logic        irq_o;

    logic [31:0] rd;
    integer      errors;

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

    rv64_axil_regs dut (
        .s_axi_aclk    (clk),
        .s_axi_aresetn (resetn),
        .s_axi_awaddr  (awaddr),
        .s_axi_awprot  (awprot),
        .s_axi_awvalid (awvalid),
        .s_axi_awready (awready),
        .s_axi_wdata   (wdata),
        .s_axi_wstrb   (wstrb),
        .s_axi_wvalid  (wvalid),
        .s_axi_wready  (wready),
        .s_axi_bresp   (bresp),
        .s_axi_bvalid  (bvalid),
        .s_axi_bready  (bready),
        .s_axi_araddr  (araddr),
        .s_axi_arprot  (arprot),
        .s_axi_arvalid (arvalid),
        .s_axi_arready (arready),
        .s_axi_rdata   (rdata),
        .s_axi_rresp   (rresp),
        .s_axi_rvalid  (rvalid),
        .s_axi_rready  (rready),
        .core_pc_i     (core_pc_i),
        .core_status_i (core_status_i),
        .irq_set_i     (irq_set_i),
        .core_start_o  (core_start_o),
        .core_halt_o   (core_halt_o),
        .core_reset_o  (core_reset_o),
        .boot_addr_o   (boot_addr_o),
        .mailbox0_o    (mailbox0_o),
        .mailbox1_o    (mailbox1_o),
        .mailbox2_o    (mailbox2_o),
        .mailbox3_o    (mailbox3_o),
        .irq_o         (irq_o)
    );

    // 10ns 周期 = 100MHz，与工程中的 PL 时钟目标一致。
    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 比较完整的 32 位值并打印可读的 PASS/FAIL 行。失败后仍继续执行，
    // 使一次仿真可以同时报告多个寄存器行为错误。
    task automatic expect32(
        input string       name,
        input logic [31:0] got,
        input logic [31:0] expected
    );
        begin
            if (got !== expected) begin
                $display("FAIL %s: got %08h expected %08h at %0t", name, got, expected, $time);
                errors = errors + 1;
            end else begin
                $display("PASS %s: %08h", name, got);
            end
        end
    endtask

    task automatic expect1(
        input string name,
        input logic got,
        input logic expected
    );
        begin
            if (got !== expected) begin
                $display("FAIL %s: got %b expected %b at %0t", name, got, expected, $time);
                errors = errors + 1;
            end else begin
                $display("PASS %s: %b", name, got);
            end
        end
    endtask

    // 完成一次 AXI4-Lite 写事务。
    //   aw_delay / w_delay：对应通道在拉高 VALID 前额外等待的时钟周期数。
    //   正常情况下两者均为 0；测试会故意传入不对称的延迟，以验证从设备能够
    //   独立捕获先到达的 AW 或 W 通道。
    // 等待 BVALID 期间 BREADY 始终保持高电平。任务还会检查 BRESP 是否为 OKAY，
    // 因此每次写操作都隐式验证了响应格式。
    task automatic axil_write(
        input logic [11:0] addr,
        input logic [31:0] data,
        input logic [3:0]  strb,
        input int          aw_delay,
        input int          w_delay
    );
        int   cycles;
        logic aw_done;
        logic w_done;
        begin
            cycles  = 0;
            aw_done = 1'b0;
            w_done  = 1'b0;

            @(negedge clk);
            bready = 1'b1;
            awaddr = addr;
            wdata  = data;
            wstrb  = strb;

            while (!(aw_done && w_done)) begin
                if (!aw_done && (cycles >= aw_delay)) awvalid = 1'b1; else awvalid = 1'b0;
                if (!w_done  && (cycles >= w_delay))  wvalid  = 1'b1; else wvalid  = 1'b0;
                @(posedge clk);
                if (awvalid && awready) aw_done = 1'b1;
                if (wvalid && wready)   w_done  = 1'b1;
                @(negedge clk);
                cycles = cycles + 1;
            end

            awvalid = 1'b0;
            wvalid  = 1'b0;

            while (!bvalid) @(negedge clk);
            if (bresp !== 2'b00) begin
                $display("FAIL write BRESP: got %b expected 00 at %0t", bresp, $time);
                errors = errors + 1;
            end
            @(posedge clk);
            @(negedge clk);
            bready = 1'b0;
        end
    endtask

    // 完成一次 AXI4-Lite 读事务。在 RVALID 为高且 RREADY 握手完成之前采样 RDATA，
    // 并检查 RRESP 必须为 OKAY。
    task automatic axil_read(
        input logic [11:0] addr,
        output logic [31:0] data
    );
        logic ar_done;
        begin
            ar_done = 1'b0;
            @(negedge clk);
            araddr = addr;
            arvalid = 1'b1;
            rready = 1'b1;

            while (!ar_done) begin
                @(posedge clk);
                if (arvalid && arready) ar_done = 1'b1;
                if (!ar_done) @(negedge clk);
            end

            @(negedge clk);
            arvalid = 1'b0;
            while (!rvalid) @(negedge clk);
            if (rresp !== 2'b00) begin
                $display("FAIL read RRESP: got %b expected 00 at %0t", rresp, $time);
                errors = errors + 1;
            end
            data = rdata;
            @(posedge clk);
            @(negedge clk);
            rready = 1'b0;
        end
    endtask

    // 主激励。先保持若干周期复位，使所有寄存器和 AXI 响应触发器获得确定的复位值；
    // 然后在时钟下降沿释放复位，避免仿真中测试平台激励与被测设计发生在同一个边沿。
    initial begin
        resetn = 1'b0;
        awaddr = 12'h000;
        awprot = 3'b000;
        awvalid = 1'b0;
        wdata = 32'h0000_0000;
        wstrb = 4'h0;
        wvalid = 1'b0;
        bready = 1'b0;
        araddr = 12'h000;
        arprot = 3'b000;
        arvalid = 1'b0;
        rready = 1'b0;
        core_pc_i = 32'h0000_0000;
        core_status_i = 32'h0000_0000;
        irq_set_i = 32'h0000_0000;
        errors = 0;

        // 在所有触发器经历多个复位周期后，于非有效时钟边沿释放复位。
        repeat (5) @(posedge clk);
        @(negedge clk);
        resetn = 1'b1;

        // 阶段 1：硬编码标识和只读保护。向 ID/VERSION 写入必须正常完成 AXI 事务，
        // 但参数值应保持不变。
        axil_read(ADDR_ID, rd);
        expect32("ID", rd, 32'h5256_3634);
        axil_read(ADDR_VERSION, rd);
        expect32("VERSION", rd, 32'h0001_0000);
        axil_write(ADDR_ID, 32'hDEAD_BEEF, 4'hF, 0, 0);
        axil_read(ADDR_ID, rd);
        expect32("ID after write (RO)", rd, 32'h5256_3634);
        axil_write(ADDR_VERSION, 32'h1111_2222, 4'hF, 0, 0);
        axil_read(ADDR_VERSION, rd);
        expect32("VERSION after write (RO)", rd, 32'h0001_0000);

        // core 的 STATUS 和 PC 输入在寄存器视图中为只读。
        core_status_i = 32'h0000_0005;
        core_pc_i = 32'h8000_0000;
        axil_read(ADDR_STATUS, rd);
        expect32("STATUS input", rd, 32'h0000_0005);
        axil_read(ADDR_PC, rd);
        expect32("PC input", rd, 32'h8000_0000);
        axil_write(ADDR_STATUS, 32'hFFFF_FFFF, 4'hF, 0, 0);
        axil_write(ADDR_PC, 32'h0000_1234, 4'hF, 0, 0);
        axil_read(ADDR_STATUS, rd);
        expect32("STATUS after write (RO)", rd, 32'h0000_0005);
        axil_read(ADDR_PC, rd);
        expect32("PC after write (RO)", rd, 32'h8000_0000);

        // 阶段 3：CONTROL 由软件写入、由 core 侧读取。检查三个已实现的位，
        // 再验证高位保留位读回为 0。
        axil_write(ADDR_CONTROL, 32'h0000_0007, 4'hF, 0, 0);
        axil_read(ADDR_CONTROL, rd);
        expect32("CONTROL 0x7", rd, 32'h0000_0007);
        expect1("core_start_o", core_start_o, 1'b1);
        expect1("core_halt_o", core_halt_o, 1'b1);
        expect1("core_reset_o", core_reset_o, 1'b1);
        axil_write(ADDR_CONTROL, 32'h0000_0001, 4'hF, 0, 0);
        expect1("core_start_o start-only", core_start_o, 1'b1);
        expect1("core_halt_o start-only", core_halt_o, 1'b0);
        expect1("core_reset_o start-only", core_reset_o, 1'b0);
        axil_write(ADDR_CONTROL, 32'hFFFF_FFF8, 4'hF, 0, 0);
        axil_read(ADDR_CONTROL, rd);
        expect32("CONTROL reserved bits", rd, 32'h0000_0000);

        // BOOT_ADDR 的整字写入和字节选通写入。
        axil_write(ADDR_BOOT_ADDR, 32'h1234_5678, 4'hF, 0, 0);
        axil_read(ADDR_BOOT_ADDR, rd);
        expect32("BOOT_ADDR", rd, 32'h1234_5678);
        expect32("boot_addr_o", boot_addr_o, 32'h1234_5678);
        axil_write(ADDR_BOOT_ADDR, 32'hAABB_CCDD, 4'b0101, 0, 0);
        axil_read(ADDR_BOOT_ADDR, rd);
        expect32("BOOT_ADDR strobes", rd, 32'h12BB_56DD);

        // 邮箱寄存器的读写及其 core 侧输出。
        axil_write(ADDR_MAILBOX0, 32'h1111_1111, 4'hF, 0, 0);
        axil_write(ADDR_MAILBOX1, 32'h2222_2222, 4'hF, 0, 0);
        axil_write(ADDR_MAILBOX2, 32'h3333_3333, 4'hF, 0, 0);
        axil_write(ADDR_MAILBOX3, 32'h4444_4444, 4'hF, 0, 0);
        axil_read(ADDR_MAILBOX0, rd);
        expect32("MAILBOX0", rd, 32'h1111_1111);
        axil_read(ADDR_MAILBOX1, rd);
        expect32("MAILBOX1", rd, 32'h2222_2222);
        axil_read(ADDR_MAILBOX2, rd);
        expect32("MAILBOX2", rd, 32'h3333_3333);
        axil_read(ADDR_MAILBOX3, rd);
        expect32("MAILBOX3", rd, 32'h4444_4444);
        expect32("mailbox0_o", mailbox0_o, 32'h1111_1111);
        expect32("mailbox1_o", mailbox1_o, 32'h2222_2222);
        expect32("mailbox2_o", mailbox2_o, 32'h3333_3333);
        expect32("mailbox3_o", mailbox3_o, 32'h4444_4444);

        // 阶段 6：AXI4-Lite 规范不要求 AWVALID 和 WVALID 同时有效。
        // 分别测试两种先后顺序，以发现没有保持先到通道、只使用当前周期输入的从设备。
        axil_write(ADDR_BOOT_ADDR, 32'hCAFE_BABE, 4'hF, 0, 3);
        axil_read(ADDR_BOOT_ADDR, rd);
        expect32("BOOT_ADDR AW before W", rd, 32'hCAFE_BABE);
        axil_write(ADDR_BOOT_ADDR, 32'h0BAD_F00D, 4'hF, 3, 0);
        axil_read(ADDR_BOOT_ADDR, rd);
        expect32("BOOT_ADDR W before AW", rd, 32'h0BAD_F00D);

        // IRQ：硬件置位、写 1 清除以及中断屏蔽。
        axil_write(ADDR_IRQ_ENABLE, 32'h0000_0001, 4'hF, 0, 0);
        @(negedge clk);
        irq_set_i = 32'h0000_0001;
        @(posedge clk);
        @(negedge clk);
        irq_set_i = 32'h0000_0000;
        axil_read(ADDR_IRQ_STATUS, rd);
        expect32("IRQ_STATUS set", rd, 32'h0000_0001);
        expect1("irq_o set", irq_o, 1'b1);
        axil_write(ADDR_IRQ_STATUS, 32'h0000_0001, 4'hF, 0, 0);
        axil_read(ADDR_IRQ_STATUS, rd);
        expect32("IRQ_STATUS W1C", rd, 32'h0000_0000);
        expect1("irq_o cleared", irq_o, 1'b0);
        axil_write(ADDR_IRQ_ENABLE, 32'h0000_0000, 4'hF, 0, 0);
        @(negedge clk);
        irq_set_i = 32'h0000_0001;
        @(posedge clk);
        @(negedge clk);
        irq_set_i = 32'h0000_0000;
        axil_read(ADDR_IRQ_STATUS, rd);
        expect32("IRQ_STATUS set while masked", rd, 32'h0000_0001);
        expect1("irq_o masked", irq_o, 1'b0);
        axil_write(ADDR_IRQ_STATUS, 32'h0000_0001, 4'hF, 0, 0);
        axil_read(ADDR_IRQ_STATUS, rd);
        expect32("IRQ_STATUS final clear", rd, 32'h0000_0000);

        // 未映射地址读为 0；写入被忽略且不产生总线错误。
        axil_read(12'h100, rd);
        expect32("unmapped read", rd, 32'h0000_0000);
        axil_write(12'h100, 32'hFFFF_FFFF, 4'hF, 0, 0);

        // 只要错误计数非零就让仿真失败，便于 CI 或 make 检测。
        if (errors == 0) begin
            $display("AXIL_REGS_TEST_PASS");
            $finish;
        end else begin
            $fatal(1, "AXIL_REGS_TEST_FAIL errors=%0d", errors);
        end
    end

    // 仿真超时保护：如果 AXI 握手卡死，避免仿真无限运行。
    initial begin
        #2000000;
        $fatal(1, "AXIL_REGS_TEST_TIMEOUT");
    end

endmodule
