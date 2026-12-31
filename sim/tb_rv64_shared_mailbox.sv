`timescale 1ns/1ps

// RV64 shared mailbox 的 PS 侧 AXI4-Lite 4KB 内存窗口测试平台。
// 本平台实例化 rv64_shared_mailbox_inst_top，先检查 ADDR_WIDTH/MEM_WORDS
// 显式参数，再验证 AXI4-Lite 行为。
// 覆盖：
//   - 整字和 WSTRB 字节写、末尾地址、读回一致性；
//   - AW/W 独立到达、B/R 反压、BRESP/RRESP 恒 OKAY；
//   - 512 轮随机写读、参考模型比较、地址槽覆盖；
//   - AXI4-Lite 协议监视器。
//
// 当前 RTL 不包含 RV64 访问端口和门铃/中断；本测试只验证 PS 侧 AXI4-Lite 窗口。
module tb_rv64_shared_mailbox;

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

    logic [31:0] model [0:1023];
    logic [31:0] rd;
    integer      errors;
    integer      write_count;
    integer      read_count;
    integer      cov [0:15];
    integer      i;

    rv64_shared_mailbox_inst_top dut (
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
        .s_axi_rready  (rready)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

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

    // 初始化和每个随机访问都使用的 16 个地址槽，覆盖 mailbox 首尾和不同页。
    function automatic logic [11:0] test_addr(input int idx);
        begin
            case (idx)
                0:  test_addr = 12'h000;
                1:  test_addr = 12'h004;
                2:  test_addr = 12'h010;
                3:  test_addr = 12'h008;
                4:  test_addr = 12'h0FC;
                5:  test_addr = 12'h100;
                6:  test_addr = 12'h200;
                7:  test_addr = 12'h3FC;
                8:  test_addr = 12'h400;
                9:  test_addr = 12'h7FC;
                10: test_addr = 12'h800;
                11: test_addr = 12'hA00;
                12: test_addr = 12'hFF0;
                13: test_addr = 12'hFF4;
                14: test_addr = 12'hFF8;
                15: test_addr = 12'hFFC;
                default: test_addr = 12'h000;
            endcase
        end
    endfunction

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

    // 完成一次 AXI4-Lite 写事务。AW/W 可分别延迟；BREADY 可反压。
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
            cycles  = 0;
            aw_done = 1'b0;
            w_done  = 1'b0;
            bready  = 1'b0;

            @(negedge clk);
            awaddr = addr;
            awprot = 3'b000;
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
            if (saved_bresp !== 2'b00) begin
                $display("FAIL write BRESP: got %b expected 00 at %0t", saved_bresp, $time);
                errors = errors + 1;
            end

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

    // 完成一次 AXI4-Lite 读事务。RREADY 延迟期间检查 RVALID/RDATA/RRESP 稳定。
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
            rready  = 1'b0;

            @(negedge clk);
            araddr  = addr;
            arprot  = 3'b000;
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
            if (saved_rresp !== 2'b00) begin
                $display("FAIL read RRESP: got %b expected 00 at %0t", saved_rresp, $time);
                errors = errors + 1;
            end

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

    // 在同一个时钟沿产生一次写提交和一次同地址 AR 读，验证 BRAM READ_FIRST 语义：
    // 读响应应返回写入前的旧值；写提交在下一个周期对新读可见。
    task automatic axil_collision_write_read(
        input  logic [11:0] addr,
        input  logic [31:0] new_data,
        output logic [31:0] read_data
    );
        begin
            bready = 1'b0;
            rready = 1'b0;

            @(negedge clk);
            awaddr = addr;
            wdata  = new_data;
            wstrb  = 4'hF;
            awvalid = 1'b1;
            wvalid  = 1'b1;

            // AW/W 先握手，下一周期进入写提交。
            @(posedge clk);
            if (!(awready && wready)) begin
                $display("FAIL collision setup: AW/W not ready at %0t", $time);
                errors = errors + 1;
            end
            @(negedge clk);
            awvalid = 1'b0;
            wvalid  = 1'b0;

            // 在写提交的同一个 posedge 发出 AR，制造同地址读/写碰撞。
            araddr  = addr;
            arvalid = 1'b1;
            @(posedge clk);
            if (!arready) begin
                $display("FAIL collision: AR not ready at %0t", $time);
                errors = errors + 1;
            end
            @(negedge clk);
            arvalid = 1'b0;

            if (!(bvalid && rvalid)) begin
                $display("FAIL collision: BVALID/RVALID missing at %0t", $time);
                errors = errors + 1;
            end
            if (bresp !== 2'b00) begin
                $display("FAIL collision BRESP: %b at %0t", bresp, $time);
                errors = errors + 1;
            end
            if (rresp !== 2'b00) begin
                $display("FAIL collision RRESP: %b at %0t", rresp, $time);
                errors = errors + 1;
            end
            read_data = rdata;

            bready = 1'b1;
            rready = 1'b1;
            @(posedge clk);
            @(negedge clk);
            bready = 1'b0;
            rready = 1'b0;
        end
    endtask

    task automatic model_write(
        input logic [11:0] addr,
        input logic [31:0] data,
        input logic [3:0]  strb
    );
        begin
            model[addr[11:2]] = merge_bytes(model[addr[11:2]], data, strb);
        end
    endtask

    // AXI4-Lite 协议监视器（只依赖测试平台的激励状态）。
    logic mon_aw_seen;
    logic mon_w_seen;
    logic mon_ar_seen;
    always @(posedge clk or negedge resetn) begin
        if (!resetn) begin
            mon_aw_seen <= 1'b0;
            mon_w_seen  <= 1'b0;
            mon_ar_seen <= 1'b0;
        end else begin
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
        errors = 0;
        write_count = 0;
        read_count = 0;
        for (i = 0; i < 1024; i = i + 1) model[i] = 32'h0000_0000;
        for (i = 0; i < 16; i = i + 1) cov[i] = 0;

        $display("INST_PARAMS ADDR_WIDTH=%0d MEM_WORDS=%0d",
                 dut.u_mailbox.ADDR_WIDTH, dut.u_mailbox.MEM_WORDS);
        if ((dut.u_mailbox.ADDR_WIDTH != 12) || (dut.u_mailbox.MEM_WORDS != 1024)) begin
            $display("FAIL instantiation parameters: ADDR_WIDTH=%0d MEM_WORDS=%0d",
                     dut.u_mailbox.ADDR_WIDTH, dut.u_mailbox.MEM_WORDS);
            errors = errors + 1;
        end

        repeat (5) @(posedge clk);
        @(negedge clk);
        resetn = 1'b1;
        @(negedge clk);

        // 初始化 16 个测试地址；DUT 的 BRAM 没有硬件复位，必须先写入再读取。
        for (i = 0; i < 16; i = i + 1) begin
            axil_write(test_addr(i), 32'h0000_0000, 4'hF, 0, 0, 0);
            model_write(test_addr(i), 32'h0000_0000, 4'hF);
            write_count = write_count + 1;
        end

        // 整字写读和字节选通写读。
        axil_write(12'h000, 32'h1122_3344, 4'hF, 0, 0, 0);
        model_write(12'h000, 32'h1122_3344, 4'hF);
        write_count = write_count + 1;
        axil_read(12'h000, rd, 0);
        read_count = read_count + 1;
        expect32("word write/read 0x000", rd, 32'h1122_3344);

        axil_write(12'h008, 32'h0102_0304, 4'hF, 0, 0, 0);
        model_write(12'h008, 32'h0102_0304, 4'hF);
        write_count = write_count + 1;
        axil_write(12'h008, 32'hAABB_CCDD, 4'b0101, 0, 0, 0);
        model_write(12'h008, 32'hAABB_CCDD, 4'b0101);
        write_count = write_count + 1;
        axil_read(12'h008, rd, 0);
        read_count = read_count + 1;
        expect32("byte-strobe write/read 0x008", rd, 32'h01BB_03DD);

        axil_write(12'h010, 32'hAABB_CCDD, 4'h0, 0, 0, 0);
        model_write(12'h010, 32'hAABB_CCDD, 4'h0);
        write_count = write_count + 1;
        axil_read(12'h010, rd, 0);
        read_count = read_count + 1;
        expect32("zero-strobe write/read 0x010", rd, 32'h0000_0000);

        axil_write(12'h3FC, 32'hCAFE_BABE, 4'hF, 0, 0, 0);
        model_write(12'h3FC, 32'hCAFE_BABE, 4'hF);
        write_count = write_count + 1;
        axil_read(12'h3FC, rd, 0);
        read_count = read_count + 1;
        expect32("last word before 0x400", rd, 32'hCAFE_BABE);

        axil_write(12'hFFC, 32'h55AA_55AA, 4'hF, 0, 0, 0);
        model_write(12'hFFC, 32'h55AA_55AA, 4'hF);
        write_count = write_count + 1;
        axil_read(12'hFFC, rd, 0);
        read_count = read_count + 1;
        expect32("last word of 4KB window", rd, 32'h55AA_55AA);

        // AW 先到、W 先到以及 B/R 反压组合。
        axil_write(12'h014, 32'h0102_0304, 4'hF, 3, 0, 2);
        model_write(12'h014, 32'h0102_0304, 4'hF);
        write_count = write_count + 1;
        axil_read(12'h014, rd, 2);
        read_count = read_count + 1;
        expect32("AW-first and B/R backpressure", rd, 32'h0102_0304);

        axil_write(12'h018, 32'h0506_0708, 4'hF, 0, 3, 2);
        model_write(12'h018, 32'h0506_0708, 4'hF);
        write_count = write_count + 1;
        axil_read(12'h018, rd, 2);
        read_count = read_count + 1;
        expect32("W-first and B/R backpressure", rd, 32'h0506_0708);

        // 特殊场景：同周期同地址读写。综合后 BRAM 写端口为 READ_FIRST，
        // 这次读应返回旧值；随后正常读应看到新值。
        axil_write(12'h020, 32'hAAAA_5555, 4'hF, 0, 0, 0);
        model_write(12'h020, 32'hAAAA_5555, 4'hF);
        write_count = write_count + 1;
        axil_collision_write_read(12'h020, 32'h1234_5678, rd);
        model_write(12'h020, 32'h1234_5678, 4'hF);
        write_count = write_count + 1;
        read_count = read_count + 1;
        expect32("same-cycle read/write returns old data", rd, 32'hAAAA_5555);
        axil_read(12'h020, rd, 0);
        read_count = read_count + 1;
        expect32("collision write visible on next read", rd, 32'h1234_5678);

        // 512 轮随机写读。每轮先写后读，因此读到的地址一定已经初始化。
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

            axil_write(addr, data, strb, aw_dly, w_dly, b_dly);
            model_write(addr, data, strb);
            write_count = write_count + 1;

            axil_read(addr, got, r_dly);
            read_count = read_count + 1;
            if (got !== model[addr[11:2]]) begin
                $display("FAIL random read addr=%03h got=%08h exp=%08h at %0t",
                         addr, got, model[addr[11:2]], $time);
                errors = errors + 1;
            end
            cov[slot] = cov[slot] + 1;
        end

        for (i = 0; i < 16; i = i + 1) begin
            if (cov[i] == 0) begin
                $display("FAIL address coverage slot %0d was not exercised", i);
                errors = errors + 1;
            end
        end

        $display("SHARED_MAILBOX_COVERAGE writes=%0d reads=%0d address_slots=16", write_count, read_count);
        if (errors == 0) begin
            $display("SHARED_MAILBOX_PASS");
            $finish;
        end else begin
            $fatal(1, "SHARED_MAILBOX_FAIL errors=%0d", errors);
        end
    end

    initial begin
        #20000000;
        $fatal(1, "SHARED_MAILBOX_TIMEOUT");
    end

endmodule
