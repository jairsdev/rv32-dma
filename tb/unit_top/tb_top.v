`timescale 1ns/1ps
`default_nettype none

// TB-TOP (MAS passo 10 da secao 17): o firmware (sw/firmware.s) rodando no
// sistema completo, rtl/top/top.v: CPU RV32I multiciclo, cpu_axi_adapter,
// axi_xbar, axi_mem_ctrl (DMEM), DMA e systolic array. Nada de ponte
// comportamental: a Porta D da CPU passa pelo adapter e pelo crossbar, e o DMA
// disputa o mesmo crossbar como M1.
//
// E o TB-FW (tb/unit_fw/tb_fw.v) com o top.v no lugar da ponte, os mesmos jobs
// e as mesmas conferencias. A diferenca: o job 9 (ADDR_C = 0x2000_0000) agora
// roda com o axi_mem_ctrl, porque o DECERR vem do slave padrao do xbar (MAS 16.4,
// teste 4). O TB-FW continua sendo o teste unitario do firmware, com backpressure
// no M1; aqui a disputa e a real, entre a CPU e o DMA no crossbar.
//
// Jobs, na ordem (os numeros saem no log):
//   1 caso 3 com wfi           5 dimensao zero (ERR 1)      9 DECERR em C (ERR 4)
//   2 caso 3 com polling       6 ADDR_B desalinhado (ERR 2) 10 SOFT_RESET no meio
//   3 caso 3 disputando a DMEM 7 SLVERR na leitura (ERR 3)  11 caso 3 depois do aborto
//   4 escritas com BUSY = 1    8 SLVERR na escrita (ERR 4)  12 caso 6 (3x64x3)
//   e MB_EXIT no fim.
//
// Em todo job: MB_END com o numero certo, STATUS esperado, STATUS depois do
// W1C so com o ERR_CODE, irq em 0, MB_STATE = ocioso, INFO certo. Nos jobs bons: C igual ao
// golden e a palavra logo depois de C intacta. O tempo todo: a CPU so acessa a
// caixa na DMEM e os registradores do DMA, e os 4 axi_checker (M0, M1, S0, S1,
// ligados por referencia hierarquica dentro do top) nao acusam nada.
//
// Plusargs: +DMEM=<dmem.hex> +CEXP=<c_expected.hex> (caso 3, 6x5x7)
//           +DMEM6=<dmem.hex> +CEXP6=<c_expected.hex> (caso 6, 3x64x3)
//           +VCD=<arq>
module tb_top;
    import mailbox_pkg::*;

    parameter ARRAY_SIZE = 4;
    parameter PINGPONG   = 1;
    parameter FW_HEX     = "build/fw/firmware.hex";

    localparam T = ARRAY_SIZE;

    localparam [31:0] DEF_A = 32'h1000_1000, DEF_B = 32'h1000_4000, DEF_C = 32'h1000_8000;
    localparam [31:0] POISON = 32'hDEAD_BEEF;
    localparam [2:0]  S_WAIT = 3'd5;            // estado WAIT da FSM da CPU

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    reg [31:0] seed = 32'd1;
    integer    errors = 0;

    task fail;
        input [8*96-1:0] msg;
        begin
            errors = errors + 1;
            $display("[%0t] FALHA: %0s", $time, msg);
        end
    endtask

    // DUT
    wire irq, halt;

    top #(
        .ARRAY_SIZE (ARRAY_SIZE),
        .PINGPONG   (PINGPONG),
        .IMEM_INIT  (FW_HEX)
    ) u_dut (
        .clk(clk), .rst_n(rst_n), .irq(irq), .halt(halt)
    );

    `define MEM_ARR u_dut.u_mem.u_ram.mem

    // Porta D da CPU, vista de fora (so para os monitores)
    wire        d_valid = u_dut.d_valid;
    wire        d_ready = u_dut.d_ready;
    wire [31:0] d_addr  = u_dut.d_addr;
    wire [3:0]  d_wstrb = u_dut.d_wstrb;

    // checkers AXI
    axi_checker #(.ID_W(1), .CHECK_PROFILE(1), .NAME("M0_cpu")) u_chk_m0 (
        .clk(clk), .rst_n(rst_n),
        .awid(u_dut.m0_awid), .awaddr(u_dut.m0_awaddr), .awlen(u_dut.m0_awlen),
        .awsize(u_dut.m0_awsize), .awburst(u_dut.m0_awburst), .awvalid(u_dut.m0_awvalid),
        .awready(u_dut.m0_awready), .wdata(u_dut.m0_wdata), .wstrb(u_dut.m0_wstrb),
        .wlast(u_dut.m0_wlast), .wvalid(u_dut.m0_wvalid), .wready(u_dut.m0_wready),
        .bid(u_dut.m0_bid), .bresp(u_dut.m0_bresp), .bvalid(u_dut.m0_bvalid),
        .bready(u_dut.m0_bready), .arid(u_dut.m0_arid), .araddr(u_dut.m0_araddr),
        .arlen(u_dut.m0_arlen), .arsize(u_dut.m0_arsize), .arburst(u_dut.m0_arburst),
        .arvalid(u_dut.m0_arvalid), .arready(u_dut.m0_arready), .rid(u_dut.m0_rid),
        .rdata(u_dut.m0_rdata), .rresp(u_dut.m0_rresp), .rlast(u_dut.m0_rlast),
        .rvalid(u_dut.m0_rvalid), .rready(u_dut.m0_rready)
    );

    axi_checker #(.ID_W(1), .CHECK_PROFILE(1), .NAME("M1_dma")) u_chk_m1 (
        .clk(clk), .rst_n(rst_n),
        .awid(u_dut.m1_awid), .awaddr(u_dut.m1_awaddr), .awlen(u_dut.m1_awlen),
        .awsize(u_dut.m1_awsize), .awburst(u_dut.m1_awburst), .awvalid(u_dut.m1_awvalid),
        .awready(u_dut.m1_awready), .wdata(u_dut.m1_wdata), .wstrb(u_dut.m1_wstrb),
        .wlast(u_dut.m1_wlast), .wvalid(u_dut.m1_wvalid), .wready(u_dut.m1_wready),
        .bid(u_dut.m1_bid), .bresp(u_dut.m1_bresp), .bvalid(u_dut.m1_bvalid),
        .bready(u_dut.m1_bready), .arid(u_dut.m1_arid), .araddr(u_dut.m1_araddr),
        .arlen(u_dut.m1_arlen), .arsize(u_dut.m1_arsize), .arburst(u_dut.m1_arburst),
        .arvalid(u_dut.m1_arvalid), .arready(u_dut.m1_arready), .rid(u_dut.m1_rid),
        .rdata(u_dut.m1_rdata), .rresp(u_dut.m1_rresp), .rlast(u_dut.m1_rlast),
        .rvalid(u_dut.m1_rvalid), .rready(u_dut.m1_rready)
    );

    axi_checker #(.ID_W(2), .CHECK_PROFILE(1), .NAME("S0_dmem")) u_chk_s0 (
        .clk(clk), .rst_n(rst_n),
        .awid(u_dut.s0_awid), .awaddr(u_dut.s0_awaddr), .awlen(u_dut.s0_awlen),
        .awsize(u_dut.s0_awsize), .awburst(u_dut.s0_awburst), .awvalid(u_dut.s0_awvalid),
        .awready(u_dut.s0_awready), .wdata(u_dut.s0_wdata), .wstrb(u_dut.s0_wstrb),
        .wlast(u_dut.s0_wlast), .wvalid(u_dut.s0_wvalid), .wready(u_dut.s0_wready),
        .bid(u_dut.s0_bid), .bresp(u_dut.s0_bresp), .bvalid(u_dut.s0_bvalid),
        .bready(u_dut.s0_bready), .arid(u_dut.s0_arid), .araddr(u_dut.s0_araddr),
        .arlen(u_dut.s0_arlen), .arsize(u_dut.s0_arsize), .arburst(u_dut.s0_arburst),
        .arvalid(u_dut.s0_arvalid), .arready(u_dut.s0_arready), .rid(u_dut.s0_rid),
        .rdata(u_dut.s0_rdata), .rresp(u_dut.s0_rresp), .rlast(u_dut.s0_rlast),
        .rvalid(u_dut.s0_rvalid), .rready(u_dut.s0_rready)
    );

    axi_checker #(.ID_W(2), .CHECK_PROFILE(1), .NAME("S1_regs")) u_chk_s1 (
        .clk(clk), .rst_n(rst_n),
        .awid(u_dut.s1_awid), .awaddr(u_dut.s1_awaddr), .awlen(u_dut.s1_awlen),
        .awsize(u_dut.s1_awsize), .awburst(u_dut.s1_awburst), .awvalid(u_dut.s1_awvalid),
        .awready(u_dut.s1_awready), .wdata(u_dut.s1_wdata), .wstrb(u_dut.s1_wstrb),
        .wlast(u_dut.s1_wlast), .wvalid(u_dut.s1_wvalid), .wready(u_dut.s1_wready),
        .bid(u_dut.s1_bid), .bresp(u_dut.s1_bresp), .bvalid(u_dut.s1_bvalid),
        .bready(u_dut.s1_bready), .arid(u_dut.s1_arid), .araddr(u_dut.s1_araddr),
        .arlen(u_dut.s1_arlen), .arsize(u_dut.s1_arsize), .arburst(u_dut.s1_arburst),
        .arvalid(u_dut.s1_arvalid), .arready(u_dut.s1_arready), .rid(u_dut.s1_rid),
        .rdata(u_dut.s1_rdata), .rresp(u_dut.s1_rresp), .rlast(u_dut.s1_rlast),
        .rvalid(u_dut.s1_rvalid), .rready(u_dut.s1_rready)
    );

    // DECERR vistos pelo DMA (job 9): prova que veio do slave padrao do xbar
    integer m1_decerr_b = 0;
    always @(posedge clk)
        if (rst_n && u_dut.m1_bvalid && u_dut.m1_bready && u_dut.m1_bresp == 2'b11)
            m1_decerr_b = m1_decerr_b + 1;

    // monitores
    // A CPU so pode tocar na caixa (DMEM) e nos registradores do DMA: e o que
    // garante que A, B e C ficam so com o DMA (requisito "CPU nao move dados").
    integer cpu_out_of_box = 0;
    always @(posedge clk)
        if (rst_n && d_valid && d_ready) begin
            if (!((d_addr >= MB_BASE && d_addr < MB_BASE + MB_SIZE)
                  || (d_addr >= 32'h4000_0000 && d_addr < 32'h4000_002C))) begin
                cpu_out_of_box = cpu_out_of_box + 1;
                $display("[%0t] FALHA: CPU acessou %h (fora da caixa e dos registradores)",
                         $time, d_addr);
            end
            if (d_wstrb != 4'd0 && d_wstrb != 4'hF)
                fail("firmware fez escrita parcial (so deveria usar sw)");
        end

    // Ciclos da CPU no estado WAIT (wfi), por job
    integer wait_cycles = 0;
    always @(posedge clk)
        if (rst_n && u_dut.u_cpu.u_controller.state == S_WAIT) wait_cycles = wait_cycles + 1;

    // caixa de correio
    function [31:0] mb_rd;
        input [31:0] off;
        mb_rd = `MEM_ARR[((MB_BASE + off) & 32'hFFFF) >> 2];
    endfunction

    task mb_wr;
        input [31:0] off;
        input [31:0] val;
        `MEM_ARR[((MB_BASE + off) & 32'hFFFF) >> 2] = val;
    endtask

    reg [31:0] cexp3 [0:4095];
    reg [31:0] cexp6 [0:4095];
    reg [31:0] info_exp;
    reg [8*256-1:0] dmem_file, cexp_file, dmem6_file, cexp6_file, vcd_file;
    integer job = 0;
    integer i;

    // Suja C (e a palavra logo depois) para ver que o DMA gravou tudo
    task poison_c;
        input [31:0]  base;
        input integer m, n;
        begin
            for (i = 0; i <= m * n; i = i + 1)
                `MEM_ARR[base[15:2] + i] = POISON;
        end
    endtask

    task check_c;
        input [31:0]  base;
        input integer m, n, which;
        integer bad;
        reg [31:0] exp;
        begin
            bad = 0;
            for (i = 0; i < m * n; i = i + 1) begin
                exp = (which == 6) ? cexp6[i] : cexp3[i];
                if (`MEM_ARR[base[15:2] + i] !== exp) begin
                    if (bad < 4)
                        $display("  C[%0d][%0d] = %h, esperado %h", i / n, i % n,
                                 `MEM_ARR[base[15:2] + i], exp);
                    bad = bad + 1;
                end
            end
            if (bad != 0) fail("C diferente do golden");
            if (`MEM_ARR[base[15:2] + m * n] !== POISON) fail("palavra depois de C foi alterada");
        end
    endtask

    // Escreve o job na caixa, toca a campainha e espera o END
    task run_job;
        input [31:0]  flags, a, bb, c;
        input integer m, n, k, sr_delay;
        integer guard;
        begin
            job = job + 1;
            mb_wr(MB_FLAGS, flags);
            mb_wr(MB_ADDR_A, a);
            mb_wr(MB_ADDR_B, bb);
            mb_wr(MB_ADDR_C, c);
            mb_wr(MB_DIM_M, m);
            mb_wr(MB_DIM_N, n);
            mb_wr(MB_DIM_K, k);
            mb_wr(MB_SR_DELAY, sr_delay);
            wait_cycles = 0;
            mb_wr(MB_DOORBELL, job);                // por ultimo
            guard = 0;
            while (mb_rd(MB_END) !== job && guard < 200000) begin
                @(posedge clk);
                guard = guard + 1;
            end
            if (guard >= 200000) begin
                fail("timeout esperando MB_END");
                $display("TB_TOP T=%0d PP=%0d: FAIL (timeout no job %0d)", T, PINGPONG, job);
                $finish;
            end
            repeat (2) @(posedge clk);
        end
    endtask

    // Conferencias comuns a todo job
    task check_common;
        input [31:0] status_exp;
        input [8*40-1:0] name;
        begin
            $display("job %0d (%0s): STATUS=%h CYCLES=%0d CYC_COMPUTE=%0d WAIT_COUNT=%0d wfi=%0d ciclos",
                     job, name, mb_rd(MB_STATUS), mb_rd(MB_CYCLES), mb_rd(MB_CYC_COMPUTE),
                     mb_rd(MB_WAIT_COUNT), wait_cycles);
            if (mb_rd(MB_STATUS) !== status_exp) begin
                $display("  STATUS = %h, esperado %h", mb_rd(MB_STATUS), status_exp);
                fail("STATUS no fim do job");
            end
            // o W1C limpa DONE e ERROR; ERR_CODE e RO e so zera no proximo START
            if (mb_rd(MB_STATUS_W1C) !== (status_exp & 32'hF0))
                fail("STATUS depois do W1C diferente de ERR_CODE << 4");
            if (irq !== 1'b0) fail("irq ainda em 1 depois do W1C");
            if (mb_rd(MB_STATE) !== ST_IDLE) fail("MB_STATE diferente de ST_IDLE no fim do job");
            if (mb_rd(MB_INFO) !== info_exp) fail("INFO");
            if (u_dut.u_dma.ctrl_busy !== 1'b0) fail("DMA ainda ocupado depois do END");
        end
    endtask

    task good_job;
        input [31:0] flags;
        input integer m, n, k, which;
        input [8*40-1:0] name;
        begin
            poison_c(DEF_C, m, n);
            run_job(flags, DEF_A, DEF_B, DEF_C, m, n, k, 0);
            check_common(32'h2, name);
            check_c(DEF_C, m, n, which);
            if (mb_rd(MB_CYCLES) == 0) fail("CYCLES = 0");
            if (mb_rd(MB_CYC_COMPUTE) !== ((m + T - 1) / T) * ((n + T - 1) / T)
                                          * ((k + T - 1) / T) * (3 * T - 1))
                fail("CYC_COMPUTE diferente de tiles * blocos * (3T - 1)");
        end
    endtask

    reg [31:0] scratch_sum0, scratch_sum1;

    task scratch_sum;
        output [31:0] s;
        integer j;
        begin
            s = 0;
            for (j = 0; j < MB_SCRATCH_WORDS; j = j + 1)
                s = s + mb_rd(MB_SCRATCH + 4 * j);
        end
    endtask

    initial begin
        if (!$value$plusargs("DMEM=%s", dmem_file))   dmem_file  = "build/vec/smoke/dmem.hex";
        if (!$value$plusargs("CEXP=%s", cexp_file))   cexp_file  = "build/vec/smoke/c_expected.hex";
        if (!$value$plusargs("DMEM6=%s", dmem6_file)) dmem6_file = "build/vec/case6/dmem.hex";
        if (!$value$plusargs("CEXP6=%s", cexp6_file)) cexp6_file = "build/vec/case6/c_expected.hex";
        if ($value$plusargs("SEED=%d", seed)) ;
        if ($value$plusargs("VCD=%s", vcd_file)) begin
            $dumpfile(vcd_file);
            $dumpvars(0, tb_top);
        end
        info_exp = {3'd0, (PINGPONG != 0), 4'd2, 8'd32, 8'd8, 8'(T)};

        #1;
        $readmemh(dmem_file, `MEM_ARR);
        $readmemh(cexp_file, cexp3, 0, 6 * 7 - 1);
        $readmemh(cexp6_file, cexp6, 0, 3 * 3 - 1);

        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // o firmware sobe e fica esperando
        i = 0;
        while (mb_rd(MB_STATE) !== ST_IDLE && i < 1000) begin @(posedge clk); i = i + 1; end
        if (mb_rd(MB_STATE) !== ST_IDLE) fail("firmware nao chegou em ST_IDLE");

        // 1: wfi. A CPU tem de dormir no WAIT (o job dura bem mais que a
        // configuracao, entao o wfi roda com o DMA ocupado)
        good_job(F_IRQ, 6, 7, 5, 3, "caso 3, wfi");
        if (wait_cycles == 0 || mb_rd(MB_WAIT_COUNT) == 0) fail("a CPU nao dormiu no wfi");

        // 2: polling. Sem IRQ_EN a CPU nunca entra no WAIT
        good_job(32'd0, 6, 7, 5, 3, "caso 3, polling");
        if (wait_cycles != 0) fail("a CPU entrou no WAIT sem F_IRQ");
        if (mb_rd(MB_WAIT_COUNT) == 0) fail("polling sem nenhuma leitura de STATUS");

        // 3: disputa. O que entrou no rascunho = MB_WAIT_COUNT
        scratch_sum(scratch_sum0);
        good_job(F_CONTEND | F_IRQ, 6, 7, 5, 3, "caso 3, disputa na DMEM");
        scratch_sum(scratch_sum1);
        if (mb_rd(MB_WAIT_COUNT) == 0) fail("disputa sem nenhuma volta");
        if (scratch_sum1 - scratch_sum0 !== mb_rd(MB_WAIT_COUNT))
            fail("rascunho nao bate com MB_WAIT_COUNT");

        // 4: com BUSY = 1, ADDR_A, DIM_M e START sao ignorados
        good_job(F_BUSY_WR | F_IRQ, 6, 7, 5, 3, "caso 3, escritas com BUSY");
        if ((mb_rd(MB_BUSY_STATUS) & 32'h1) !== 32'h1) fail("BUSY nao estava em 1 no teste");
        if (mb_rd(MB_RB_ADDR_A) !== DEF_A) fail("ADDR_A mudou com BUSY = 1");
        if (mb_rd(MB_RB_DIM_M) !== 32'd6)  fail("DIM_M mudou com BUSY = 1");

        // 5 a 9: erros. DONE | ERROR | ERR_CODE << 4
        run_job(F_IRQ, DEF_A, DEF_B, DEF_C, 6, 7, 0, 0);
        check_common(32'h16, "dimensao zero");
        run_job(32'd0, DEF_A, 32'h1000_4002, DEF_C, 6, 7, 5, 0);
        check_common(32'h26, "ADDR_B desalinhado");
        run_job(F_IRQ, 32'h1003_0000, DEF_B, DEF_C, 6, 7, 5, 0);
        check_common(32'h36, "SLVERR na leitura");
        run_job(F_IRQ, DEF_A, DEF_B, 32'h1003_0000, 6, 7, 5, 0);
        check_common(32'h46, "SLVERR na escrita");
        m1_decerr_b = 0;
        run_job(F_IRQ, DEF_A, DEF_B, 32'h2000_0000, 6, 7, 5, 0);
        check_common(32'h46, "DECERR na escrita");
        if (m1_decerr_b == 0) fail("nenhum B com DECERR no M1 no job de DECERR");

        // 10: SOFT_RESET no meio da operacao: sem DONE, STATUS zerado
        run_job(F_SOFT_RESET | F_IRQ, DEF_A, DEF_B, DEF_C, 6, 7, 5, 2);
        check_common(32'h0, "SOFT_RESET");

        // 11: retomada depois do aborto
        good_job(F_IRQ, 6, 7, 5, 3, "caso 3 depois do SOFT_RESET");

        // 12: outro job, com outras dimensoes (caso 6, K longo)
        $readmemh(dmem6_file, `MEM_ARR);
        good_job(F_IRQ, 3, 3, 64, 6, "caso 6 (3x64x3), wfi");

        // fim: MB_EXIT para a CPU
        mb_wr(MB_DOORBELL, MB_EXIT);
        i = 0;
        while (!halt && i < 2000) begin @(posedge clk); i = i + 1; end
        if (!halt) fail("CPU nao parou depois do MB_EXIT");
        if (mb_rd(MB_END) !== MB_EXIT) fail("MB_END diferente de MB_EXIT");
        if (mb_rd(MB_STATE) !== ST_HALT) fail("MB_STATE diferente de ST_HALT");

        errors = errors + cpu_out_of_box + u_chk_m0.violations + u_chk_m1.violations
                        + u_chk_s0.violations + u_chk_s1.violations;
        if (errors == 0)
            $display("TB_TOP T=%0d PP=%0d: PASS (%0d jobs)", T, PINGPONG, job);
        else
            $display("TB_TOP T=%0d PP=%0d: FAIL (%0d erros)", T, PINGPONG, errors);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("TB_TOP: FAIL (timeout global)");
        $finish;
    end

endmodule

`undef MEM_ARR
`default_nettype wire
