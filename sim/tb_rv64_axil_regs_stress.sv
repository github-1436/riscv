`timescale 1ns/1ps

// rv64_axil_regs 的随机压力测试平台。
// 除逐项功能检查外，本平台还包含一个 AXI4-Lite 协议监视器（见本文件末尾），
// 检查 BVALID/RVALID 是否有对应的 AW/W/AR 请求、BRESP/RRESP 是否始终为 OKAY，
// 以及在 BVALID/RVALID 挂起期间从机是否停止接收新的同方向请求。
module tb_rv64_axil_regs_stress;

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
    integer      write_count;
    integer      read_count;
    integer      cov [0:15];
    integer      i;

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

    // 参考模型：与 RTL 保持相同的寄存器语义，用于随机读回比较。
    logic [2:0]  model_control;
    logic [31:0] model_boot_addr;
    logic [31:0] model_mailbox [0:3];
    logic [31:0] model_irq_enable;
    logic [31:0] model_irq_status;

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

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // 参考模型的字节写合并规则，与 RTL 中 merge_strobes 完全一致。
    function automatic logic [31:0] merge_bytes(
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
            merge_bytes = merged;
        end
    endfunction

    // 参考模型的读数据。STATUS/PC 来自随机驱动的 core 侧输入。
    function automatic logic [31:0] model_read(input logic [11:0] addr);
        begin
            case (addr)
                ADDR_ID:         model_read = 32'h5256_3634;
                ADDR_VERSION:    model_read = 32'h0001_0000;
                ADDR_CONTROL:    model_read = {29'b0, model_control};
                ADDR_STATUS:     model_read = core_status_i;
                ADDR_PC:         model_read = core_pc_i;
                ADDR_BOOT_ADDR:  model_read = model_boot_addr;
                ADDR_MAILBOX0:   model_read = model_mailbox[0];
                ADDR_MAILBOX1:   model_read = model_mailbox[1];
                ADDR_MAILBOX2:   model_read = model_mailbox[2];
                ADDR_MAILBOX3:   model_read = model_mailbox[3];
                ADDR_IRQ_STATUS: model_read = model_irq_status;
                ADDR_IRQ_ENABLE: model_read = model_irq_enable;
                default:         model_read = 32'h0000_0000;
            endcase
        end
    endfunction

    // 参考模型的写操作：只读/未映射地址不更新模型，保留与 RTL 一致的 RAZ/WI 语义。
    task automatic model_write(
        input logic [11:0] addr,
        input logic [31:0] data,
        input logic [3:0]  strb
    );
        logic [31:0] temp;
        begin
            case (addr)
                ADDR_CONTROL: begin
                    temp = merge_bytes({29'b0, model_control}, data, strb);
                    model_control = temp[2:0];
                end
                ADDR_BOOT_ADDR:  model_boot_addr = merge_bytes(model_boot_addr, data, strb);
                ADDR_MAILBOX0:   model_mailbox[0] = merge_bytes(model_mailbox[0], data, strb);
                ADDR_MAILBOX1:   model_mailbox[1] = merge_bytes(model_mailbox[1], data, strb);
                ADDR_MAILBOX2:   model_mailbox[2] = merge_bytes(model_mailbox[2], data, strb);
                ADDR_MAILBOX3:   model_mailbox[3] = merge_bytes(model_mailbox[3], data, strb);
                ADDR_IRQ_ENABLE: model_irq_enable = merge_bytes(model_irq_enable, data, strb);
                // IRQ_STATUS 在本压力测试中不产生硬件事件，保持 0。
                default: ;
            endcase
        end
    endtask

    // 检查所有从寄存器模块输出的 core 侧信号是否与参考模型一致。
    task automatic check_outputs;
        begin
            if (core_start_o !== model_control[0]) begin
                $display("FAIL core_start_o got=%b exp=%b at %0t", core_start_o, model_control[0], $time);
                errors = errors + 1;
            end
            if (core_halt_o !== model_control[1]) begin
                $display("FAIL core_halt_o got=%b exp=%b at %0t", core_halt_o, model_control[1], $time);
                errors = errors + 1;
            end
            if (core_reset_o !== model_control[2]) begin
                $display("FAIL core_reset_o got=%b exp=%b at %0t", core_reset_o, model_control[2], $time);
                errors = errors + 1;
            end
            if (boot_addr_o !== model_boot_addr) begin
                $display("FAIL boot_addr_o got=%08h exp=%08h at %0t", boot_addr_o, model_boot_addr, $time);
                errors = errors + 1;
            end
            if (mailbox0_o !== model_mailbox[0]) begin
                $display("FAIL mailbox0_o got=%08h exp=%08h at %0t", mailbox0_o, model_mailbox[0], $time);
                errors = errors + 1;
            end
            if (mailbox1_o !== model_mailbox[1]) begin
                $display("FAIL mailbox1_o got=%08h exp=%08h at %0t", mailbox1_o, model_mailbox[1], $time);
                errors = errors + 1;
            end
            if (mailbox2_o !== model_mailbox[2]) begin
                $display("FAIL mailbox2_o got=%08h exp=%08h at %0t", mailbox2_o, model_mailbox[2], $time);
                errors = errors + 1;
            end
            if (mailbox3_o !== model_mailbox[3]) begin
                $display("FAIL mailbox3_o got=%08h exp=%08h at %0t", mailbox3_o, model_mailbox[3], $time);
                errors = errors + 1;
            end
            if (irq_o !== |(model_irq_status & model_irq_enable)) begin
                $display("FAIL irq_o got=%b exp=%b at %0t", irq_o, |(model_irq_status & model_irq_enable), $time);
                errors = errors + 1;
            end
        end
    endtask

    // 完成一次 AXI4-Lite 写事务。aw_delay/w_delay 可制造 AW/W 先后到达；
    // bready_delay 用来验证 BVALID/BRESP 在 BREADY 反压期间保持稳定。
    task automatic axil_write(
        input logic [11:0] addr,
        input logic [31:0] data,
        input logic [3:0]  strb,
        input int          aw_delay,
        input int          w_delay,
        input int          bready_delay
    );
        int          cycles;
        logic        aw_done;
        logic        w_done;
        logic [1:0]  saved_bresp;
        begin
            cycles = 0;
            aw_done = 1'b0;
            w_done = 1'b0;
            bready = 1'b0;

            @(negedge clk);
            awaddr = addr;
            wdata  = data;
            wstrb  = strb;

            while (!(aw_done && w_done)) begin
                awvalid = !aw_done && (cycles >= aw_delay);
                wvalid  = !w_done  && (cycles >= w_delay);
                @(posedge clk);
                if (awvalid && awready) aw_done = 1'b1;
                if (wvalid && wready)   w_done  = 1'b1;
                @(negedge clk);
                cycles = cycles + 1;
            end

            awvalid = 1'b0;
            wvalid  = 1'b0;

            while (!bvalid) @(negedge clk);
            saved_bresp = bresp;

            // 保持 BREADY 为低，验证 BVALID/BRESP 不会在没有握手时自行消失或改变。
            repeat (bready_delay) begin
                @(negedge clk);
                if (!bvalid) begin
                    $display("FAIL BVALID dropped during backpressure at %0t", $time);
                    errors = errors + 1;
                end
                if (bresp !== saved_bresp) begin
                    $display("FAIL BRESP changed during backpressure at %0t", $time);
                    errors = errors + 1;
                end
            end

            bready = 1'b1;
            @(posedge clk);
            @(negedge clk);
            bready = 1'b0;
        end
    endtask

    // 完成一次 AXI4-Lite 读事务。RREADY 延迟期间验证 RVALID/RDATA/RRESP 保持稳定。
    task automatic axil_read(
        input  logic [11:0] addr,
        output logic [31:0] data,
        input  int          rready_delay
    );
        logic        ar_done;
        logic [31:0] saved_rdata;
        logic [1:0]  saved_rresp;
        begin
            ar_done = 1'b0;
            rready = 1'b0;

            @(negedge clk);
            araddr = addr;
            arvalid = 1'b1;

            while (!ar_done) begin
                @(posedge clk);
                if (arvalid && arready) ar_done = 1'b1;
                if (!ar_done) @(negedge clk);
            end

            @(negedge clk);
            arvalid = 1'b0;
            while (!rvalid) @(negedge clk);
            saved_rdata = rdata;
            saved_rresp = rresp;

            // RREADY 为低时，RVALID/RDATA/RRESP 必须保持；这里让每笔读都经过反压。
            repeat (rready_delay) begin
                @(negedge clk);
                if (!rvalid) begin
                    $display("FAIL RVALID dropped during backpressure at %0t", $time);
                    errors = errors + 1;
                end
                if (rdata !== saved_rdata) begin
                    $display("FAIL RDATA changed during backpressure at %0t", $time);
                    errors = errors + 1;
                end
                if (rresp !== saved_rresp) begin
                    $display("FAIL RRESP changed during backpressure at %0t", $time);
                    errors = errors + 1;
                end
            end

            data = saved_rdata;
            rready = 1'b1;
            @(posedge clk);
            @(negedge clk);
            rready = 1'b0;
        end
    endtask

    // 16 个测试地址，覆盖全部寄存器、只读寄存器、未映射地址和窗口末尾附近地址。
    function automatic logic [11:0] test_addr(input int idx);
        begin
            case (idx)
                0:  test_addr = ADDR_ID;
                1:  test_addr = ADDR_VERSION;
                2:  test_addr = ADDR_CONTROL;
                3:  test_addr = ADDR_STATUS;
                4:  test_addr = ADDR_PC;
                5:  test_addr = ADDR_BOOT_ADDR;
                6:  test_addr = ADDR_MAILBOX0;
                7:  test_addr = ADDR_MAILBOX1;
                8:  test_addr = ADDR_MAILBOX2;
                9:  test_addr = ADDR_MAILBOX3;
                10: test_addr = ADDR_IRQ_STATUS;
                11: test_addr = ADDR_IRQ_ENABLE;
                12: test_addr = 12'h018; // 未映射
                13: test_addr = 12'h038; // 未映射
                14: test_addr = 12'h100; // 未映射
                15: test_addr = 12'h3FC; // 窗口顶部附近未映射
                default: test_addr = 12'h000;
            endcase
        end
    endfunction

    // AXI4-Lite 协议监视器（仅激励驱动的黄金模型；不依赖 DUT 内部状态）。
    logic mon_aw_seen;
    logic mon_w_seen;
    logic mon_ar_seen;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            mon_aw_seen <= 1'b0;
            mon_w_seen  <= 1'b0;
            mon_ar_seen <= 1'b0;
        end else begin
            // BRESP/RRESP 必须恒为 OKAY；BVALID/RVALID 不得没有请求就出现。
            if (bvalid) begin
                if (!(mon_aw_seen && mon_w_seen)) begin
                    $display("PROTOCOL FAIL: BVALID without AW and W at %0t", $time);
                    errors = errors + 1;
                end
                if (bresp !== 2'b00) begin
                    $display("PROTOCOL FAIL: BRESP=%b at %0t", bresp, $time);
                    errors = errors + 1;
                end
                if (awready || wready) begin
                    $display("PROTOCOL FAIL: AWREADY/WREADY active while BVALID at %0t", $time);
                    errors = errors + 1;
                end
            end
            if (rvalid) begin
                if (!mon_ar_seen) begin
                    $display("PROTOCOL FAIL: RVALID without AR at %0t", $time);
                    errors = errors + 1;
                end
                if (rresp !== 2'b00) begin
                    $display("PROTOCOL FAIL: RRESP=%b at %0t", rresp, $time);
                    errors = errors + 1;
                end
                if (arready) begin
                    $display("PROTOCOL FAIL: ARREADY active while RVALID at %0t", $time);
                    errors = errors + 1;
                end
            end

            if (awvalid && awready) mon_aw_seen <= 1'b1;
            if (wvalid && wready)   mon_w_seen  <= 1'b1;
            if (bvalid && bready) begin
                mon_aw_seen <= 1'b0;
                mon_w_seen  <= 1'b0;
            end
            if (arvalid && arready) mon_ar_seen <= 1'b1;
            if (rvalid && rready)   mon_ar_seen <= 1'b0;
        end
    end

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
        write_count = 0;
        read_count = 0;
        model_control = 3'b000;
        model_boot_addr = 32'h0000_0000;
        model_irq_enable = 32'h0000_0000;
        model_irq_status = 32'h0000_0000;
        for (i = 0; i < 4; i = i + 1) model_mailbox[i] = 32'h0000_0000;
        for (i = 0; i < 16; i = i + 1) cov[i] = 0;

        repeat (5) @(posedge clk);
        @(negedge clk);
        resetn = 1'b1;
        @(negedge clk);

        // 512 轮随机压力：每轮选择一个地址，随机数据/字节选通和通道时序，
        // 先写（只读/未映射也发写请求验证 RAZ/WI），再读回与参考模型比较。
        for (i = 0; i < 512; i = i + 1) begin
            logic [11:0] addr;
            logic [31:0] data;
            logic [3:0]  strb;
            logic [31:0] got;
            int          aw_dly;
            int          w_dly;
            int          b_dly;
            int          r_dly;
            int          slot;

            slot = i % 16;
            addr = test_addr(slot);
            data = $urandom;
            strb = $urandom_range(0, 15);
            aw_dly = $urandom_range(0, 3);
            w_dly  = $urandom_range(0, 3);
            b_dly  = $urandom_range(0, 2);
            r_dly  = $urandom_range(0, 2);

            // 随机改变 core 侧输入，验证 STATUS/PC 的只读回读路径。
            core_pc_i = $urandom;
            core_status_i = $urandom;
            irq_set_i = 32'h0000_0000;

            axil_write(addr, data, strb, aw_dly, w_dly, b_dly);
            model_write(addr, data, strb);
            write_count = write_count + 1;

            axil_read(addr, got, r_dly);
            read_count = read_count + 1;
            if (got !== model_read(addr)) begin
                $display("FAIL random read addr=%03h got=%08h exp=%08h at %0t",
                         addr, got, model_read(addr), $time);
                errors = errors + 1;
            end

            // 每次写后都检查 core 侧输出，尽早发现寄存器更新错误。
            check_outputs();
            cov[slot] = cov[slot] + 1;
        end

        // 覆盖率自检：16 个地址槽必须全部被命中。
        for (i = 0; i < 16; i = i + 1) begin
            if (cov[i] == 0) begin
                $display("FAIL address coverage slot %0d was not exercised", i);
                errors = errors + 1;
            end
        end

        $display("STRESS_COVERAGE writes=%0d reads=%0d address_slots=16", write_count, read_count);
        check_outputs();

        if (errors == 0) begin
            $display("AXIL_REGS_STRESS_PASS");
            $finish;
        end else begin
            $fatal(1, "AXIL_REGS_STRESS_FAIL errors=%0d", errors);
        end
    end

    initial begin
        #20000000;
        $fatal(1, "AXIL_REGS_STRESS_TIMEOUT");
    end

endmodule
