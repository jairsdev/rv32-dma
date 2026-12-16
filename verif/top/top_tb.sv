`timescale 1ns/1ps

// Topo da simulacao UVM (plano, secao 7.11): clock, DUT, interface e run_test().
// T e PINGPONG vem de -define T=... -define PP=... (sim/Makefile).
// Os caminhos para dentro do DUT ficam aqui, em top_tb_paths.svh e no mm_if
// (VREQ-14). Alem do DUT, o top_tb liga (plano 7.11, LIM-01/05/16):
//   - os pinos irq e halt ao mm_if;
//   - o contador n_fail do dma_assert (H1-H6) ao mm_if (rtl_assert_fail);
//   - 6 axi_checker (tb/common) nos barramentos do top, com a soma das
//     violations no mm_if (axi_violations). Com MM_STALL os lados M1 e S0 sao
//     conferidos antes e depois do axi_rand_stall;
//   - um contador de ciclos de disputa CPU x DMA pela DMEM (cg_bus).
`include "top_tb_paths.svh"

`ifndef T
  `define T 4
`endif
`ifndef PP
  `define PP 1
`endif

// Liga um axi_checker as portas <p>_* de u_dut
`define MM_AXI_CHK(INST, IDW, NM, p) \
    axi_checker #(.ID_W(IDW), .CHECK_PROFILE(1), .NAME(NM)) INST ( \
        .clk(clk), .rst_n(vif.rst_n), \
        .awid(u_dut.p``_awid), .awaddr(u_dut.p``_awaddr), .awlen(u_dut.p``_awlen), \
        .awsize(u_dut.p``_awsize), .awburst(u_dut.p``_awburst), .awvalid(u_dut.p``_awvalid), \
        .awready(u_dut.p``_awready), .wdata(u_dut.p``_wdata), .wstrb(u_dut.p``_wstrb), \
        .wlast(u_dut.p``_wlast), .wvalid(u_dut.p``_wvalid), .wready(u_dut.p``_wready), \
        .bid(u_dut.p``_bid), .bresp(u_dut.p``_bresp), .bvalid(u_dut.p``_bvalid), \
        .bready(u_dut.p``_bready), .arid(u_dut.p``_arid), .araddr(u_dut.p``_araddr), \
        .arlen(u_dut.p``_arlen), .arsize(u_dut.p``_arsize), .arburst(u_dut.p``_arburst), \
        .arvalid(u_dut.p``_arvalid), .arready(u_dut.p``_arready), .rid(u_dut.p``_rid), \
        .rdata(u_dut.p``_rdata), .rresp(u_dut.p``_rresp), .rlast(u_dut.p``_rlast), \
        .rvalid(u_dut.p``_rvalid), .rready(u_dut.p``_rready) \
    );

module top_tb;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mm_test_pkg::*;

    logic clk = 1'b0;
    always #5 clk = ~clk;       // 100 MHz

    mm_if vif (clk);

    wire irq, halt;
    assign vif.irq  = irq;
    assign vif.halt = halt;     // LIM-16

    top #(
        .ARRAY_SIZE (`T),
        .PINGPONG   (`PP)
    ) u_dut (
        .clk   (clk),
        .rst_n (vif.rst_n),
        .irq   (irq),
        .halt  (halt)
    );

    // ------------------------------------------------------------ checkers AXI (LIM-05)
    `MM_AXI_CHK(u_chk_m0,  1, "M0_cpu",      m0)
    `MM_AXI_CHK(u_chk_m1,  1, "M1_xbar",     m1)
    `MM_AXI_CHK(u_chk_s0,  2, "S0_xbar",     s0)
    `MM_AXI_CHK(u_chk_s1,  2, "S1_regs",     s1)
`ifdef MM_STALL
    `MM_AXI_CHK(u_chk_m1d, 1, "M1_dma",      m1d)
    `MM_AXI_CHK(u_chk_s0m, 2, "S0_dmem",     s0m)
`endif

    int unsigned axi_env_check = 0;     // MM_ENV_CHECK_AXI: violacao simulada (autoteste)

    always @* begin
        vif.axi_violations = u_chk_m0.violations + u_chk_m1.violations
                           + u_chk_s0.violations + u_chk_s1.violations
`ifdef MM_STALL
                           + u_chk_m1d.violations + u_chk_s0m.violations
`endif
                           + axi_env_check;
    end

    // ------------------------------------------------------------ assercoes do DMA (LIM-01)
    int unsigned assert_env_check = 0;  // MM_ENV_CHECK_ASSERT: falha simulada (autoteste)
`ifdef DMA_ASSERT
    always @* vif.rtl_assert_fail = u_dut.u_dma.u_assert.n_fail + assert_env_check;
`else
    always @* vif.rtl_assert_fail = assert_env_check;
`endif

    // ------------------------------------------------------------ disputa pela DMEM (cg_bus)
    // Ciclo em que a CPU (M0) e o DMA (M1) pedem a S0 (prefixo 0x1) ao mesmo tempo
    wire m0_req_s0 = (u_dut.m0_arvalid && u_dut.m0_araddr[31:28] == 4'h1) ||
                     (u_dut.m0_awvalid && u_dut.m0_awaddr[31:28] == 4'h1);
    wire m1_req_s0 = (u_dut.m1_arvalid && u_dut.m1_araddr[31:28] == 4'h1) ||
                     (u_dut.m1_awvalid && u_dut.m1_awaddr[31:28] == 4'h1);
    initial vif.contention_cycles = 0;
    always @(posedge clk)
        if (vif.rst_n === 1'b1 && m0_req_s0 && m1_req_s0)
            vif.contention_cycles <= vif.contention_cycles + 1;

    // ------------------------------------------------------------ autotestes do ambiente
`ifdef MM_ENV_CHECK_ASSERT
    // plano 13.3: uma falha no contador do dma_assert e uma mensagem no formato
    // das assercoes; tem de dar RTL_ASSERT (UVM) e RTL CHECK FAIL (Makefile)
    initial begin
        #2us;
        assert_env_check = 1;
        $error("H1: autoteste MM_ENV_CHECK_ASSERT (falha simulada, nao e do DUT)");
    end
`endif
`ifdef MM_ENV_CHECK_AXI
    // plano 13.3: uma violacao a mais na soma dos checkers; tem de dar AXI_PROTO
    initial begin
        #2us;
        axi_env_check = 1;
        $display("[%0t] AXI_CHECKER(autoteste) VIOLACAO: simulada por MM_ENV_CHECK_AXI", $time);
    end
`endif

    initial begin
        uvm_config_db #(virtual mm_if)::set(null, "uvm_test_top", "vif", vif);
        uvm_config_db #(int)::set(null, "uvm_test_top", "array_size", `T);
        uvm_config_db #(int)::set(null, "uvm_test_top", "pingpong", `PP);
        if ($test$plusargs("SHM")) begin
            $shm_open("waves.shm");
            $shm_probe(top_tb, "AS");
        end
        run_test();
    end

endmodule
