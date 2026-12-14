`timescale 1ns/1ps
`default_nettype none

// Top-level do sistema (README secao 1, MAS secao 12 e passo 10 da secao 17).
//
//   CPU RV32I --Porta I--> IMEM local (0x0000_0000, 64 KiB)
//       |
//     Porta D -> cpu_axi_adapter = M0 --\                  /-- S0: axi_mem_ctrl (DMEM 0x1000_0000)
//                                         >-- axi_xbar ---<
//   DMA (master de dados)         = M1 --/                  \-- S1: registradores do DMA (0x4000_0000)
//    |  ^ irq -> CPU                                         (demais enderecos -> DECERR)
//    v  sideband
//   acelerador (systolic array T x T)
//
// Nomes de instancia fixos, usados pelo ambiente UVM (docs/uvm, secao 2):
//   u_cpu, u_imem (u_imem.mem), u_mem (DMEM em u_mem.u_ram.mem), u_dma, u_accel.
// Pinos: clk, rst_n e as saidas irq (DMA -> CPU, para observacao) e halt
// (CPU parou em ecall/ebreak).
module top #(
    parameter ARRAY_SIZE = 4,     // T do acelerador e do DMA: 2, 4 ou 8
    parameter PINGPONG   = 1,     // 1 = bancos duplos de A/B + banco C
    parameter MAX_BURST  = 16,    // maior burst do DMA (1 ... 16)
    parameter IMEM_INIT  = "",    // firmware ($readmemh); vazio = carregar por backdoor
    parameter DMEM_INIT  = ""     // conteudo inicial da DMEM ($readmemh)
)(
    input  wire clk,
    input  wire rst_n,
    output wire irq,
    output wire halt
);

    localparam IW  = (ARRAY_SIZE > 1) ? $clog2(ARRAY_SIZE) : 1;
    localparam WPR = (ARRAY_SIZE + 3) / 4;
    localparam WW  = (WPR > 1) ? $clog2(WPR) : 1;

    // =================================================================
    // CPU e IMEM
    // =================================================================
    wire        i_valid, i_ready;
    wire [31:0] i_addr, i_rdata;
    wire        d_valid, d_ready;
    wire [31:0] d_addr, d_wdata, d_rdata;
    wire [3:0]  d_wstrb;

    rv32i_cpu u_cpu (
        .clk(clk), .rst_n(rst_n),
        .i_valid(i_valid), .i_addr(i_addr), .i_ready(i_ready), .i_rdata(i_rdata),
        .d_valid(d_valid), .d_addr(d_addr), .d_wstrb(d_wstrb), .d_wdata(d_wdata),
        .d_ready(d_ready), .d_rdata(d_rdata),
        .irq(irq), .halt(halt)
    );

    imem #(.INIT_FILE(IMEM_INIT)) u_imem (
        .clk(clk), .rst_n(rst_n),
        .i_valid(i_valid), .i_addr(i_addr), .i_ready(i_ready), .i_rdata(i_rdata)
    );

    // =================================================================
    // Barramento AXI4
    //   m0_* : adapter <-> xbar      m1_* : DMA (master) <-> xbar
    //   s0_* : xbar <-> axi_mem_ctrl s1_* : xbar <-> DMA (registradores)
    // =================================================================
    // M0
    wire [0:0]  m0_awid, m0_bid, m0_arid, m0_rid;
    wire [31:0] m0_awaddr, m0_wdata, m0_araddr, m0_rdata;
    wire [7:0]  m0_awlen, m0_arlen;
    wire [2:0]  m0_awsize, m0_arsize;
    wire [1:0]  m0_awburst, m0_arburst, m0_bresp, m0_rresp;
    wire [3:0]  m0_wstrb;
    wire        m0_awvalid, m0_awready, m0_wlast, m0_wvalid, m0_wready, m0_bvalid, m0_bready;
    wire        m0_arvalid, m0_arready, m0_rlast, m0_rvalid, m0_rready;
    // M1
    wire [0:0]  m1_awid, m1_bid, m1_arid, m1_rid;
    wire [31:0] m1_awaddr, m1_wdata, m1_araddr, m1_rdata;
    wire [7:0]  m1_awlen, m1_arlen;
    wire [2:0]  m1_awsize, m1_arsize;
    wire [1:0]  m1_awburst, m1_arburst, m1_bresp, m1_rresp;
    wire [3:0]  m1_wstrb;
    wire        m1_awvalid, m1_awready, m1_wlast, m1_wvalid, m1_wready, m1_bvalid, m1_bready;
    wire        m1_arvalid, m1_arready, m1_rlast, m1_rvalid, m1_rready;
    // S0
    wire [1:0]  s0_awid, s0_bid, s0_arid, s0_rid;
    wire [31:0] s0_awaddr, s0_wdata, s0_araddr, s0_rdata;
    wire [7:0]  s0_awlen, s0_arlen;
    wire [2:0]  s0_awsize, s0_arsize;
    wire [1:0]  s0_awburst, s0_arburst, s0_bresp, s0_rresp;
    wire [3:0]  s0_wstrb;
    wire        s0_awvalid, s0_awready, s0_wlast, s0_wvalid, s0_wready, s0_bvalid, s0_bready;
    wire        s0_arvalid, s0_arready, s0_rlast, s0_rvalid, s0_rready;
    // S1
    wire [1:0]  s1_awid, s1_bid, s1_arid, s1_rid;
    wire [31:0] s1_awaddr, s1_wdata, s1_araddr, s1_rdata;
    wire [7:0]  s1_awlen, s1_arlen;
    wire [2:0]  s1_awsize, s1_arsize;
    wire [1:0]  s1_awburst, s1_arburst, s1_bresp, s1_rresp;
    wire [3:0]  s1_wstrb;
    wire        s1_awvalid, s1_awready, s1_wlast, s1_wvalid, s1_wready, s1_bvalid, s1_bready;
    wire        s1_arvalid, s1_arready, s1_rlast, s1_rvalid, s1_rready;

    cpu_axi_adapter #(.ID_W(1)) u_adapter (
        .clk(clk), .rst_n(rst_n),
        .d_valid(d_valid), .d_addr(d_addr), .d_wstrb(d_wstrb), .d_wdata(d_wdata),
        .d_ready(d_ready), .d_rdata(d_rdata),
        .m_awid(m0_awid), .m_awaddr(m0_awaddr), .m_awlen(m0_awlen), .m_awsize(m0_awsize),
        .m_awburst(m0_awburst), .m_awvalid(m0_awvalid), .m_awready(m0_awready),
        .m_wdata(m0_wdata), .m_wstrb(m0_wstrb), .m_wlast(m0_wlast), .m_wvalid(m0_wvalid),
        .m_wready(m0_wready),
        .m_bid(m0_bid), .m_bresp(m0_bresp), .m_bvalid(m0_bvalid), .m_bready(m0_bready),
        .m_arid(m0_arid), .m_araddr(m0_araddr), .m_arlen(m0_arlen), .m_arsize(m0_arsize),
        .m_arburst(m0_arburst), .m_arvalid(m0_arvalid), .m_arready(m0_arready),
        .m_rid(m0_rid), .m_rdata(m0_rdata), .m_rresp(m0_rresp), .m_rlast(m0_rlast),
        .m_rvalid(m0_rvalid), .m_rready(m0_rready)
    );

    axi_xbar #(.ID_W(1)) u_xbar (
        .clk(clk), .rst_n(rst_n),
        .m0_awid(m0_awid), .m0_awaddr(m0_awaddr), .m0_awlen(m0_awlen), .m0_awsize(m0_awsize),
        .m0_awburst(m0_awburst), .m0_awvalid(m0_awvalid), .m0_awready(m0_awready),
        .m0_wdata(m0_wdata), .m0_wstrb(m0_wstrb), .m0_wlast(m0_wlast), .m0_wvalid(m0_wvalid),
        .m0_wready(m0_wready),
        .m0_bid(m0_bid), .m0_bresp(m0_bresp), .m0_bvalid(m0_bvalid), .m0_bready(m0_bready),
        .m0_arid(m0_arid), .m0_araddr(m0_araddr), .m0_arlen(m0_arlen), .m0_arsize(m0_arsize),
        .m0_arburst(m0_arburst), .m0_arvalid(m0_arvalid), .m0_arready(m0_arready),
        .m0_rid(m0_rid), .m0_rdata(m0_rdata), .m0_rresp(m0_rresp), .m0_rlast(m0_rlast),
        .m0_rvalid(m0_rvalid), .m0_rready(m0_rready),
        .m1_awid(m1_awid), .m1_awaddr(m1_awaddr), .m1_awlen(m1_awlen), .m1_awsize(m1_awsize),
        .m1_awburst(m1_awburst), .m1_awvalid(m1_awvalid), .m1_awready(m1_awready),
        .m1_wdata(m1_wdata), .m1_wstrb(m1_wstrb), .m1_wlast(m1_wlast), .m1_wvalid(m1_wvalid),
        .m1_wready(m1_wready),
        .m1_bid(m1_bid), .m1_bresp(m1_bresp), .m1_bvalid(m1_bvalid), .m1_bready(m1_bready),
        .m1_arid(m1_arid), .m1_araddr(m1_araddr), .m1_arlen(m1_arlen), .m1_arsize(m1_arsize),
        .m1_arburst(m1_arburst), .m1_arvalid(m1_arvalid), .m1_arready(m1_arready),
        .m1_rid(m1_rid), .m1_rdata(m1_rdata), .m1_rresp(m1_rresp), .m1_rlast(m1_rlast),
        .m1_rvalid(m1_rvalid), .m1_rready(m1_rready),
        .s0_awid(s0_awid), .s0_awaddr(s0_awaddr), .s0_awlen(s0_awlen), .s0_awsize(s0_awsize),
        .s0_awburst(s0_awburst), .s0_awvalid(s0_awvalid), .s0_awready(s0_awready),
        .s0_wdata(s0_wdata), .s0_wstrb(s0_wstrb), .s0_wlast(s0_wlast), .s0_wvalid(s0_wvalid),
        .s0_wready(s0_wready),
        .s0_bid(s0_bid), .s0_bresp(s0_bresp), .s0_bvalid(s0_bvalid), .s0_bready(s0_bready),
        .s0_arid(s0_arid), .s0_araddr(s0_araddr), .s0_arlen(s0_arlen), .s0_arsize(s0_arsize),
        .s0_arburst(s0_arburst), .s0_arvalid(s0_arvalid), .s0_arready(s0_arready),
        .s0_rid(s0_rid), .s0_rdata(s0_rdata), .s0_rresp(s0_rresp), .s0_rlast(s0_rlast),
        .s0_rvalid(s0_rvalid), .s0_rready(s0_rready),
        .s1_awid(s1_awid), .s1_awaddr(s1_awaddr), .s1_awlen(s1_awlen), .s1_awsize(s1_awsize),
        .s1_awburst(s1_awburst), .s1_awvalid(s1_awvalid), .s1_awready(s1_awready),
        .s1_wdata(s1_wdata), .s1_wstrb(s1_wstrb), .s1_wlast(s1_wlast), .s1_wvalid(s1_wvalid),
        .s1_wready(s1_wready),
        .s1_bid(s1_bid), .s1_bresp(s1_bresp), .s1_bvalid(s1_bvalid), .s1_bready(s1_bready),
        .s1_arid(s1_arid), .s1_araddr(s1_araddr), .s1_arlen(s1_arlen), .s1_arsize(s1_arsize),
        .s1_arburst(s1_arburst), .s1_arvalid(s1_arvalid), .s1_arready(s1_arready),
        .s1_rid(s1_rid), .s1_rdata(s1_rdata), .s1_rresp(s1_rresp), .s1_rlast(s1_rlast),
        .s1_rvalid(s1_rvalid), .s1_rready(s1_rready)
    );

`ifdef MM_STALL
    // =================================================================
    // So na simulacao UVM (sim/Makefile: -define MM_STALL; plano 7.11, D4):
    // backpressure aleatoria (tb/common/axi_rand_stall.v) entre o DMA e a
    // porta M1 do xbar e entre a porta S0 do xbar e a DMEM. Ligada em tempo
    // de execucao por +STALL (semente +STALL_SEED=<n>, padrao +SEED); sem
    // +STALL os dois modulos sao transparentes. Sem o define, o top e o de
    // sempre (ramo `else abaixo).
    //   m1d_* : DMA (master) <-> stall      s0m_* : stall <-> axi_mem_ctrl
    // =================================================================
    reg        stall_en;
    reg [31:0] stall_seed;
    integer    stall_arg;
    // Sem desvios: o $value$plusargs so altera a variavel se o plusarg existir,
    // entao a ordem da a prioridade (+STALL_SEED > +SEED > 1).
    initial begin
        stall_en   = $test$plusargs("STALL");
        stall_seed = 32'd1;
        stall_arg  = $value$plusargs("SEED=%d", stall_seed);
        stall_arg  = $value$plusargs("STALL_SEED=%d", stall_seed);
    end

    wire [0:0]  m1d_awid, m1d_bid, m1d_arid, m1d_rid;
    wire [31:0] m1d_awaddr, m1d_wdata, m1d_araddr, m1d_rdata;
    wire [7:0]  m1d_awlen, m1d_arlen;
    wire [2:0]  m1d_awsize, m1d_arsize;
    wire [1:0]  m1d_awburst, m1d_arburst, m1d_bresp, m1d_rresp;
    wire [3:0]  m1d_wstrb;
    wire        m1d_awvalid, m1d_awready, m1d_wlast, m1d_wvalid, m1d_wready, m1d_bvalid, m1d_bready;
    wire        m1d_arvalid, m1d_arready, m1d_rlast, m1d_rvalid, m1d_rready;

    wire [1:0]  s0m_awid, s0m_bid, s0m_arid, s0m_rid;
    wire [31:0] s0m_awaddr, s0m_wdata, s0m_araddr, s0m_rdata;
    wire [7:0]  s0m_awlen, s0m_arlen;
    wire [2:0]  s0m_awsize, s0m_arsize;
    wire [1:0]  s0m_awburst, s0m_arburst, s0m_bresp, s0m_rresp;
    wire [3:0]  s0m_wstrb;
    wire        s0m_awvalid, s0m_awready, s0m_wlast, s0m_wvalid, s0m_wready, s0m_bvalid, s0m_bready;
    wire        s0m_arvalid, s0m_arready, s0m_rlast, s0m_rvalid, s0m_rready;

    axi_rand_stall #(.ID_W(1)) u_stall_m1 (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(stall_seed),
        .m_awid(m1d_awid), .m_awaddr(m1d_awaddr), .m_awlen(m1d_awlen), .m_awsize(m1d_awsize),
        .m_awburst(m1d_awburst), .m_awvalid(m1d_awvalid), .m_awready(m1d_awready),
        .m_wdata(m1d_wdata), .m_wstrb(m1d_wstrb), .m_wlast(m1d_wlast), .m_wvalid(m1d_wvalid),
        .m_wready(m1d_wready),
        .m_bid(m1d_bid), .m_bresp(m1d_bresp), .m_bvalid(m1d_bvalid), .m_bready(m1d_bready),
        .m_arid(m1d_arid), .m_araddr(m1d_araddr), .m_arlen(m1d_arlen), .m_arsize(m1d_arsize),
        .m_arburst(m1d_arburst), .m_arvalid(m1d_arvalid), .m_arready(m1d_arready),
        .m_rid(m1d_rid), .m_rdata(m1d_rdata), .m_rresp(m1d_rresp), .m_rlast(m1d_rlast),
        .m_rvalid(m1d_rvalid), .m_rready(m1d_rready),
        .s_awid(m1_awid), .s_awaddr(m1_awaddr), .s_awlen(m1_awlen), .s_awsize(m1_awsize),
        .s_awburst(m1_awburst), .s_awvalid(m1_awvalid), .s_awready(m1_awready),
        .s_wdata(m1_wdata), .s_wstrb(m1_wstrb), .s_wlast(m1_wlast), .s_wvalid(m1_wvalid),
        .s_wready(m1_wready),
        .s_bid(m1_bid), .s_bresp(m1_bresp), .s_bvalid(m1_bvalid), .s_bready(m1_bready),
        .s_arid(m1_arid), .s_araddr(m1_araddr), .s_arlen(m1_arlen), .s_arsize(m1_arsize),
        .s_arburst(m1_arburst), .s_arvalid(m1_arvalid), .s_arready(m1_arready),
        .s_rid(m1_rid), .s_rdata(m1_rdata), .s_rresp(m1_rresp), .s_rlast(m1_rlast),
        .s_rvalid(m1_rvalid), .s_rready(m1_rready)
    );

    axi_rand_stall #(.ID_W(2)) u_stall_s0 (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(stall_seed ^ 32'h5A5A_A5A5),
        .m_awid(s0_awid), .m_awaddr(s0_awaddr), .m_awlen(s0_awlen), .m_awsize(s0_awsize),
        .m_awburst(s0_awburst), .m_awvalid(s0_awvalid), .m_awready(s0_awready),
        .m_wdata(s0_wdata), .m_wstrb(s0_wstrb), .m_wlast(s0_wlast), .m_wvalid(s0_wvalid),
        .m_wready(s0_wready),
        .m_bid(s0_bid), .m_bresp(s0_bresp), .m_bvalid(s0_bvalid), .m_bready(s0_bready),
        .m_arid(s0_arid), .m_araddr(s0_araddr), .m_arlen(s0_arlen), .m_arsize(s0_arsize),
        .m_arburst(s0_arburst), .m_arvalid(s0_arvalid), .m_arready(s0_arready),
        .m_rid(s0_rid), .m_rdata(s0_rdata), .m_rresp(s0_rresp), .m_rlast(s0_rlast),
        .m_rvalid(s0_rvalid), .m_rready(s0_rready),
        .s_awid(s0m_awid), .s_awaddr(s0m_awaddr), .s_awlen(s0m_awlen), .s_awsize(s0m_awsize),
        .s_awburst(s0m_awburst), .s_awvalid(s0m_awvalid), .s_awready(s0m_awready),
        .s_wdata(s0m_wdata), .s_wstrb(s0m_wstrb), .s_wlast(s0m_wlast), .s_wvalid(s0m_wvalid),
        .s_wready(s0m_wready),
        .s_bid(s0m_bid), .s_bresp(s0m_bresp), .s_bvalid(s0m_bvalid), .s_bready(s0m_bready),
        .s_arid(s0m_arid), .s_araddr(s0m_araddr), .s_arlen(s0m_arlen), .s_arsize(s0m_arsize),
        .s_arburst(s0m_arburst), .s_arvalid(s0m_arvalid), .s_arready(s0m_arready),
        .s_rid(s0m_rid), .s_rdata(s0m_rdata), .s_rresp(s0m_rresp), .s_rlast(s0m_rlast),
        .s_rvalid(s0m_rvalid), .s_rready(s0m_rready)
    );

    // S0: DMEM, atras do stall
    axi_mem_ctrl #(.ID_W(2), .MEM_WORDS(16384), .INIT_FILE(DMEM_INIT)) u_mem (
        .clk(clk), .rst_n(rst_n),
        .awid(s0m_awid), .awaddr(s0m_awaddr), .awlen(s0m_awlen), .awsize(s0m_awsize),
        .awburst(s0m_awburst), .awvalid(s0m_awvalid), .awready(s0m_awready),
        .wdata(s0m_wdata), .wstrb(s0m_wstrb), .wlast(s0m_wlast), .wvalid(s0m_wvalid), .wready(s0m_wready),
        .bid(s0m_bid), .bresp(s0m_bresp), .bvalid(s0m_bvalid), .bready(s0m_bready),
        .arid(s0m_arid), .araddr(s0m_araddr), .arlen(s0m_arlen), .arsize(s0m_arsize),
        .arburst(s0m_arburst), .arvalid(s0m_arvalid), .arready(s0m_arready),
        .rid(s0m_rid), .rdata(s0m_rdata), .rresp(s0m_rresp), .rlast(s0m_rlast), .rvalid(s0m_rvalid),
        .rready(s0m_rready)
    );
`else
    // =================================================================
    // S0: DMEM
    // =================================================================
    axi_mem_ctrl #(.ID_W(2), .MEM_WORDS(16384), .INIT_FILE(DMEM_INIT)) u_mem (
        .clk(clk), .rst_n(rst_n),
        .awid(s0_awid), .awaddr(s0_awaddr), .awlen(s0_awlen), .awsize(s0_awsize),
        .awburst(s0_awburst), .awvalid(s0_awvalid), .awready(s0_awready),
        .wdata(s0_wdata), .wstrb(s0_wstrb), .wlast(s0_wlast), .wvalid(s0_wvalid), .wready(s0_wready),
        .bid(s0_bid), .bresp(s0_bresp), .bvalid(s0_bvalid), .bready(s0_bready),
        .arid(s0_arid), .araddr(s0_araddr), .arlen(s0_arlen), .arsize(s0_arsize),
        .arburst(s0_arburst), .arvalid(s0_arvalid), .arready(s0_arready),
        .rid(s0_rid), .rdata(s0_rdata), .rresp(s0_rresp), .rlast(s0_rlast), .rvalid(s0_rvalid),
        .rready(s0_rready)
    );
`endif

    // =================================================================
    // DMA (M1 + S1) e acelerador
    // =================================================================
    wire          buf_a_we, buf_b_we, buf_bank;
    wire [IW-1:0] buf_row;
    wire [WW-1:0] buf_word;
    wire [31:0]   buf_wdata;
    wire          tile_start, tile_bank, first_k, last_k;
    wire          acc_busy, acc_active, tile_done, c_valid, c_release, c_rd;
    wire [IW-1:0] c_row, c_col;
    wire [31:0]   c_rdata;

    dma #(
        .ARRAY_SIZE (ARRAY_SIZE),
        .PINGPONG   (PINGPONG),
        .MAX_BURST  (MAX_BURST),
        .ID_W       (1),
        .S_ID_W     (2)
    ) u_dma (
        .clk(clk), .rst_n(rst_n), .irq(irq),
        .s_awid(s1_awid), .s_awaddr(s1_awaddr), .s_awlen(s1_awlen), .s_awsize(s1_awsize),
        .s_awburst(s1_awburst), .s_awvalid(s1_awvalid), .s_awready(s1_awready),
        .s_wdata(s1_wdata), .s_wstrb(s1_wstrb), .s_wlast(s1_wlast), .s_wvalid(s1_wvalid),
        .s_wready(s1_wready),
        .s_bid(s1_bid), .s_bresp(s1_bresp), .s_bvalid(s1_bvalid), .s_bready(s1_bready),
        .s_arid(s1_arid), .s_araddr(s1_araddr), .s_arlen(s1_arlen), .s_arsize(s1_arsize),
        .s_arburst(s1_arburst), .s_arvalid(s1_arvalid), .s_arready(s1_arready),
        .s_rid(s1_rid), .s_rdata(s1_rdata), .s_rresp(s1_rresp), .s_rlast(s1_rlast),
        .s_rvalid(s1_rvalid), .s_rready(s1_rready),
`ifdef MM_STALL
        // master do DMA no lado m1d_* do u_stall_m1
        .m_awid(m1d_awid), .m_awaddr(m1d_awaddr), .m_awlen(m1d_awlen), .m_awsize(m1d_awsize),
        .m_awburst(m1d_awburst), .m_awlock(), .m_awcache(), .m_awprot(),
        .m_awvalid(m1d_awvalid), .m_awready(m1d_awready),
        .m_wdata(m1d_wdata), .m_wstrb(m1d_wstrb), .m_wlast(m1d_wlast), .m_wvalid(m1d_wvalid),
        .m_wready(m1d_wready),
        .m_bid(m1d_bid), .m_bresp(m1d_bresp), .m_bvalid(m1d_bvalid), .m_bready(m1d_bready),
        .m_arid(m1d_arid), .m_araddr(m1d_araddr), .m_arlen(m1d_arlen), .m_arsize(m1d_arsize),
        .m_arburst(m1d_arburst), .m_arlock(), .m_arcache(), .m_arprot(),
        .m_arvalid(m1d_arvalid), .m_arready(m1d_arready),
        .m_rid(m1d_rid), .m_rdata(m1d_rdata), .m_rresp(m1d_rresp), .m_rlast(m1d_rlast),
        .m_rvalid(m1d_rvalid), .m_rready(m1d_rready),
`else
        .m_awid(m1_awid), .m_awaddr(m1_awaddr), .m_awlen(m1_awlen), .m_awsize(m1_awsize),
        .m_awburst(m1_awburst), .m_awlock(), .m_awcache(), .m_awprot(),
        .m_awvalid(m1_awvalid), .m_awready(m1_awready),
        .m_wdata(m1_wdata), .m_wstrb(m1_wstrb), .m_wlast(m1_wlast), .m_wvalid(m1_wvalid),
        .m_wready(m1_wready),
        .m_bid(m1_bid), .m_bresp(m1_bresp), .m_bvalid(m1_bvalid), .m_bready(m1_bready),
        .m_arid(m1_arid), .m_araddr(m1_araddr), .m_arlen(m1_arlen), .m_arsize(m1_arsize),
        .m_arburst(m1_arburst), .m_arlock(), .m_arcache(), .m_arprot(),
        .m_arvalid(m1_arvalid), .m_arready(m1_arready),
        .m_rid(m1_rid), .m_rdata(m1_rdata), .m_rresp(m1_rresp), .m_rlast(m1_rlast),
        .m_rvalid(m1_rvalid), .m_rready(m1_rready),
`endif
        .buf_a_we(buf_a_we), .buf_b_we(buf_b_we), .buf_bank(buf_bank), .buf_row(buf_row),
        .buf_word(buf_word), .buf_wdata(buf_wdata),
        .tile_start(tile_start), .tile_bank(tile_bank), .first_k(first_k), .last_k(last_k),
        .busy(acc_busy), .acc_active(acc_active), .tile_done(tile_done),
        .c_valid(c_valid), .c_release(c_release), .c_rd(c_rd), .c_row(c_row), .c_col(c_col),
        .c_rdata(c_rdata)
    );

    accel #(.ARRAY_SIZE(ARRAY_SIZE), .PINGPONG(PINGPONG)) u_accel (
        .clk(clk), .rst_n(rst_n),
        .buf_a_we(buf_a_we), .buf_b_we(buf_b_we), .buf_bank(buf_bank), .buf_row(buf_row),
        .buf_word(buf_word), .buf_wdata(buf_wdata),
        .tile_start(tile_start), .tile_bank(tile_bank), .first_k(first_k), .last_k(last_k),
        .busy(acc_busy), .acc_active(acc_active), .tile_done(tile_done),
        .c_valid(c_valid), .c_release(c_release), .c_rd(c_rd), .c_row(c_row), .c_col(c_col),
        .c_rdata(c_rdata)
    );

endmodule

`default_nettype wire
