`timescale 1ns/1ps
`default_nettype none

// TB-XBAR (MAS 16.2, passo 9 da secao 17): axi_xbar com 2 masters e 2 slaves reais.
//
//   u_m0 -> stall -> [chk] -> M0 \                 / S0 -> [chk] -> stall -> axi_mem_ctrl (0x1...)
//                                 >-- axi_xbar --<
//   u_m1 -> stall -> [chk] -> M1 /                 \ S1 -> [chk] -> stall -> axi_mem_ctrl (0x4...)
//                                                    (slave padrao interno -> DECERR)
//
// Os dois slaves sao instancias do axi_mem_ctrl (ele nao decodifica addr[31:28],
// entao serve de S1 tambem). Cada memoria tem uma copia de referencia aqui.
// Os 4 axi_checker ficam nas portas do DUT, com o perfil ligado (MAS 4.2):
// no lado slave eles tambem provam a trava (1 leitura e 1 escrita em andamento
// por slave). Um placar de roteamento confere cada handshake nos dois sentidos:
// AR/AW/W que entram em um master saem no slave certo no mesmo ciclo, com o
// mesmo payload e ID {master, AxID}; R/B que saem de um slave chegam ao master
// dono com o ID original; nada aparece em um slave sem ter vindo de um master.
//
// Testes:
//   1. decodificacao: cada master escreve e rele S0 e S1 (1 a 16 beats, ID 0 e 1)
//   2. slave padrao: leitura e escrita em burst fora do mapa -> DECERR em todos os
//      beats, RDATA = 0, W consumido ate WLAST; SLVERR do slave passa intacto
//   3. round-robin: os dois masters disputam o mesmo slave; a grant alterna
//   4. trava: o 2o master so recebe a grant depois do RLAST / do B do 1o
//   5. concorrencia: M0 e M1 em slaves diferentes andam ao mesmo tempo; leitura e
//      escrita do mesmo master em slaves diferentes; W antes e depois do AW
//   6. trafego aleatorio dos dois masters em paralelo (S0, S1 e fora do mapa)
// Plusargs: +STALL (backpressure aleatoria nas 4 pontas), +SEED=<s>, +NRAND=<n>,
//           +VCD=<arq>
// Os testes 3 e 5 conferem a ordem exata da grant e a sobreposicao so sem +STALL.

// =====================================================================
// Master do TB: um burst de escrita ou de leitura por vez em cada direcao
// (leitura e escrita podem andar juntas, como permite o perfil)
// =====================================================================
module xbar_tb_master #(
    parameter IDX = 0
)(
    input  wire        clk,
    input  wire        rst_n,
    output reg  [0:0]  awid,
    output reg  [31:0] awaddr,
    output reg  [7:0]  awlen,
    output reg  [2:0]  awsize,
    output reg  [1:0]  awburst,
    output reg         awvalid,
    input  wire        awready,
    output reg  [31:0] wdata,
    output reg  [3:0]  wstrb,
    output reg         wlast,
    output reg         wvalid,
    input  wire        wready,
    input  wire [0:0]  bid,
    input  wire [1:0]  bresp,
    input  wire        bvalid,
    output reg         bready,
    output reg  [0:0]  arid,
    output reg  [31:0] araddr,
    output reg  [7:0]  arlen,
    output reg  [2:0]  arsize,
    output reg  [1:0]  arburst,
    output reg         arvalid,
    input  wire        arready,
    input  wire [0:0]  rid,
    input  wire [31:0] rdata,
    input  wire [1:0]  rresp,
    input  wire        rlast,
    input  wire        rvalid,
    output reg         rready
);
    localparam TIMEOUT = 3000;

    integer cyc = 0;
    always @(posedge clk) cyc = cyc + 1;

    initial begin
        awid = 0; awaddr = 0; awlen = 0; awsize = 3'b010; awburst = 2'b01; awvalid = 0;
        wdata = 0; wstrb = 4'hF; wlast = 0; wvalid = 0; bready = 0;
        arid = 0; araddr = 0; arlen = 0; arsize = 3'b010; arburst = 2'b01; arvalid = 0;
        rready = 0;
    end

    // ---------------------------------------------------------------- escrita
    reg [31:0] wbuf [0:15];
    reg [3:0]  sbuf [0:15];
    reg [1:0]  w_resp;
    reg [0:0]  w_bid;
    integer    w_nbeats, w_aw_cyc, w_first_cyc, w_b_cyc, w_timeout;

    // Dados do burst: funcao do salt e do beat; com strb_on, WSTRB varia por beat
    task fill_wbuf;
        input [31:0] salt;
        input [7:0]  len;
        input        strb_on;
        integer b;
        begin
            for (b = 0; b < 16; b = b + 1) begin
                wbuf[b] = (salt * 32'h9E37_79B1) ^ (b * 32'h0100_0193) ^ (IDX * 32'h0100_0000);
                sbuf[b] = strb_on ? (salt[3:0] + b * 7) : 4'hF;
            end
        end
    endtask

    // AW em aw_st ciclos e W em w_st ciclos depois do inicio (um dos dois = 0):
    // W antes do AW e permitido, o master nao espera WREADY para dar AWVALID.
    task wr_burst;
        input [31:0]  addr;
        input [7:0]   len;
        input [0:0]   id;
        input integer aw_st;
        input integer w_st;
        integer beat, k, t0;
        reg aw_done, w_done, b_done, aw_on, w_on, aw_hs, w_hs;
        begin
            @(posedge clk);
            awid    <= id;
            awaddr  <= addr;
            awlen   <= len;
            awsize  <= 3'b010;
            awburst <= 2'b01;
            aw_on   = (aw_st == 0);
            w_on    = (w_st == 0);
            awvalid <= aw_on;
            wdata   <= wbuf[0];
            wstrb   <= sbuf[0];
            wlast   <= (len == 8'd0);
            wvalid  <= w_on;
            bready  <= 1'b1;
            aw_done = 1'b0; w_done = 1'b0; b_done = 1'b0;
            beat = 0; k = 0; w_nbeats = 0; w_timeout = 0; t0 = cyc;
            w_aw_cyc = -1; w_first_cyc = -1; w_b_cyc = -1;
            while (!(aw_done && w_done && b_done)) begin
                @(negedge clk);
                aw_hs = awvalid & awready;
                w_hs  = wvalid & wready;
                if (aw_hs) w_aw_cyc = cyc;
                if (w_hs) begin
                    if (w_nbeats == 0) w_first_cyc = cyc;
                    w_nbeats = w_nbeats + 1;
                end
                if (bvalid && bready) begin
                    b_done  = 1'b1;
                    w_resp  = bresp;
                    w_bid   = bid;
                    w_b_cyc = cyc;
                end
                @(posedge clk);
                k = k + 1;
                if (aw_hs) begin
                    awvalid <= 1'b0;
                    aw_done = 1'b1;
                end else if (!aw_done && !aw_on && k >= aw_st) begin
                    awvalid <= 1'b1;
                    aw_on = 1'b1;
                end
                if (w_hs) begin
                    if (beat == len) begin
                        wvalid <= 1'b0;
                        wlast  <= 1'b0;
                        w_done = 1'b1;
                    end else begin
                        beat = beat + 1;
                        wdata <= wbuf[beat];
                        wstrb <= sbuf[beat];
                        wlast <= (beat == len);
                    end
                end else if (!w_done && !w_on && k >= w_st) begin
                    wvalid <= 1'b1;
                    w_on = 1'b1;
                end
                if (b_done) bready <= 1'b0;
                if (cyc - t0 > TIMEOUT) begin
                    w_timeout = 1;
                    awvalid <= 1'b0; wvalid <= 1'b0; bready <= 1'b0;
                    aw_done = 1'b1; w_done = 1'b1; b_done = 1'b1;
                end
            end
        end
    endtask

    // ---------------------------------------------------------------- leitura
    reg [31:0] rbuf  [0:15];
    reg [1:0]  rrbuf [0:15];
    integer    r_n, r_ar_cyc, r_first_cyc, r_last_cyc, r_bad_last, r_bad_id, r_timeout;

    task rd_burst;
        input [31:0] addr;
        input [7:0]  len;
        input [0:0]  id;
        integer t0;
        reg ar_hs, done;
        begin
            @(posedge clk);
            arid    <= id;
            araddr  <= addr;
            arlen   <= len;
            arsize  <= 3'b010;
            arburst <= 2'b01;
            arvalid <= 1'b1;
            rready  <= 1'b1;
            done = 1'b0; r_n = 0; r_bad_last = 0; r_bad_id = 0; r_timeout = 0; t0 = cyc;
            r_ar_cyc = -1; r_first_cyc = -1; r_last_cyc = -1;
            while (!done) begin
                @(negedge clk);
                ar_hs = arvalid & arready;
                if (ar_hs) r_ar_cyc = cyc;
                if (rvalid && rready) begin
                    if (r_n == 0) r_first_cyc = cyc;
                    r_last_cyc = cyc;
                    if (r_n < 16) begin
                        rbuf[r_n]  = rdata;
                        rrbuf[r_n] = rresp;
                    end
                    if (rid !== id) r_bad_id = r_bad_id + 1;
                    if (rlast !== (r_n == len)) r_bad_last = r_bad_last + 1;
                    r_n = r_n + 1;
                    if (rlast || r_n > len) done = 1'b1;
                end
                @(posedge clk);
                if (ar_hs) arvalid <= 1'b0;
                if (cyc - t0 > TIMEOUT) begin
                    r_timeout = 1;
                    arvalid <= 1'b0;
                    done = 1'b1;
                end
            end
            rready <= 1'b0;
        end
    endtask

    // ---------------------------------------------------------------- back-to-back
    // count transacoes de len+1 beats em enderecos seguidos a partir de base.
    // A proxima AR (ou AW + W) sai na mesma borda do handshake do RLAST (ou do B):
    // e o pior caso para o arbitro, que ve os dois masters pedindo ao mesmo tempo
    // quando a grant e liberada (o DMA faz isso com a fila de comandos).
    reg [31:0] bbuf [0:255];   // dados lidos / escritos, na ordem
    reg [1:0]  bresp_buf [0:255];
    integer    bb_n, bb_bad, bb_timeout;

    task rd_b2b;
        input [31:0]  base;
        input integer count;
        input [7:0]   len;
        input [0:0]   id;
        integer beat, done_cnt, t0;
        reg ar_hs, r_hs, last;
        begin
            @(posedge clk);
            arid    <= id;
            araddr  <= base;
            arlen   <= len;
            arsize  <= 3'b010;
            arburst <= 2'b01;
            arvalid <= 1'b1;
            rready  <= 1'b1;
            beat = 0; done_cnt = 0; bb_n = 0; bb_bad = 0; bb_timeout = 0; t0 = cyc;
            while (done_cnt < count) begin
                @(negedge clk);
                ar_hs = arvalid & arready;
                r_hs  = rvalid & rready;
                last  = rlast;
                if (r_hs) begin
                    if (bb_n < 256) begin bbuf[bb_n] = rdata; bresp_buf[bb_n] = rresp; end
                    bb_n = bb_n + 1;
                    if (rid !== id) bb_bad = bb_bad + 1;
                    if (rlast !== (beat == len)) bb_bad = bb_bad + 1;
                    beat = beat + 1;
                end
                @(posedge clk);
                if (ar_hs) arvalid <= 1'b0;
                if (r_hs && last) begin
                    done_cnt = done_cnt + 1;
                    beat = 0;
                    if (done_cnt < count) begin
                        araddr  <= base + done_cnt * (len + 1) * 4;
                        arvalid <= 1'b1;
                    end
                end
                if (cyc - t0 > TIMEOUT * count) begin
                    bb_timeout = 1;
                    arvalid <= 1'b0;
                    done_cnt = count;
                end
            end
            rready <= 1'b0;
        end
    endtask

    task wr_b2b;
        input [31:0]  base;
        input integer count;
        input [7:0]   len;
        input [0:0]   id;
        input [31:0]  salt;
        integer beat, done_cnt, t0, i;
        reg aw_hs, w_hs, b_hs;
        begin
            for (i = 0; i < 256; i = i + 1)
                bbuf[i] = (salt * 32'h9E37_79B1) ^ (i * 32'h0100_0193) ^ (IDX * 32'h0100_0000);
            @(posedge clk);
            awid    <= id;
            awaddr  <= base;
            awlen   <= len;
            awsize  <= 3'b010;
            awburst <= 2'b01;
            awvalid <= 1'b1;
            wdata   <= bbuf[0];
            wstrb   <= 4'hF;
            wlast   <= (len == 8'd0);
            wvalid  <= 1'b1;
            bready  <= 1'b1;
            beat = 0; done_cnt = 0; bb_n = 0; bb_bad = 0; bb_timeout = 0; t0 = cyc;
            while (done_cnt < count) begin
                @(negedge clk);
                aw_hs = awvalid & awready;
                w_hs  = wvalid & wready;
                b_hs  = bvalid & bready;
                if (b_hs) begin
                    bresp_buf[done_cnt] = bresp;
                    if (bid !== id) bb_bad = bb_bad + 1;
                end
                @(posedge clk);
                if (aw_hs) awvalid <= 1'b0;
                if (w_hs) begin
                    bb_n = bb_n + 1;
                    if (beat == len) begin
                        wvalid <= 1'b0;
                        wlast  <= 1'b0;
                    end else begin
                        beat = beat + 1;
                        wdata <= bbuf[done_cnt * (len + 1) + beat];
                        wlast <= (beat == len);
                    end
                end
                if (b_hs) begin
                    done_cnt = done_cnt + 1;
                    beat = 0;
                    if (done_cnt < count) begin
                        awaddr  <= base + done_cnt * (len + 1) * 4;
                        awvalid <= 1'b1;
                        wdata   <= bbuf[done_cnt * (len + 1)];
                        wlast   <= (len == 8'd0);
                        wvalid  <= 1'b1;
                    end
                end
                if (cyc - t0 > TIMEOUT * count) begin
                    bb_timeout = 1;
                    awvalid <= 1'b0; wvalid <= 1'b0;
                    done_cnt = count;
                end
            end
            bready <= 1'b0;
        end
    endtask
endmodule

// =====================================================================
// Bancada
// =====================================================================
module tb_axi_xbar;

    localparam MEM_WORDS = 16384;
    localparam STALL_PCT = 40;
    localparam [31:0] S0_BASE = 32'h1000_0000;
    localparam [31:0] S1_BASE = 32'h4000_0000;
    localparam [1:0]  OKAY = 2'b00, SLVERR = 2'b10, DECERR = 2'b11;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    reg        stall_en = 1'b0;
    reg [31:0] seed     = 32'd1;

    // TB master -> stall (mN_*), stall -> DUT (xN_*): ID de 1 bit
    wire m0_awid;
    wire [31:0] m0_awaddr;
    wire [7:0] m0_awlen;
    wire [2:0] m0_awsize;
    wire [1:0] m0_awburst;
    wire m0_awvalid;
    wire m0_awready;
    wire [31:0] m0_wdata;
    wire [3:0] m0_wstrb;
    wire m0_wlast;
    wire m0_wvalid;
    wire m0_wready;
    wire m0_bid;
    wire [1:0] m0_bresp;
    wire m0_bvalid;
    wire m0_bready;
    wire m0_arid;
    wire [31:0] m0_araddr;
    wire [7:0] m0_arlen;
    wire [2:0] m0_arsize;
    wire [1:0] m0_arburst;
    wire m0_arvalid;
    wire m0_arready;
    wire m0_rid;
    wire [31:0] m0_rdata;
    wire [1:0] m0_rresp;
    wire m0_rlast;
    wire m0_rvalid;
    wire m0_rready;
    wire m1_awid;
    wire [31:0] m1_awaddr;
    wire [7:0] m1_awlen;
    wire [2:0] m1_awsize;
    wire [1:0] m1_awburst;
    wire m1_awvalid;
    wire m1_awready;
    wire [31:0] m1_wdata;
    wire [3:0] m1_wstrb;
    wire m1_wlast;
    wire m1_wvalid;
    wire m1_wready;
    wire m1_bid;
    wire [1:0] m1_bresp;
    wire m1_bvalid;
    wire m1_bready;
    wire m1_arid;
    wire [31:0] m1_araddr;
    wire [7:0] m1_arlen;
    wire [2:0] m1_arsize;
    wire [1:0] m1_arburst;
    wire m1_arvalid;
    wire m1_arready;
    wire m1_rid;
    wire [31:0] m1_rdata;
    wire [1:0] m1_rresp;
    wire m1_rlast;
    wire m1_rvalid;
    wire m1_rready;
    wire x0_awid;
    wire [31:0] x0_awaddr;
    wire [7:0] x0_awlen;
    wire [2:0] x0_awsize;
    wire [1:0] x0_awburst;
    wire x0_awvalid;
    wire x0_awready;
    wire [31:0] x0_wdata;
    wire [3:0] x0_wstrb;
    wire x0_wlast;
    wire x0_wvalid;
    wire x0_wready;
    wire x0_bid;
    wire [1:0] x0_bresp;
    wire x0_bvalid;
    wire x0_bready;
    wire x0_arid;
    wire [31:0] x0_araddr;
    wire [7:0] x0_arlen;
    wire [2:0] x0_arsize;
    wire [1:0] x0_arburst;
    wire x0_arvalid;
    wire x0_arready;
    wire x0_rid;
    wire [31:0] x0_rdata;
    wire [1:0] x0_rresp;
    wire x0_rlast;
    wire x0_rvalid;
    wire x0_rready;
    wire x1_awid;
    wire [31:0] x1_awaddr;
    wire [7:0] x1_awlen;
    wire [2:0] x1_awsize;
    wire [1:0] x1_awburst;
    wire x1_awvalid;
    wire x1_awready;
    wire [31:0] x1_wdata;
    wire [3:0] x1_wstrb;
    wire x1_wlast;
    wire x1_wvalid;
    wire x1_wready;
    wire x1_bid;
    wire [1:0] x1_bresp;
    wire x1_bvalid;
    wire x1_bready;
    wire x1_arid;
    wire [31:0] x1_araddr;
    wire [7:0] x1_arlen;
    wire [2:0] x1_arsize;
    wire [1:0] x1_arburst;
    wire x1_arvalid;
    wire x1_arready;
    wire x1_rid;
    wire [31:0] x1_rdata;
    wire [1:0] x1_rresp;
    wire x1_rlast;
    wire x1_rvalid;
    wire x1_rready;
    // DUT -> stall (yN_*), stall -> axi_mem_ctrl (zN_*): ID de 2 bits
    wire [1:0] y0_awid;
    wire [31:0] y0_awaddr;
    wire [7:0] y0_awlen;
    wire [2:0] y0_awsize;
    wire [1:0] y0_awburst;
    wire y0_awvalid;
    wire y0_awready;
    wire [31:0] y0_wdata;
    wire [3:0] y0_wstrb;
    wire y0_wlast;
    wire y0_wvalid;
    wire y0_wready;
    wire [1:0] y0_bid;
    wire [1:0] y0_bresp;
    wire y0_bvalid;
    wire y0_bready;
    wire [1:0] y0_arid;
    wire [31:0] y0_araddr;
    wire [7:0] y0_arlen;
    wire [2:0] y0_arsize;
    wire [1:0] y0_arburst;
    wire y0_arvalid;
    wire y0_arready;
    wire [1:0] y0_rid;
    wire [31:0] y0_rdata;
    wire [1:0] y0_rresp;
    wire y0_rlast;
    wire y0_rvalid;
    wire y0_rready;
    wire [1:0] y1_awid;
    wire [31:0] y1_awaddr;
    wire [7:0] y1_awlen;
    wire [2:0] y1_awsize;
    wire [1:0] y1_awburst;
    wire y1_awvalid;
    wire y1_awready;
    wire [31:0] y1_wdata;
    wire [3:0] y1_wstrb;
    wire y1_wlast;
    wire y1_wvalid;
    wire y1_wready;
    wire [1:0] y1_bid;
    wire [1:0] y1_bresp;
    wire y1_bvalid;
    wire y1_bready;
    wire [1:0] y1_arid;
    wire [31:0] y1_araddr;
    wire [7:0] y1_arlen;
    wire [2:0] y1_arsize;
    wire [1:0] y1_arburst;
    wire y1_arvalid;
    wire y1_arready;
    wire [1:0] y1_rid;
    wire [31:0] y1_rdata;
    wire [1:0] y1_rresp;
    wire y1_rlast;
    wire y1_rvalid;
    wire y1_rready;
    wire [1:0] z0_awid;
    wire [31:0] z0_awaddr;
    wire [7:0] z0_awlen;
    wire [2:0] z0_awsize;
    wire [1:0] z0_awburst;
    wire z0_awvalid;
    wire z0_awready;
    wire [31:0] z0_wdata;
    wire [3:0] z0_wstrb;
    wire z0_wlast;
    wire z0_wvalid;
    wire z0_wready;
    wire [1:0] z0_bid;
    wire [1:0] z0_bresp;
    wire z0_bvalid;
    wire z0_bready;
    wire [1:0] z0_arid;
    wire [31:0] z0_araddr;
    wire [7:0] z0_arlen;
    wire [2:0] z0_arsize;
    wire [1:0] z0_arburst;
    wire z0_arvalid;
    wire z0_arready;
    wire [1:0] z0_rid;
    wire [31:0] z0_rdata;
    wire [1:0] z0_rresp;
    wire z0_rlast;
    wire z0_rvalid;
    wire z0_rready;
    wire [1:0] z1_awid;
    wire [31:0] z1_awaddr;
    wire [7:0] z1_awlen;
    wire [2:0] z1_awsize;
    wire [1:0] z1_awburst;
    wire z1_awvalid;
    wire z1_awready;
    wire [31:0] z1_wdata;
    wire [3:0] z1_wstrb;
    wire z1_wlast;
    wire z1_wvalid;
    wire z1_wready;
    wire [1:0] z1_bid;
    wire [1:0] z1_bresp;
    wire z1_bvalid;
    wire z1_bready;
    wire [1:0] z1_arid;
    wire [31:0] z1_araddr;
    wire [7:0] z1_arlen;
    wire [2:0] z1_arsize;
    wire [1:0] z1_arburst;
    wire z1_arvalid;
    wire z1_arready;
    wire [1:0] z1_rid;
    wire [31:0] z1_rdata;
    wire [1:0] z1_rresp;
    wire z1_rlast;
    wire z1_rvalid;
    wire z1_rready;

    xbar_tb_master #(.IDX(0)) u_m0 (
        .clk(clk), .rst_n(rst_n),
        .awid(m0_awid), .awaddr(m0_awaddr), .awlen(m0_awlen), .awsize(m0_awsize),
        .awburst(m0_awburst), .awvalid(m0_awvalid), .awready(m0_awready), .wdata(m0_wdata),
        .wstrb(m0_wstrb), .wlast(m0_wlast), .wvalid(m0_wvalid), .wready(m0_wready),
        .bid(m0_bid), .bresp(m0_bresp), .bvalid(m0_bvalid), .bready(m0_bready), .arid(m0_arid),
        .araddr(m0_araddr), .arlen(m0_arlen), .arsize(m0_arsize), .arburst(m0_arburst),
        .arvalid(m0_arvalid), .arready(m0_arready), .rid(m0_rid), .rdata(m0_rdata),
        .rresp(m0_rresp), .rlast(m0_rlast), .rvalid(m0_rvalid), .rready(m0_rready)
    );

    axi_rand_stall #(.ID_W(1), .STALL_PCT(STALL_PCT)) u_stall_m0 (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(seed + 1),
        .m_awid(m0_awid), .m_awaddr(m0_awaddr), .m_awlen(m0_awlen), .m_awsize(m0_awsize),
        .m_awburst(m0_awburst), .m_awvalid(m0_awvalid), .m_awready(m0_awready),
        .m_wdata(m0_wdata), .m_wstrb(m0_wstrb), .m_wlast(m0_wlast), .m_wvalid(m0_wvalid),
        .m_wready(m0_wready), .m_bid(m0_bid), .m_bresp(m0_bresp), .m_bvalid(m0_bvalid),
        .m_bready(m0_bready), .m_arid(m0_arid), .m_araddr(m0_araddr), .m_arlen(m0_arlen),
        .m_arsize(m0_arsize), .m_arburst(m0_arburst), .m_arvalid(m0_arvalid),
        .m_arready(m0_arready), .m_rid(m0_rid), .m_rdata(m0_rdata), .m_rresp(m0_rresp),
        .m_rlast(m0_rlast), .m_rvalid(m0_rvalid), .m_rready(m0_rready),
        .s_awid(x0_awid), .s_awaddr(x0_awaddr), .s_awlen(x0_awlen), .s_awsize(x0_awsize),
        .s_awburst(x0_awburst), .s_awvalid(x0_awvalid), .s_awready(x0_awready),
        .s_wdata(x0_wdata), .s_wstrb(x0_wstrb), .s_wlast(x0_wlast), .s_wvalid(x0_wvalid),
        .s_wready(x0_wready), .s_bid(x0_bid), .s_bresp(x0_bresp), .s_bvalid(x0_bvalid),
        .s_bready(x0_bready), .s_arid(x0_arid), .s_araddr(x0_araddr), .s_arlen(x0_arlen),
        .s_arsize(x0_arsize), .s_arburst(x0_arburst), .s_arvalid(x0_arvalid),
        .s_arready(x0_arready), .s_rid(x0_rid), .s_rdata(x0_rdata), .s_rresp(x0_rresp),
        .s_rlast(x0_rlast), .s_rvalid(x0_rvalid), .s_rready(x0_rready)
    );

    axi_checker #(.ID_W(1), .CHECK_PROFILE(1), .NAME("xbar_m0")) u_chk_m0 (
        .clk(clk), .rst_n(rst_n),
        .awid(x0_awid), .awaddr(x0_awaddr), .awlen(x0_awlen), .awsize(x0_awsize),
        .awburst(x0_awburst), .awvalid(x0_awvalid), .awready(x0_awready), .wdata(x0_wdata),
        .wstrb(x0_wstrb), .wlast(x0_wlast), .wvalid(x0_wvalid), .wready(x0_wready),
        .bid(x0_bid), .bresp(x0_bresp), .bvalid(x0_bvalid), .bready(x0_bready), .arid(x0_arid),
        .araddr(x0_araddr), .arlen(x0_arlen), .arsize(x0_arsize), .arburst(x0_arburst),
        .arvalid(x0_arvalid), .arready(x0_arready), .rid(x0_rid), .rdata(x0_rdata),
        .rresp(x0_rresp), .rlast(x0_rlast), .rvalid(x0_rvalid), .rready(x0_rready)
    );

    xbar_tb_master #(.IDX(1)) u_m1 (
        .clk(clk), .rst_n(rst_n),
        .awid(m1_awid), .awaddr(m1_awaddr), .awlen(m1_awlen), .awsize(m1_awsize),
        .awburst(m1_awburst), .awvalid(m1_awvalid), .awready(m1_awready), .wdata(m1_wdata),
        .wstrb(m1_wstrb), .wlast(m1_wlast), .wvalid(m1_wvalid), .wready(m1_wready),
        .bid(m1_bid), .bresp(m1_bresp), .bvalid(m1_bvalid), .bready(m1_bready), .arid(m1_arid),
        .araddr(m1_araddr), .arlen(m1_arlen), .arsize(m1_arsize), .arburst(m1_arburst),
        .arvalid(m1_arvalid), .arready(m1_arready), .rid(m1_rid), .rdata(m1_rdata),
        .rresp(m1_rresp), .rlast(m1_rlast), .rvalid(m1_rvalid), .rready(m1_rready)
    );

    axi_rand_stall #(.ID_W(1), .STALL_PCT(STALL_PCT)) u_stall_m1 (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(seed + 12),
        .m_awid(m1_awid), .m_awaddr(m1_awaddr), .m_awlen(m1_awlen), .m_awsize(m1_awsize),
        .m_awburst(m1_awburst), .m_awvalid(m1_awvalid), .m_awready(m1_awready),
        .m_wdata(m1_wdata), .m_wstrb(m1_wstrb), .m_wlast(m1_wlast), .m_wvalid(m1_wvalid),
        .m_wready(m1_wready), .m_bid(m1_bid), .m_bresp(m1_bresp), .m_bvalid(m1_bvalid),
        .m_bready(m1_bready), .m_arid(m1_arid), .m_araddr(m1_araddr), .m_arlen(m1_arlen),
        .m_arsize(m1_arsize), .m_arburst(m1_arburst), .m_arvalid(m1_arvalid),
        .m_arready(m1_arready), .m_rid(m1_rid), .m_rdata(m1_rdata), .m_rresp(m1_rresp),
        .m_rlast(m1_rlast), .m_rvalid(m1_rvalid), .m_rready(m1_rready),
        .s_awid(x1_awid), .s_awaddr(x1_awaddr), .s_awlen(x1_awlen), .s_awsize(x1_awsize),
        .s_awburst(x1_awburst), .s_awvalid(x1_awvalid), .s_awready(x1_awready),
        .s_wdata(x1_wdata), .s_wstrb(x1_wstrb), .s_wlast(x1_wlast), .s_wvalid(x1_wvalid),
        .s_wready(x1_wready), .s_bid(x1_bid), .s_bresp(x1_bresp), .s_bvalid(x1_bvalid),
        .s_bready(x1_bready), .s_arid(x1_arid), .s_araddr(x1_araddr), .s_arlen(x1_arlen),
        .s_arsize(x1_arsize), .s_arburst(x1_arburst), .s_arvalid(x1_arvalid),
        .s_arready(x1_arready), .s_rid(x1_rid), .s_rdata(x1_rdata), .s_rresp(x1_rresp),
        .s_rlast(x1_rlast), .s_rvalid(x1_rvalid), .s_rready(x1_rready)
    );

    axi_checker #(.ID_W(1), .CHECK_PROFILE(1), .NAME("xbar_m1")) u_chk_m1 (
        .clk(clk), .rst_n(rst_n),
        .awid(x1_awid), .awaddr(x1_awaddr), .awlen(x1_awlen), .awsize(x1_awsize),
        .awburst(x1_awburst), .awvalid(x1_awvalid), .awready(x1_awready), .wdata(x1_wdata),
        .wstrb(x1_wstrb), .wlast(x1_wlast), .wvalid(x1_wvalid), .wready(x1_wready),
        .bid(x1_bid), .bresp(x1_bresp), .bvalid(x1_bvalid), .bready(x1_bready), .arid(x1_arid),
        .araddr(x1_araddr), .arlen(x1_arlen), .arsize(x1_arsize), .arburst(x1_arburst),
        .arvalid(x1_arvalid), .arready(x1_arready), .rid(x1_rid), .rdata(x1_rdata),
        .rresp(x1_rresp), .rlast(x1_rlast), .rvalid(x1_rvalid), .rready(x1_rready)
    );

    axi_xbar u_dut (
        .clk(clk), .rst_n(rst_n),
        .m0_awid(x0_awid), .m0_awaddr(x0_awaddr), .m0_awlen(x0_awlen), .m0_awsize(x0_awsize),
        .m0_awburst(x0_awburst), .m0_awvalid(x0_awvalid), .m0_awready(x0_awready),
        .m0_wdata(x0_wdata), .m0_wstrb(x0_wstrb), .m0_wlast(x0_wlast), .m0_wvalid(x0_wvalid),
        .m0_wready(x0_wready), .m0_bid(x0_bid), .m0_bresp(x0_bresp), .m0_bvalid(x0_bvalid),
        .m0_bready(x0_bready), .m0_arid(x0_arid), .m0_araddr(x0_araddr), .m0_arlen(x0_arlen),
        .m0_arsize(x0_arsize), .m0_arburst(x0_arburst), .m0_arvalid(x0_arvalid),
        .m0_arready(x0_arready), .m0_rid(x0_rid), .m0_rdata(x0_rdata), .m0_rresp(x0_rresp),
        .m0_rlast(x0_rlast), .m0_rvalid(x0_rvalid), .m0_rready(x0_rready),
        .m1_awid(x1_awid), .m1_awaddr(x1_awaddr), .m1_awlen(x1_awlen), .m1_awsize(x1_awsize),
        .m1_awburst(x1_awburst), .m1_awvalid(x1_awvalid), .m1_awready(x1_awready),
        .m1_wdata(x1_wdata), .m1_wstrb(x1_wstrb), .m1_wlast(x1_wlast), .m1_wvalid(x1_wvalid),
        .m1_wready(x1_wready), .m1_bid(x1_bid), .m1_bresp(x1_bresp), .m1_bvalid(x1_bvalid),
        .m1_bready(x1_bready), .m1_arid(x1_arid), .m1_araddr(x1_araddr), .m1_arlen(x1_arlen),
        .m1_arsize(x1_arsize), .m1_arburst(x1_arburst), .m1_arvalid(x1_arvalid),
        .m1_arready(x1_arready), .m1_rid(x1_rid), .m1_rdata(x1_rdata), .m1_rresp(x1_rresp),
        .m1_rlast(x1_rlast), .m1_rvalid(x1_rvalid), .m1_rready(x1_rready),
        .s0_awid(y0_awid), .s0_awaddr(y0_awaddr), .s0_awlen(y0_awlen), .s0_awsize(y0_awsize),
        .s0_awburst(y0_awburst), .s0_awvalid(y0_awvalid), .s0_awready(y0_awready),
        .s0_wdata(y0_wdata), .s0_wstrb(y0_wstrb), .s0_wlast(y0_wlast), .s0_wvalid(y0_wvalid),
        .s0_wready(y0_wready), .s0_bid(y0_bid), .s0_bresp(y0_bresp), .s0_bvalid(y0_bvalid),
        .s0_bready(y0_bready), .s0_arid(y0_arid), .s0_araddr(y0_araddr), .s0_arlen(y0_arlen),
        .s0_arsize(y0_arsize), .s0_arburst(y0_arburst), .s0_arvalid(y0_arvalid),
        .s0_arready(y0_arready), .s0_rid(y0_rid), .s0_rdata(y0_rdata), .s0_rresp(y0_rresp),
        .s0_rlast(y0_rlast), .s0_rvalid(y0_rvalid), .s0_rready(y0_rready),
        .s1_awid(y1_awid), .s1_awaddr(y1_awaddr), .s1_awlen(y1_awlen), .s1_awsize(y1_awsize),
        .s1_awburst(y1_awburst), .s1_awvalid(y1_awvalid), .s1_awready(y1_awready),
        .s1_wdata(y1_wdata), .s1_wstrb(y1_wstrb), .s1_wlast(y1_wlast), .s1_wvalid(y1_wvalid),
        .s1_wready(y1_wready), .s1_bid(y1_bid), .s1_bresp(y1_bresp), .s1_bvalid(y1_bvalid),
        .s1_bready(y1_bready), .s1_arid(y1_arid), .s1_araddr(y1_araddr), .s1_arlen(y1_arlen),
        .s1_arsize(y1_arsize), .s1_arburst(y1_arburst), .s1_arvalid(y1_arvalid),
        .s1_arready(y1_arready), .s1_rid(y1_rid), .s1_rdata(y1_rdata), .s1_rresp(y1_rresp),
        .s1_rlast(y1_rlast), .s1_rvalid(y1_rvalid), .s1_rready(y1_rready)
    );

    axi_checker #(.ID_W(2), .CHECK_PROFILE(1), .NAME("xbar_s0")) u_chk_s0 (
        .clk(clk), .rst_n(rst_n),
        .awid(y0_awid), .awaddr(y0_awaddr), .awlen(y0_awlen), .awsize(y0_awsize),
        .awburst(y0_awburst), .awvalid(y0_awvalid), .awready(y0_awready), .wdata(y0_wdata),
        .wstrb(y0_wstrb), .wlast(y0_wlast), .wvalid(y0_wvalid), .wready(y0_wready),
        .bid(y0_bid), .bresp(y0_bresp), .bvalid(y0_bvalid), .bready(y0_bready), .arid(y0_arid),
        .araddr(y0_araddr), .arlen(y0_arlen), .arsize(y0_arsize), .arburst(y0_arburst),
        .arvalid(y0_arvalid), .arready(y0_arready), .rid(y0_rid), .rdata(y0_rdata),
        .rresp(y0_rresp), .rlast(y0_rlast), .rvalid(y0_rvalid), .rready(y0_rready)
    );

    axi_rand_stall #(.ID_W(2), .STALL_PCT(STALL_PCT)) u_stall_s0 (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(seed + 23),
        .m_awid(y0_awid), .m_awaddr(y0_awaddr), .m_awlen(y0_awlen), .m_awsize(y0_awsize),
        .m_awburst(y0_awburst), .m_awvalid(y0_awvalid), .m_awready(y0_awready),
        .m_wdata(y0_wdata), .m_wstrb(y0_wstrb), .m_wlast(y0_wlast), .m_wvalid(y0_wvalid),
        .m_wready(y0_wready), .m_bid(y0_bid), .m_bresp(y0_bresp), .m_bvalid(y0_bvalid),
        .m_bready(y0_bready), .m_arid(y0_arid), .m_araddr(y0_araddr), .m_arlen(y0_arlen),
        .m_arsize(y0_arsize), .m_arburst(y0_arburst), .m_arvalid(y0_arvalid),
        .m_arready(y0_arready), .m_rid(y0_rid), .m_rdata(y0_rdata), .m_rresp(y0_rresp),
        .m_rlast(y0_rlast), .m_rvalid(y0_rvalid), .m_rready(y0_rready),
        .s_awid(z0_awid), .s_awaddr(z0_awaddr), .s_awlen(z0_awlen), .s_awsize(z0_awsize),
        .s_awburst(z0_awburst), .s_awvalid(z0_awvalid), .s_awready(z0_awready),
        .s_wdata(z0_wdata), .s_wstrb(z0_wstrb), .s_wlast(z0_wlast), .s_wvalid(z0_wvalid),
        .s_wready(z0_wready), .s_bid(z0_bid), .s_bresp(z0_bresp), .s_bvalid(z0_bvalid),
        .s_bready(z0_bready), .s_arid(z0_arid), .s_araddr(z0_araddr), .s_arlen(z0_arlen),
        .s_arsize(z0_arsize), .s_arburst(z0_arburst), .s_arvalid(z0_arvalid),
        .s_arready(z0_arready), .s_rid(z0_rid), .s_rdata(z0_rdata), .s_rresp(z0_rresp),
        .s_rlast(z0_rlast), .s_rvalid(z0_rvalid), .s_rready(z0_rready)
    );

    axi_mem_ctrl #(.ID_W(2), .MEM_WORDS(MEM_WORDS)) u_s0 (
        .clk(clk), .rst_n(rst_n),
        .awid(z0_awid), .awaddr(z0_awaddr), .awlen(z0_awlen), .awsize(z0_awsize),
        .awburst(z0_awburst), .awvalid(z0_awvalid), .awready(z0_awready), .wdata(z0_wdata),
        .wstrb(z0_wstrb), .wlast(z0_wlast), .wvalid(z0_wvalid), .wready(z0_wready),
        .bid(z0_bid), .bresp(z0_bresp), .bvalid(z0_bvalid), .bready(z0_bready), .arid(z0_arid),
        .araddr(z0_araddr), .arlen(z0_arlen), .arsize(z0_arsize), .arburst(z0_arburst),
        .arvalid(z0_arvalid), .arready(z0_arready), .rid(z0_rid), .rdata(z0_rdata),
        .rresp(z0_rresp), .rlast(z0_rlast), .rvalid(z0_rvalid), .rready(z0_rready)
    );

    axi_checker #(.ID_W(2), .CHECK_PROFILE(1), .NAME("xbar_s1")) u_chk_s1 (
        .clk(clk), .rst_n(rst_n),
        .awid(y1_awid), .awaddr(y1_awaddr), .awlen(y1_awlen), .awsize(y1_awsize),
        .awburst(y1_awburst), .awvalid(y1_awvalid), .awready(y1_awready), .wdata(y1_wdata),
        .wstrb(y1_wstrb), .wlast(y1_wlast), .wvalid(y1_wvalid), .wready(y1_wready),
        .bid(y1_bid), .bresp(y1_bresp), .bvalid(y1_bvalid), .bready(y1_bready), .arid(y1_arid),
        .araddr(y1_araddr), .arlen(y1_arlen), .arsize(y1_arsize), .arburst(y1_arburst),
        .arvalid(y1_arvalid), .arready(y1_arready), .rid(y1_rid), .rdata(y1_rdata),
        .rresp(y1_rresp), .rlast(y1_rlast), .rvalid(y1_rvalid), .rready(y1_rready)
    );

    axi_rand_stall #(.ID_W(2), .STALL_PCT(STALL_PCT)) u_stall_s1 (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(seed + 34),
        .m_awid(y1_awid), .m_awaddr(y1_awaddr), .m_awlen(y1_awlen), .m_awsize(y1_awsize),
        .m_awburst(y1_awburst), .m_awvalid(y1_awvalid), .m_awready(y1_awready),
        .m_wdata(y1_wdata), .m_wstrb(y1_wstrb), .m_wlast(y1_wlast), .m_wvalid(y1_wvalid),
        .m_wready(y1_wready), .m_bid(y1_bid), .m_bresp(y1_bresp), .m_bvalid(y1_bvalid),
        .m_bready(y1_bready), .m_arid(y1_arid), .m_araddr(y1_araddr), .m_arlen(y1_arlen),
        .m_arsize(y1_arsize), .m_arburst(y1_arburst), .m_arvalid(y1_arvalid),
        .m_arready(y1_arready), .m_rid(y1_rid), .m_rdata(y1_rdata), .m_rresp(y1_rresp),
        .m_rlast(y1_rlast), .m_rvalid(y1_rvalid), .m_rready(y1_rready),
        .s_awid(z1_awid), .s_awaddr(z1_awaddr), .s_awlen(z1_awlen), .s_awsize(z1_awsize),
        .s_awburst(z1_awburst), .s_awvalid(z1_awvalid), .s_awready(z1_awready),
        .s_wdata(z1_wdata), .s_wstrb(z1_wstrb), .s_wlast(z1_wlast), .s_wvalid(z1_wvalid),
        .s_wready(z1_wready), .s_bid(z1_bid), .s_bresp(z1_bresp), .s_bvalid(z1_bvalid),
        .s_bready(z1_bready), .s_arid(z1_arid), .s_araddr(z1_araddr), .s_arlen(z1_arlen),
        .s_arsize(z1_arsize), .s_arburst(z1_arburst), .s_arvalid(z1_arvalid),
        .s_arready(z1_arready), .s_rid(z1_rid), .s_rdata(z1_rdata), .s_rresp(z1_rresp),
        .s_rlast(z1_rlast), .s_rvalid(z1_rvalid), .s_rready(z1_rready)
    );

    axi_mem_ctrl #(.ID_W(2), .MEM_WORDS(MEM_WORDS)) u_s1 (
        .clk(clk), .rst_n(rst_n),
        .awid(z1_awid), .awaddr(z1_awaddr), .awlen(z1_awlen), .awsize(z1_awsize),
        .awburst(z1_awburst), .awvalid(z1_awvalid), .awready(z1_awready), .wdata(z1_wdata),
        .wstrb(z1_wstrb), .wlast(z1_wlast), .wvalid(z1_wvalid), .wready(z1_wready),
        .bid(z1_bid), .bresp(z1_bresp), .bvalid(z1_bvalid), .bready(z1_bready), .arid(z1_arid),
        .araddr(z1_araddr), .arlen(z1_arlen), .arsize(z1_arsize), .arburst(z1_arburst),
        .arvalid(z1_arvalid), .arready(z1_arready), .rid(z1_rid), .rdata(z1_rdata),
        .rresp(z1_rresp), .rlast(z1_rlast), .rvalid(z1_rvalid), .rready(z1_rready)
    );

    // =================================================================
    // Apoio
    // =================================================================
    integer errors = 0;
    integer checks = 0;
    integer n_tr   = 0;

    reg [31:0] gold0 [0:MEM_WORDS-1];
    reg [31:0] gold1 [0:MEM_WORDS-1];

    function [1:0] dec;
        input [31:0] addr;
        begin
            case (addr[31:28])
                4'h1:    dec = 2'd0;
                4'h4:    dec = 2'd1;
                default: dec = 2'd2;
            endcase
        end
    endfunction

    task fail;
        input [8*96-1:0] msg;
        begin
            errors = errors + 1;
            $display("[%0t] FALHA: %0s", $time, msg);
        end
    endtask

    task expect_eq;
        input [8*64-1:0] what;
        input integer    got, exp;
        begin
            checks = checks + 1;
            if (got !== exp) begin
                errors = errors + 1;
                $display("[%0t] FALHA: %0s = %0d, esperado %0d", $time, what, got, exp);
            end
        end
    endtask

    task check_mem_all;
        input [8*48-1:0] name;
        integer i, n0, n1;
        begin
            n0 = 0; n1 = 0;
            for (i = 0; i < MEM_WORDS; i = i + 1) begin
                if (u_s0.u_ram.mem[i] !== gold0[i]) begin
                    if (n0 < 4) $display("  %0s: S0 mem[%0d] = %h, esperado %h", name, i, u_s0.u_ram.mem[i], gold0[i]);
                    n0 = n0 + 1;
                end
                if (u_s1.u_ram.mem[i] !== gold1[i]) begin
                    if (n1 < 4) $display("  %0s: S1 mem[%0d] = %h, esperado %h", name, i, u_s1.u_ram.mem[i], gold1[i]);
                    n1 = n1 + 1;
                end
            end
            checks = checks + 1;
            if (n0 + n1 != 0) begin
                errors = errors + 1;
                $display("[%0t] FALHA: %0s: %0d palavras de S0 e %0d de S1 fora da referencia", $time, name, n0, n1);
            end
        end
    endtask

    // ---------------------------------------------------------------
    // Escrita por um master m, com conferencia da resposta e da referencia.
    // automatic: os dois masters chamam ao mesmo tempo.
    // ---------------------------------------------------------------
    task automatic do_write;
        input integer m;
        input [31:0]  addr;
        input [7:0]   len;
        input [0:0]   id;
        input [31:0]  salt;
        input         strb_on;
        input integer aw_st;
        input integer w_st;
        input [1:0]   exp_resp;
        integer b, idx, nb, to;
        reg [1:0]  resp;
        reg [0:0]  rb;
        reg [31:0] d;
        reg [3:0]  st;
        begin
            if (m == 0) begin
                u_m0.fill_wbuf(salt, len, strb_on);
                u_m0.wr_burst(addr, len, id, aw_st, w_st);
                resp = u_m0.w_resp; rb = u_m0.w_bid; nb = u_m0.w_nbeats; to = u_m0.w_timeout;
            end else begin
                u_m1.fill_wbuf(salt, len, strb_on);
                u_m1.wr_burst(addr, len, id, aw_st, w_st);
                resp = u_m1.w_resp; rb = u_m1.w_bid; nb = u_m1.w_nbeats; to = u_m1.w_timeout;
            end
            n_tr = n_tr + 1;
            checks = checks + 1;
            if (to != 0) begin
                errors = errors + 1;
                $display("[%0t] FALHA: M%0d escrita em %h (len %0d) sem fim", $time, m, addr, len);
            end else if (resp !== exp_resp || rb !== id || nb != len + 1) begin
                errors = errors + 1;
                $display("[%0t] FALHA: M%0d escrita em %h (len %0d): BRESP %b BID %0d beats %0d, esperado %b %0d %0d",
                         $time, m, addr, len, resp, rb, nb, exp_resp, id, len + 1);
            end
            if (to == 0 && resp == OKAY) begin
                for (b = 0; b <= len; b = b + 1) begin
                    idx = (addr[15:2] + b) % MEM_WORDS;
                    if (m == 0) begin d = u_m0.wbuf[b]; st = u_m0.sbuf[b]; end
                    else        begin d = u_m1.wbuf[b]; st = u_m1.sbuf[b]; end
                    if (dec(addr) == 2'd0) begin
                        if (st[0]) gold0[idx][7:0]   = d[7:0];
                        if (st[1]) gold0[idx][15:8]  = d[15:8];
                        if (st[2]) gold0[idx][23:16] = d[23:16];
                        if (st[3]) gold0[idx][31:24] = d[31:24];
                    end else if (dec(addr) == 2'd1) begin
                        if (st[0]) gold1[idx][7:0]   = d[7:0];
                        if (st[1]) gold1[idx][15:8]  = d[15:8];
                        if (st[2]) gold1[idx][23:16] = d[23:16];
                        if (st[3]) gold1[idx][31:24] = d[31:24];
                    end
                end
            end
        end
    endtask

    // ---------------------------------------------------------------
    // Leitura por um master m: beats, RLAST, RID, RRESP e dado de cada beat
    // ---------------------------------------------------------------
    task automatic do_read;
        input integer m;
        input [31:0]  addr;
        input [7:0]   len;
        input [0:0]   id;
        input [1:0]   exp_resp;
        integer b, idx, n, bl, bi, to, bad;
        reg [31:0] d, g;
        reg [1:0]  rr;
        begin
            if (m == 0) begin
                u_m0.rd_burst(addr, len, id);
                n = u_m0.r_n; bl = u_m0.r_bad_last; bi = u_m0.r_bad_id; to = u_m0.r_timeout;
            end else begin
                u_m1.rd_burst(addr, len, id);
                n = u_m1.r_n; bl = u_m1.r_bad_last; bi = u_m1.r_bad_id; to = u_m1.r_timeout;
            end
            n_tr = n_tr + 1;
            checks = checks + 1;
            if (to != 0 || n != len + 1 || bl != 0 || bi != 0) begin
                errors = errors + 1;
                $display("[%0t] FALHA: M%0d leitura em %h (len %0d): timeout %0d beats %0d RLAST errado %0d RID errado %0d",
                         $time, m, addr, len, to, n, bl, bi);
            end else begin
                bad = 0;
                for (b = 0; b <= len; b = b + 1) begin
                    idx = (addr[15:2] + b) % MEM_WORDS;
                    if (m == 0) begin d = u_m0.rbuf[b]; rr = u_m0.rrbuf[b]; end
                    else        begin d = u_m1.rbuf[b]; rr = u_m1.rrbuf[b]; end
                    case (dec(addr))
                        2'd0:    g = gold0[idx];
                        2'd1:    g = gold1[idx];
                        default: g = 32'h0;
                    endcase
                    if (rr !== exp_resp) bad = bad + 1;
                    else if (exp_resp == OKAY && d !== g) bad = bad + 1;
                    else if (exp_resp == DECERR && d !== 32'h0) bad = bad + 1;
                end
                checks = checks + 1;
                if (bad != 0) begin
                    errors = errors + 1;
                    $display("[%0t] FALHA: M%0d leitura em %h (len %0d): %0d beats com dado ou RRESP errado (esperado RRESP %b)",
                             $time, m, addr, len, bad, exp_resp);
                end
            end
        end
    endtask

    // ---------------------------------------------------------------
    // Conferencia de uma rodada back-to-back de um master (dados e respostas)
    // ---------------------------------------------------------------
    task automatic check_b2b;
        input integer m;
        input         is_wr;
        input [31:0]  base;
        input integer count;
        input [7:0]   len;
        integer i, b, idx, nb, bad, to, nbad;
        reg [31:0] d;
        reg [1:0]  rr;
        begin
            n_tr = n_tr + count;
            if (m == 0) begin nb = u_m0.bb_n; nbad = u_m0.bb_bad; to = u_m0.bb_timeout; end
            else        begin nb = u_m1.bb_n; nbad = u_m1.bb_bad; to = u_m1.bb_timeout; end
            expect_eq("back-to-back: timeout", to, 0);
            expect_eq("back-to-back: beats", nb, count * (len + 1));
            expect_eq("back-to-back: RLAST/RID/BID errados", nbad, 0);
            bad = 0;
            for (i = 0; i < count * (len + 1); i = i + 1) begin
                idx = (base[15:2] + i) % MEM_WORDS;
                d  = (m == 0) ? u_m0.bbuf[i] : u_m1.bbuf[i];
                if (is_wr) begin
                    if (i % (len + 1) == 0) begin
                        rr = (m == 0) ? u_m0.bresp_buf[i / (len + 1)] : u_m1.bresp_buf[i / (len + 1)];
                        if (rr !== OKAY) bad = bad + 1;
                    end
                    if (dec(base) == 2'd0) gold0[idx] = d; else gold1[idx] = d;
                end else begin
                    rr = (m == 0) ? u_m0.bresp_buf[i] : u_m1.bresp_buf[i];
                    if (rr !== OKAY || d !== ((dec(base) == 2'd0) ? gold0[idx] : gold1[idx])) bad = bad + 1;
                end
            end
            expect_eq("back-to-back: beats com dado ou resposta errada", bad, 0);
        end
    endtask

    // =================================================================
    // Placar de roteamento nas portas do DUT
    // =================================================================
    wire [1:0] xa_ar = {x1_arvalid & x1_arready, x0_arvalid & x0_arready};
    wire [1:0] xa_r  = {x1_rvalid  & x1_rready,  x0_rvalid  & x0_rready};
    wire [1:0] xa_aw = {x1_awvalid & x1_awready, x0_awvalid & x0_awready};
    wire [1:0] xa_w  = {x1_wvalid  & x1_wready,  x0_wvalid  & x0_wready};
    wire [1:0] xa_b  = {x1_bvalid  & x1_bready,  x0_bvalid  & x0_bready};
    wire [1:0] xv_awvalid = {x1_awvalid, x0_awvalid};
    wire [1:0] ya_ar = {y1_arvalid & y1_arready, y0_arvalid & y0_arready};
    wire [1:0] ya_r  = {y1_rvalid  & y1_rready,  y0_rvalid  & y0_rready};
    wire [1:0] ya_aw = {y1_awvalid & y1_awready, y0_awvalid & y0_awready};
    wire [1:0] ya_w  = {y1_wvalid  & y1_wready,  y0_wvalid  & y0_wready};
    wire [1:0] ya_b  = {y1_bvalid  & y1_bready,  y0_bvalid  & y0_bready};

    wire [31:0] xv_araddr [0:1];  wire [7:0] xv_arlen [0:1];  wire [0:0] xv_arid [0:1];
    wire [31:0] xv_awaddr [0:1];  wire [7:0] xv_awlen [0:1];  wire [0:0] xv_awid [0:1];
    wire [31:0] xv_rdata  [0:1];  wire [1:0] xv_rresp [0:1];  wire [0:0] xv_rid  [0:1];
    wire [31:0] xv_wdata  [0:1];  wire [3:0] xv_wstrb [0:1];  wire [0:0] xv_bid  [0:1];
    wire [1:0]  xv_bresp  [0:1];  wire       xv_rlast [0:1];  wire       xv_wlast [0:1];
    assign xv_araddr[0] = x0_araddr; assign xv_araddr[1] = x1_araddr;
    assign xv_arlen[0]  = x0_arlen;  assign xv_arlen[1]  = x1_arlen;
    assign xv_arid[0]   = x0_arid;   assign xv_arid[1]   = x1_arid;
    assign xv_awaddr[0] = x0_awaddr; assign xv_awaddr[1] = x1_awaddr;
    assign xv_awlen[0]  = x0_awlen;  assign xv_awlen[1]  = x1_awlen;
    assign xv_awid[0]   = x0_awid;   assign xv_awid[1]   = x1_awid;
    assign xv_rdata[0]  = x0_rdata;  assign xv_rdata[1]  = x1_rdata;
    assign xv_rresp[0]  = x0_rresp;  assign xv_rresp[1]  = x1_rresp;
    assign xv_rid[0]    = x0_rid;    assign xv_rid[1]    = x1_rid;
    assign xv_rlast[0]  = x0_rlast;  assign xv_rlast[1]  = x1_rlast;
    assign xv_wdata[0]  = x0_wdata;  assign xv_wdata[1]  = x1_wdata;
    assign xv_wstrb[0]  = x0_wstrb;  assign xv_wstrb[1]  = x1_wstrb;
    assign xv_wlast[0]  = x0_wlast;  assign xv_wlast[1]  = x1_wlast;
    assign xv_bid[0]    = x0_bid;    assign xv_bid[1]    = x1_bid;
    assign xv_bresp[0]  = x0_bresp;  assign xv_bresp[1]  = x1_bresp;

    wire [31:0] yv_araddr [0:1];  wire [7:0] yv_arlen [0:1];  wire [1:0] yv_arid [0:1];
    wire [31:0] yv_awaddr [0:1];  wire [7:0] yv_awlen [0:1];  wire [1:0] yv_awid [0:1];
    wire [31:0] yv_rdata  [0:1];  wire [1:0] yv_rresp [0:1];  wire [1:0] yv_rid  [0:1];
    wire [31:0] yv_wdata  [0:1];  wire [3:0] yv_wstrb [0:1];  wire [1:0] yv_bid  [0:1];
    wire [1:0]  yv_bresp  [0:1];  wire       yv_rlast [0:1];  wire       yv_wlast [0:1];
    assign yv_araddr[0] = y0_araddr; assign yv_araddr[1] = y1_araddr;
    assign yv_arlen[0]  = y0_arlen;  assign yv_arlen[1]  = y1_arlen;
    assign yv_arid[0]   = y0_arid;   assign yv_arid[1]   = y1_arid;
    assign yv_awaddr[0] = y0_awaddr; assign yv_awaddr[1] = y1_awaddr;
    assign yv_awlen[0]  = y0_awlen;  assign yv_awlen[1]  = y1_awlen;
    assign yv_awid[0]   = y0_awid;   assign yv_awid[1]   = y1_awid;
    assign yv_rdata[0]  = y0_rdata;  assign yv_rdata[1]  = y1_rdata;
    assign yv_rresp[0]  = y0_rresp;  assign yv_rresp[1]  = y1_rresp;
    assign yv_rid[0]    = y0_rid;    assign yv_rid[1]    = y1_rid;
    assign yv_rlast[0]  = y0_rlast;  assign yv_rlast[1]  = y1_rlast;
    assign yv_wdata[0]  = y0_wdata;  assign yv_wdata[1]  = y1_wdata;
    assign yv_wstrb[0]  = y0_wstrb;  assign yv_wstrb[1]  = y1_wstrb;
    assign yv_wlast[0]  = y0_wlast;  assign yv_wlast[1]  = y1_wlast;
    assign yv_bid[0]    = y0_bid;    assign yv_bid[1]    = y1_bid;
    assign yv_bresp[0]  = y0_bresp;  assign yv_bresp[1]  = y1_bresp;

    // estado do placar
    reg [1:0] rd_tgt [0:1];   // slave da leitura corrente de cada master
    reg [1:0] wr_tgt [0:1];   // slave da escrita corrente de cada master
    reg [1:0] wr_act;         // escrita do master em andamento (AWVALID visto ate o B)
    reg [1:0] yw_open;        // burst de W aberto em cada slave
    reg       yw_own [0:1];   // dono do burst de W aberto
    reg       yb_own [0:1];   // dono do ultimo burst de W fechado (espera o B)
    integer   mon_err = 0, par_r = 0, par_w = 0;
    // ordem das grants (dono de cada AR/AW aceito), para o teste de round-robin
    reg       log_r0 [0:63];  integer log_r0_n = 0;
    reg       log_w0 [0:63];  integer log_w0_n = 0;
    reg       log_r1 [0:63];  integer log_r1_n = 0;

    task mon_fail;
        input [8*80-1:0] msg;
        input integer    who;
        begin
            mon_err = mon_err + 1;
            errors  = errors + 1;
            if (mon_err <= 20) $display("[%0t] FALHA placar: %0s (%0d)", $time, msg, who);
        end
    endtask

    // Para cedo com muitos erros (um defeito que trava o barramento faria cada
    // transacao esperar o timeout ate o fim da sequencia)
    always @(posedge clk)
        if (errors > 20) begin
            $display("TB_XBAR STALL=%0d SEED=%0d: FAIL (parou com %0d erros)", stall_en, seed, errors);
            $display("RESULT: FAIL");
            $finish;
        end

    integer mi, ms, mo, mn, mw;
    initial begin
        wr_act = 2'b00; yw_open = 2'b00;
        rd_tgt[0] = 0; rd_tgt[1] = 0; wr_tgt[0] = 0; wr_tgt[1] = 0;
        yw_own[0] = 0; yw_own[1] = 0; yb_own[0] = 0; yb_own[1] = 0;
    end

    always @(posedge clk) if (rst_n) begin
        // ------------------------------------------- slave -> master (nada surge do nada)
        for (ms = 0; ms < 2; ms = ms + 1) begin
            if (ya_ar[ms]) begin
                mo = yv_arid[ms][1];
                if (!(xa_ar[mo] && dec(xv_araddr[mo]) == ms))
                    mon_fail("AR no slave sem AR do master dono", ms);
            end
            if (ya_r[ms]) begin
                mo = yv_rid[ms][1];
                if (!(xa_r[mo] && rd_tgt[mo] == ms))
                    mon_fail("beat de R do slave nao chegou ao master dono", ms);
            end
            if (ya_aw[ms]) begin
                mo = yv_awid[ms][1];
                if (!(xa_aw[mo] && wr_act[mo] && wr_tgt[mo] == ms))
                    mon_fail("AW no slave sem AW do master dono", ms);
            end
            if (ya_w[ms]) begin
                mn = 0; mw = 0;
                for (mo = 0; mo < 2; mo = mo + 1)
                    if (xa_w[mo] && wr_act[mo] && wr_tgt[mo] == ms) begin
                        mn = mn + 1;
                        mw = mo;
                    end
                if (mn != 1) mon_fail("beat de W no slave sem beat de W de um master", ms);
                else begin
                    if (yw_open[ms] && yw_own[ms] != mw) mon_fail("bursts de W intercalados no slave", ms);
                    yw_own[ms]  = mw;
                    yw_open[ms] = !yv_wlast[ms];
                    if (yv_wlast[ms]) yb_own[ms] = mw;
                end
            end
            if (ya_b[ms]) begin
                if (yv_bid[ms][1] !== yb_own[ms]) mon_fail("B do slave com dono diferente do W", ms);
                mo = yv_bid[ms][1];
                if (!(xa_b[mo] && wr_tgt[mo] == ms)) mon_fail("B do slave nao chegou ao master dono", ms);
            end
        end

        // ------------------------------------------- master -> slave
        for (mi = 0; mi < 2; mi = mi + 1) begin
            if (xa_ar[mi]) begin
                ms = dec(xv_araddr[mi]);
                rd_tgt[mi] = ms;
                if (ms < 2) begin
                    if (!ya_ar[ms] || yv_araddr[ms] !== xv_araddr[mi] || yv_arlen[ms] !== xv_arlen[mi] ||
                        yv_arid[ms] !== {mi[0], xv_arid[mi]})
                        mon_fail("AR do master nao saiu igual no slave decodificado", mi);
                end else if ((ya_ar[0] && yv_arid[0][1] == mi) || (ya_ar[1] && yv_arid[1][1] == mi))
                    mon_fail("AR fora do mapa saiu em S0/S1", mi);
            end
            if (xa_r[mi]) begin
                ms = rd_tgt[mi];
                if (ms < 2) begin
                    if (!ya_r[ms] || yv_rid[ms] !== {mi[0], xv_rid[mi]} || yv_rdata[ms] !== xv_rdata[mi] ||
                        yv_rresp[ms] !== xv_rresp[mi] || yv_rlast[ms] !== xv_rlast[mi])
                        mon_fail("beat de R no master diferente do beat do slave", mi);
                end else if (xv_rresp[mi] !== DECERR || xv_rdata[mi] !== 32'h0)
                    mon_fail("slave padrao: beat de R sem DECERR ou com RDATA != 0", mi);
            end
            if (xv_awvalid[mi] && !wr_act[mi]) begin
                wr_act[mi] = 1'b1;
                wr_tgt[mi] = dec(xv_awaddr[mi]);
            end
            if (xa_aw[mi]) begin
                ms = wr_tgt[mi];
                if (ms < 2) begin
                    if (!ya_aw[ms] || yv_awaddr[ms] !== xv_awaddr[mi] || yv_awlen[ms] !== xv_awlen[mi] ||
                        yv_awid[ms] !== {mi[0], xv_awid[mi]})
                        mon_fail("AW do master nao saiu igual no slave decodificado", mi);
                end else if ((ya_aw[0] && yv_awid[0][1] == mi) || (ya_aw[1] && yv_awid[1][1] == mi))
                    mon_fail("AW fora do mapa saiu em S0/S1", mi);
            end
            if (xa_w[mi]) begin
                ms = wr_tgt[mi];
                if (!wr_act[mi]) mon_fail("WREADY dado a um master sem AWVALID", mi);
                else if (ms < 2) begin
                    if (!ya_w[ms] || yv_wdata[ms] !== xv_wdata[mi] || yv_wstrb[ms] !== xv_wstrb[mi] ||
                        yv_wlast[ms] !== xv_wlast[mi])
                        mon_fail("beat de W do master nao saiu igual no slave", mi);
                end
            end
            if (xa_b[mi]) begin
                ms = wr_tgt[mi];
                if (ms < 2) begin
                    if (!ya_b[ms] || yv_bid[ms] !== {mi[0], xv_bid[mi]} || yv_bresp[ms] !== xv_bresp[mi])
                        mon_fail("B no master diferente do B do slave", mi);
                end else if (xv_bresp[mi] !== DECERR)
                    mon_fail("slave padrao: B sem DECERR", mi);
                wr_act[mi] = 1'b0;
            end
        end

        // ------------------------------------------- medidas
        if (ya_r[0] && ya_r[1]) par_r = par_r + 1;
        if (ya_w[0] && ya_w[1]) par_w = par_w + 1;
        if (ya_ar[0]) begin if (log_r0_n < 64) log_r0[log_r0_n] = yv_arid[0][1]; log_r0_n = log_r0_n + 1; end
        if (ya_aw[0]) begin if (log_w0_n < 64) log_w0[log_w0_n] = yv_awid[0][1]; log_w0_n = log_w0_n + 1; end
        if (ya_ar[1]) begin if (log_r1_n < 64) log_r1[log_r1_n] = yv_arid[1][1]; log_r1_n = log_r1_n + 1; end
    end

    // Confere a alternancia de um log de grants (n entradas a partir de 0)
    task check_alt;
        input [8*40-1:0] name;
        input integer    which;   // 0 = leitura S0, 1 = escrita S0, 2 = leitura S1
        input integer    n_exp;
        integer i, n, bad, c0;
        reg cur, prv;
        begin
            n = (which == 0) ? log_r0_n : (which == 1) ? log_w0_n : log_r1_n;
            bad = 0; c0 = 0;
            for (i = 0; i < n && i < 64; i = i + 1) begin
                cur = (which == 0) ? log_r0[i] : (which == 1) ? log_w0[i] : log_r1[i];
                if (cur == 1'b0) c0 = c0 + 1;
                if (i > 0 && cur == prv) bad = bad + 1;
                prv = cur;
            end
            expect_eq({name, ": grants"}, n, n_exp);
            expect_eq({name, ": grants de M0"}, c0, n_exp / 2);
            if (!stall_en) expect_eq({name, ": grants seguidas do mesmo master"}, bad, 0);
            $display("%0s: %0d grants, M0 %0d, M1 %0d, repeticoes %0d%0s", name, n, c0, n - c0, bad,
                     stall_en ? " (ordem livre com +STALL)" : "");
        end
    endtask

    // =================================================================
    // Trafego aleatorio de um master (teste 6). Cada master usa uma metade de
    // cada slave (M0 a de baixo, M1 a de cima), entao a referencia nao tem corrida.
    // =================================================================
    integer rnd_seed0, rnd_seed1;

    task automatic rand_traffic;
        input integer m;
        input integer n;
        integer it, p, len, room, aw_st, w_st;
        reg [31:0] r1, r2, r3, addr, off;
        reg [1:0]  sl, exp;
        reg        rd, id, strb_on;
        begin
            for (it = 0; it < n; it = it + 1) begin
                if (m == 0) begin r1 = $random(rnd_seed0); r2 = $random(rnd_seed0); r3 = $random(rnd_seed0); end
                else        begin r1 = $random(rnd_seed1); r2 = $random(rnd_seed1); r3 = $random(rnd_seed1); end
                p = r1[6:0] % 100;
                sl = (p < 55) ? 2'd0 : (p < 88) ? 2'd1 : 2'd2;
                rd = r1[8];
                id = r1[9];
                strb_on = r1[10];
                len = r1[14:11];
                off = {16'h0, m[0], r2[14:2], 2'b00};          // metade do master (bit 15), alinhado
                room = 1023 - off[11:2];                         // palavras ate o fim da pagina de 4 KB
                if (len > room) len = room;
                case (sl)
                    2'd0:    begin addr = S0_BASE | off; exp = OKAY; end
                    2'd1:    begin addr = S1_BASE | off; exp = OKAY; end
                    default: begin
                        // fora do mapa: nibble alto diferente de 1 e 4
                        case (r3[2:0])
                            3'd0: addr = {4'h0, r3[27:16], off[15:0]};
                            3'd1: addr = {4'h2, r3[27:16], off[15:0]};
                            3'd2: addr = {4'h3, r3[27:16], off[15:0]};
                            3'd3: addr = {4'h5, r3[27:16], off[15:0]};
                            3'd4: addr = {4'h8, r3[27:16], off[15:0]};
                            3'd5: addr = {4'hA, r3[27:16], off[15:0]};
                            3'd6: addr = {4'hC, r3[27:16], off[15:0]};
                            default: addr = {4'hF, r3[27:16], off[15:0]};
                        endcase
                        exp = DECERR;
                    end
                endcase
                // AW e W: juntos, W atrasado ou W adiantado
                case (r3[5:4])
                    2'd0, 2'd1: begin aw_st = 0; w_st = 0; end
                    2'd2:       begin aw_st = 0; w_st = 1 + r3[7:6]; end
                    default:    begin aw_st = 1 + r3[7:6]; w_st = 0; end
                endcase
                if (rd) do_read(m, addr, len[7:0], id, exp);
                else    do_write(m, addr, len[7:0], id, r2 ^ r3, strb_on, aw_st, w_st, exp);
            end
        end
    endtask

    // Espera o handshake de AR (ou AW) do master m na porta do DUT. Com +STALL
    // um atraso fixo nao garante quem pede primeiro.
    task wait_ar;
        input integer m;
        begin
            @(negedge clk);
            while (!xa_ar[m]) @(negedge clk);
        end
    endtask

    task wait_aw;
        input integer m;
        begin
            @(negedge clk);
            while (!xa_aw[m]) @(negedge clk);
        end
    endtask

    // =================================================================
    // Sequencia de testes
    // =================================================================
    reg [8*256-1:0] vcd_file;
    integer i, len, s, nrand, t0;
    reg [31:0] v, a, base;

    initial begin : main
        nrand = 400;
        if ($test$plusargs("STALL")) stall_en = 1'b1;
        if ($value$plusargs("SEED=%d", seed)) ;
        if ($value$plusargs("NRAND=%d", nrand)) ;
        if ($value$plusargs("VCD=%s", vcd_file)) begin
            $dumpfile(vcd_file);
            $dumpvars(0, tb_axi_xbar);
        end
        rnd_seed0 = seed * 7 + 3;
        rnd_seed1 = seed * 13 + 5;

        // Memorias e referencias com o mesmo conteudo aleatorio. O #1 deixa o
        // initial da SRAM (que zera a memoria no tempo 0) rodar antes.
        #1;
        for (i = 0; i < MEM_WORDS; i = i + 1) begin
            v = $random;
            gold0[i] = v;
            u_s0.u_ram.mem[i] = v;
            v = $random;
            gold1[i] = v;
            u_s1.u_ram.mem[i] = v;
        end

        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (3) @(posedge clk);

        // ---------------------------------------------------------
        // 1. Decodificacao: cada master em S0 e S1, bursts de 1 a 16 beats
        // ---------------------------------------------------------
        for (s = 0; s < 2; s = s + 1) begin
            base = s ? S1_BASE : S0_BASE;
            for (len = 0; len < 16; len = len + 1) begin
                a = base | (len * 32'h200) | (4 * len);
                do_write(0, a, len, len[0], 32'h100 + len, len[1], 0, 0, OKAY);
                do_read (0, a, len, len[0], OKAY);
                a = base | 32'h8000 | (len * 32'h200) | (4 * len);
                do_write(1, a, len, ~len[0], 32'h200 + len, len[2], 0, 0, OKAY);
                do_read (1, a, len, ~len[0], OKAY);
            end
        end
        // M0 le o que M1 escreveu e vice-versa (mesmo slave, enderecos do outro)
        do_read(0, S0_BASE | 32'h8000 | 32'h200 * 5 | 4 * 5, 5, 1'b0, OKAY);
        do_read(1, S1_BASE | 32'h200 * 7 | 4 * 7, 7, 1'b1, OKAY);
        check_mem_all("teste 1");

        // ---------------------------------------------------------
        // 2. Slave padrao (DECERR) e SLVERR do slave repassado
        // ---------------------------------------------------------
        for (i = 0; i < 6; i = i + 1) begin
            case (i)
                0: a = 32'h0000_0100;   // regiao da IMEM: so pela Porta I
                1: a = 32'h2000_0000;
                2: a = 32'h3FFF_FFC0;
                3: a = 32'h5000_0040;
                4: a = 32'h8000_1000;
                default: a = 32'hF000_0F00;
            endcase
            for (len = 0; len < 16; len = len + 5) begin
                do_read (i % 2, a, len, len[0], DECERR);
                do_write(i % 2, a, len, len[1], 32'h300 + i, 1'b0, 0, 0, DECERR);
                do_read ((i + 1) % 2, a, len, ~len[0], DECERR);
                do_write((i + 1) % 2, a, len, len[0], 32'h400 + i, 1'b1, (len % 3), 0, DECERR);
            end
        end
        // fora da faixa do axi_mem_ctrl (addr[27:16] != 0): SLVERR vem do slave
        do_read (0, 32'h1001_0000, 3, 1'b0, SLVERR);
        do_write(0, 32'h1001_0000, 3, 1'b1, 32'h500, 1'b0, 0, 0, SLVERR);
        do_read (1, 32'h4002_0040, 7, 1'b1, SLVERR);
        do_write(1, 32'h4002_0040, 7, 1'b0, 32'h501, 1'b0, 0, 0, SLVERR);
        check_mem_all("teste 2");

        // ---------------------------------------------------------
        // 3. Round-robin: M0 e M1 disputam o mesmo slave, 8 pedidos cada, com o
        //    proximo pedido saindo na borda em que a grant e liberada (back-to-back)
        // ---------------------------------------------------------
        @(negedge clk); log_r0_n = 0; log_w0_n = 0; log_r1_n = 0;
        fork
            u_m0.rd_b2b(S0_BASE | 32'h1000, 8, 3, 1'b0);
            u_m1.rd_b2b(S0_BASE | 32'h9000, 8, 3, 1'b1);
        join
        check_b2b(0, 1'b0, S0_BASE | 32'h1000, 8, 3);
        check_b2b(1, 1'b0, S0_BASE | 32'h9000, 8, 3);
        check_alt("RR leitura S0", 0, 16);
        fork
            u_m0.wr_b2b(S0_BASE | 32'h2000, 8, 3, 1'b1, 32'h600);
            u_m1.wr_b2b(S0_BASE | 32'hA000, 8, 3, 1'b0, 32'h700);
        join
        check_b2b(0, 1'b1, S0_BASE | 32'h2000, 8, 3);
        check_b2b(1, 1'b1, S0_BASE | 32'hA000, 8, 3);
        check_alt("RR escrita S0", 1, 16);
        fork
            u_m0.rd_b2b(S1_BASE | 32'h2000, 8, 15, 1'b0);
            u_m1.rd_b2b(S1_BASE | 32'hA000, 8, 15, 1'b1);
        join
        check_b2b(0, 1'b0, S1_BASE | 32'h2000, 8, 15);
        check_b2b(1, 1'b0, S1_BASE | 32'hA000, 8, 15);
        check_alt("RR leitura S1", 2, 16);
        // pedidos isolados (o master volta ao ocioso entre um e outro)
        fork
            for (i = 0; i < 4; i = i + 1) do_read(0, S0_BASE | 32'h1400 | (i * 64), i % 4, 1'b0, OKAY);
            for (len = 0; len < 4; len = len + 1) do_write(1, S0_BASE | 32'h9400 | (len * 64), len % 4, 1'b1, 32'h780 + len, 1'b1, 0, 0, OKAY);
        join
        check_mem_all("teste 3");

        // ---------------------------------------------------------
        // 4. Trava: o 2o master so ganha o slave depois do RLAST / do B do 1o
        // ---------------------------------------------------------
        for (i = 0; i < 2; i = i + 1) begin
            // leitura: M(i) com 16 beats, M(1-i) pede logo depois do AR de M(i)
            fork
                do_read(i, S0_BASE | 32'h3000 | (i * 32'h8000), 15, 1'b0, OKAY);
                begin wait_ar(i); do_read(1 - i, S0_BASE | 32'h3100 | ((1 - i) * 32'h8000), 0, 1'b1, OKAY); end
            join
            if (i == 0) expect_eq("trava R: AR de M1 depois do RLAST de M0", u_m1.r_ar_cyc > u_m0.r_last_cyc, 1);
            else        expect_eq("trava R: AR de M0 depois do RLAST de M1", u_m0.r_ar_cyc > u_m1.r_last_cyc, 1);
            // escrita: M(i) com 16 beats, M(1-i) pede logo depois do AW de M(i)
            fork
                do_write(i, S1_BASE | 32'h3000 | (i * 32'h8000), 15, 1'b1, 32'h800 + i, 1'b0, 0, 0, OKAY);
                begin wait_aw(i); do_write(1 - i, S1_BASE | 32'h3100 | ((1 - i) * 32'h8000), 3, 1'b0, 32'h900 + i, 1'b0, 0, 0, OKAY); end
            join
            if (i == 0) begin
                expect_eq("trava W: AW de M1 depois do B de M0", u_m1.w_aw_cyc > u_m0.w_b_cyc, 1);
                expect_eq("trava W: W de M1 depois do B de M0", u_m1.w_first_cyc > u_m0.w_b_cyc, 1);
            end else begin
                expect_eq("trava W: AW de M0 depois do B de M1", u_m0.w_aw_cyc > u_m1.w_b_cyc, 1);
                expect_eq("trava W: W de M0 depois do B de M1", u_m0.w_first_cyc > u_m1.w_b_cyc, 1);
            end
        end
        // trava tambem no slave padrao
        fork
            do_read(0, 32'h2000_0000, 15, 1'b0, DECERR);
            begin wait_ar(0); do_read(1, 32'h6000_0000, 15, 1'b1, DECERR); end
        join
        expect_eq("trava R no slave padrao", u_m1.r_ar_cyc > u_m0.r_last_cyc, 1);
        fork
            do_write(1, 32'h7000_0000, 15, 1'b0, 32'hA00, 1'b0, 0, 0, DECERR);
            begin wait_aw(1); do_write(0, 32'h9000_0000, 15, 1'b1, 32'hA01, 1'b0, 0, 0, DECERR); end
        join
        expect_eq("trava W no slave padrao", u_m0.w_aw_cyc > u_m1.w_b_cyc, 1);
        check_mem_all("teste 4");

        // ---------------------------------------------------------
        // 5. Concorrencia e relacao AW/W
        // ---------------------------------------------------------
        par_r = 0; par_w = 0;
        fork
            do_read(0, S0_BASE | 32'h4000, 15, 1'b0, OKAY);
            do_read(1, S1_BASE | 32'hC000, 15, 1'b1, OKAY);
        join
        fork
            do_write(0, S1_BASE | 32'h4000, 15, 1'b0, 32'hB00, 1'b1, 0, 0, OKAY);
            do_write(1, S0_BASE | 32'hC000, 15, 1'b1, 32'hB01, 1'b0, 0, 0, OKAY);
        join
        if (!stall_en) begin
            expect_eq("beats de R em S0 e S1 no mesmo ciclo (> 0)", par_r > 0, 1);
            expect_eq("beats de W em S0 e S1 no mesmo ciclo (> 0)", par_w > 0, 1);
        end
        $display("concorrencia: %0d ciclos com R nos dois slaves, %0d com W", par_r, par_w);
        // leitura e escrita do mesmo master em slaves diferentes, ao mesmo tempo
        fork
            do_read (0, S1_BASE | 32'h4000, 15, 1'b1, OKAY);
            do_write(0, S0_BASE | 32'h4400, 15, 1'b0, 32'hB02, 1'b0, 0, 0, OKAY);
            do_read (1, S0_BASE | 32'hC000, 15, 1'b0, OKAY);
            do_write(1, S1_BASE | 32'hC400, 15, 1'b1, 32'hB03, 1'b1, 0, 0, OKAY);
        join
        // leitura de um master e escrita do outro no mesmo slave (arbitros independentes)
        fork
            do_read (0, S0_BASE | 32'h4400, 15, 1'b0, OKAY);
            do_write(1, S0_BASE | 32'hC800, 15, 1'b0, 32'hB04, 1'b0, 0, 0, OKAY);
        join
        // W atrasado e W adiantado em relacao ao AW, em S0, S1 e no slave padrao
        for (i = 0; i < 4; i = i + 1) begin
            do_write(i % 2, S0_BASE | (i % 2) * 32'h8000 | 32'h4800 | i * 64, 3, i[1], 32'hC00 + i, 1'b0, 0, 1 + i, OKAY);
            do_write(i % 2, S0_BASE | (i % 2) * 32'h8000 | 32'h4900 | i * 64, 3, i[1], 32'hC10 + i, 1'b0, 1 + i, 0, OKAY);
            do_write(i % 2, S1_BASE | (i % 2) * 32'h8000 | 32'h4A00 | i * 64, 0, i[1], 32'hC20 + i, 1'b0, 2 + i, 0, OKAY);
            do_write(i % 2, 32'h2000_0000 | i * 64, 3, i[1], 32'hC30 + i, 1'b0, 1 + i, 0, DECERR);
            do_write(i % 2, 32'h2000_0000 | i * 64, 3, i[1], 32'hC40 + i, 1'b0, 0, 1 + i, DECERR);
        end
        do_read(0, S0_BASE | 32'h4800, 15, 1'b0, OKAY);
        do_read(1, S0_BASE | 32'hC800, 15, 1'b0, OKAY);
        check_mem_all("teste 5");

        // ---------------------------------------------------------
        // 6. Trafego aleatorio dos dois masters em paralelo
        // ---------------------------------------------------------
        t0 = n_tr;
        fork
            rand_traffic(0, nrand);
            rand_traffic(1, nrand);
        join
        $display("aleatorio: %0d transacoes", n_tr - t0);
        // releitura por amostragem, os dois masters juntos (a memoria toda e conferida abaixo)
        for (s = 0; s < 2; s = s + 1)
            for (i = 0; i < 32; i = i + 1) begin
                a = (s ? S1_BASE : S0_BASE) | (i * 32'h400);
                fork
                    do_read(0, a, 15, 1'b0, OKAY);
                    do_read(1, a | 32'h8000, 15, 1'b1, OKAY);
                join
            end
        check_mem_all("teste 6");

        // ---------------------------------------------------------
        // Fim
        // ---------------------------------------------------------
        repeat (10) @(posedge clk);
        expect_eq("violacoes do axi_checker (M0)", u_chk_m0.violations, 0);
        expect_eq("violacoes do axi_checker (M1)", u_chk_m1.violations, 0);
        expect_eq("violacoes do axi_checker (S0)", u_chk_s0.violations, 0);
        expect_eq("violacoes do axi_checker (S1)", u_chk_s1.violations, 0);
        expect_eq("erros do placar de roteamento", mon_err, 0);
        expect_eq("escrita aberta no fim (M0/M1)", wr_act, 0);

        if (errors == 0)
            $display("TB_XBAR STALL=%0d SEED=%0d: PASS (%0d checagens, %0d transacoes)", stall_en, seed, checks, n_tr);
        else
            $display("TB_XBAR STALL=%0d SEED=%0d: FAIL (%0d erros)", stall_en, seed, errors);
        $display("RESULT: %0s", (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end

    initial begin
        #50_000_000;
        $display("FALHA: timeout global");
        $display("RESULT: FAIL");
        $finish;
    end

endmodule

`default_nettype wire
