`timescale 1ns/1ps
`default_nettype none

// Crossbar AXI4 2 masters x 2 slaves (MAS secao 12.1), perfil da secao 4.
//
//   M0 = cpu_axi_adapter (Porta D da CPU)      S0 = axi_mem_ctrl (addr[31:28] = 0x1)
//   M1 = DMA (master de leitura/escrita)        S1 = dma_regs     (addr[31:28] = 0x4)
//                                               slave padrao interno (demais) -> DECERR
//
// - Decodificacao combinacional so por AxADDR[31:28].
// - Por slave, um arbitro de leitura e um de escrita independentes, round-robin
//   entre M0 e M1. A grant e registrada: 1 ciclo de arbitragem.
// - Leitura: a grant fica com o master ate o handshake do beat com RLAST.
//   Escrita: ate o handshake de B.
// - Rota de W: AXI4 nao tem WID. Cada master tem no maximo 1 escrita em
//   andamento (MAS 4.3), entao o W do master vai para o slave que deu a grant de
//   escrita a ele. O W passa a ser roteado na grant (o AW ainda esta pendente),
//   e nao so depois do handshake de AW: assim a relacao AW/W fica como o master
//   emitiu (o cpu_axi_adapter manda os dois juntos e o axi_mem_ctrl aceita AW e
//   o 1o beat de W no mesmo ciclo). Sem grant, WREADY = 0 para o master, o que o
//   protocolo permite: o master nao pode esperar WREADY para dar AWVALID.
// - IDs: no lado slave, {indice do master, AxID}; nas respostas o bit alto e
//   descartado e o ID original volta ao master.
// - Slave padrao: leitura com ARLEN+1 beats de RDATA = 0, RRESP = DECERR e RLAST
//   no ultimo; escrita consome W ate WLAST e devolve B = DECERR.
// - Depois da grant o caminho e combinacional (sem register slice).
module axi_xbar #(
    parameter ADDR_W = 32,
    parameter DATA_W = 32,
    parameter ID_W   = 1,              // ID dos masters (sempre 0 no projeto)
    parameter S_ID_W = ID_W + 1        // ID no lado slave: {m_idx, id}
)(
    input  wire                 clk,
    input  wire                 rst_n,

    // ---------------------------------------------------------------- M0
    input  wire [ID_W-1:0]      m0_awid,
    input  wire [ADDR_W-1:0]    m0_awaddr,
    input  wire [7:0]           m0_awlen,
    input  wire [2:0]           m0_awsize,
    input  wire [1:0]           m0_awburst,
    input  wire                 m0_awvalid,
    output wire                 m0_awready,
    input  wire [DATA_W-1:0]    m0_wdata,
    input  wire [DATA_W/8-1:0]  m0_wstrb,
    input  wire                 m0_wlast,
    input  wire                 m0_wvalid,
    output wire                 m0_wready,
    output wire [ID_W-1:0]      m0_bid,
    output wire [1:0]           m0_bresp,
    output wire                 m0_bvalid,
    input  wire                 m0_bready,
    input  wire [ID_W-1:0]      m0_arid,
    input  wire [ADDR_W-1:0]    m0_araddr,
    input  wire [7:0]           m0_arlen,
    input  wire [2:0]           m0_arsize,
    input  wire [1:0]           m0_arburst,
    input  wire                 m0_arvalid,
    output wire                 m0_arready,
    output wire [ID_W-1:0]      m0_rid,
    output wire [DATA_W-1:0]    m0_rdata,
    output wire [1:0]           m0_rresp,
    output wire                 m0_rlast,
    output wire                 m0_rvalid,
    input  wire                 m0_rready,

    // ---------------------------------------------------------------- M1
    input  wire [ID_W-1:0]      m1_awid,
    input  wire [ADDR_W-1:0]    m1_awaddr,
    input  wire [7:0]           m1_awlen,
    input  wire [2:0]           m1_awsize,
    input  wire [1:0]           m1_awburst,
    input  wire                 m1_awvalid,
    output wire                 m1_awready,
    input  wire [DATA_W-1:0]    m1_wdata,
    input  wire [DATA_W/8-1:0]  m1_wstrb,
    input  wire                 m1_wlast,
    input  wire                 m1_wvalid,
    output wire                 m1_wready,
    output wire [ID_W-1:0]      m1_bid,
    output wire [1:0]           m1_bresp,
    output wire                 m1_bvalid,
    input  wire                 m1_bready,
    input  wire [ID_W-1:0]      m1_arid,
    input  wire [ADDR_W-1:0]    m1_araddr,
    input  wire [7:0]           m1_arlen,
    input  wire [2:0]           m1_arsize,
    input  wire [1:0]           m1_arburst,
    input  wire                 m1_arvalid,
    output wire                 m1_arready,
    output wire [ID_W-1:0]      m1_rid,
    output wire [DATA_W-1:0]    m1_rdata,
    output wire [1:0]           m1_rresp,
    output wire                 m1_rlast,
    output wire                 m1_rvalid,
    input  wire                 m1_rready,

    // ---------------------------------------------------------------- S0
    output wire [S_ID_W-1:0]    s0_awid,
    output wire [ADDR_W-1:0]    s0_awaddr,
    output wire [7:0]           s0_awlen,
    output wire [2:0]           s0_awsize,
    output wire [1:0]           s0_awburst,
    output wire                 s0_awvalid,
    input  wire                 s0_awready,
    output wire [DATA_W-1:0]    s0_wdata,
    output wire [DATA_W/8-1:0]  s0_wstrb,
    output wire                 s0_wlast,
    output wire                 s0_wvalid,
    input  wire                 s0_wready,
    input  wire [S_ID_W-1:0]    s0_bid,
    input  wire [1:0]           s0_bresp,
    input  wire                 s0_bvalid,
    output wire                 s0_bready,
    output wire [S_ID_W-1:0]    s0_arid,
    output wire [ADDR_W-1:0]    s0_araddr,
    output wire [7:0]           s0_arlen,
    output wire [2:0]           s0_arsize,
    output wire [1:0]           s0_arburst,
    output wire                 s0_arvalid,
    input  wire                 s0_arready,
    input  wire [S_ID_W-1:0]    s0_rid,
    input  wire [DATA_W-1:0]    s0_rdata,
    input  wire [1:0]           s0_rresp,
    input  wire                 s0_rlast,
    input  wire                 s0_rvalid,
    output wire                 s0_rready,

    // ---------------------------------------------------------------- S1
    output wire [S_ID_W-1:0]    s1_awid,
    output wire [ADDR_W-1:0]    s1_awaddr,
    output wire [7:0]           s1_awlen,
    output wire [2:0]           s1_awsize,
    output wire [1:0]           s1_awburst,
    output wire                 s1_awvalid,
    input  wire                 s1_awready,
    output wire [DATA_W-1:0]    s1_wdata,
    output wire [DATA_W/8-1:0]  s1_wstrb,
    output wire                 s1_wlast,
    output wire                 s1_wvalid,
    input  wire                 s1_wready,
    input  wire [S_ID_W-1:0]    s1_bid,
    input  wire [1:0]           s1_bresp,
    input  wire                 s1_bvalid,
    output wire                 s1_bready,
    output wire [S_ID_W-1:0]    s1_arid,
    output wire [ADDR_W-1:0]    s1_araddr,
    output wire [7:0]           s1_arlen,
    output wire [2:0]           s1_arsize,
    output wire [1:0]           s1_arburst,
    output wire                 s1_arvalid,
    input  wire                 s1_arready,
    input  wire [S_ID_W-1:0]    s1_rid,
    input  wire [DATA_W-1:0]    s1_rdata,
    input  wire [1:0]           s1_rresp,
    input  wire                 s1_rlast,
    input  wire                 s1_rvalid,
    output wire                 s1_rready
);

    localparam [1:0] RESP_DECERR = 2'b11;
    localparam       NS = 3;          // S0, S1 e o slave padrao (indice 2)
    localparam       SD = 2;

    // Decodificacao: 0 = S0, 1 = S1, 2 = slave padrao
    function [1:0] dec;
        input [ADDR_W-1:0] addr;
        begin
            case (addr[ADDR_W-1:ADDR_W-4])
                4'h1:    dec = 2'd0;
                4'h4:    dec = 2'd1;
                default: dec = 2'd2;
            endcase
        end
    endfunction

    wire [1:0] m0_rd_tgt = dec(m0_araddr);
    wire [1:0] m1_rd_tgt = dec(m1_araddr);
    wire [1:0] m0_wr_tgt = dec(m0_awaddr);
    wire [1:0] m1_wr_tgt = dec(m1_awaddr);

    // Lado slave visto pelos arbitros (S0, S1 e o slave padrao), indexado por s
    wire [NS-1:0] sl_arready, sl_rvalid, sl_rlast, sl_awready, sl_wready, sl_bvalid;
    wire [NS-1:0] sl_arvalid, sl_rready, sl_awvalid, sl_wvalid, sl_bready;
    wire [NS-1:0] sl_wl;   // WLAST visto em cada slave

    // =================================================================
    // Arbitros: estado por slave
    // =================================================================
    reg [NS-1:0] r_busy, r_own, r_last, r_ar_done;   // leitura
    reg [NS-1:0] w_busy, w_own, w_last, w_aw_done, w_w_done;  // escrita

    // pedidos por slave
    wire [NS-1:0] rq0, rq1, wq0, wq1;
    genvar gs;
    generate
        for (gs = 0; gs < NS; gs = gs + 1) begin : g_req
            assign rq0[gs] = m0_arvalid && (m0_rd_tgt == gs);
            assign rq1[gs] = m1_arvalid && (m1_rd_tgt == gs);
            assign wq0[gs] = m0_awvalid && (m0_wr_tgt == gs);
            assign wq1[gs] = m1_awvalid && (m1_wr_tgt == gs);
        end
    endgenerate

    integer s;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_busy <= 0; r_own <= 0; r_last <= {NS{1'b1}}; r_ar_done <= 0;
            w_busy <= 0; w_own <= 0; w_last <= {NS{1'b1}}; w_aw_done <= 0; w_w_done <= 0;
        end else begin
            for (s = 0; s < NS; s = s + 1) begin
                // ---------------- leitura
                if (!r_busy[s]) begin
                    // ARB_IDLE: round-robin (vez de quem nao foi o ultimo)
                    if (rq0[s] || rq1[s]) begin
                        r_busy[s]    <= 1'b1;
                        r_ar_done[s] <= 1'b0;
                        if (rq0[s] && rq1[s]) begin
                            r_own[s]  <= ~r_last[s];
                            r_last[s] <= ~r_last[s];
                        end else begin
                            r_own[s]  <= rq1[s];
                            r_last[s] <= rq1[s];
                        end
                    end
                end else begin
                    // ARB_BUSY: ate o handshake do beat com RLAST
                    if (sl_arvalid[s] && sl_arready[s])
                        r_ar_done[s] <= 1'b1;
                    if (sl_rvalid[s] && sl_rready[s] && sl_rlast[s])
                        r_busy[s] <= 1'b0;
                end

                // ---------------- escrita
                if (!w_busy[s]) begin
                    if (wq0[s] || wq1[s]) begin
                        w_busy[s]    <= 1'b1;
                        w_aw_done[s] <= 1'b0;
                        w_w_done[s]  <= 1'b0;
                        if (wq0[s] && wq1[s]) begin
                            w_own[s]  <= ~w_last[s];
                            w_last[s] <= ~w_last[s];
                        end else begin
                            w_own[s]  <= wq1[s];
                            w_last[s] <= wq1[s];
                        end
                    end
                end else begin
                    // ARB_BUSY: ate o handshake de B
                    if (sl_awvalid[s] && sl_awready[s])
                        w_aw_done[s] <= 1'b1;
                    if (sl_wvalid[s] && sl_wready[s] && sl_wl[s])
                        w_w_done[s] <= 1'b1;
                    if (sl_bvalid[s] && sl_bready[s])
                        w_busy[s] <= 1'b0;
                end
            end
        end
    end

    // =================================================================
    // Caminho master -> slave (AR, AW, W) e prontidao das respostas
    // =================================================================

    // payload que vai para cada slave: o do master dono da grant
    wire [ADDR_W-1:0]   sl_araddr [0:NS-1];
    wire [7:0]          sl_arlen  [0:NS-1];
    wire [2:0]          sl_arsize [0:NS-1];
    wire [1:0]          sl_arburst[0:NS-1];
    wire [S_ID_W-1:0]   sl_arid   [0:NS-1];
    wire [ADDR_W-1:0]   sl_awaddr [0:NS-1];
    wire [7:0]          sl_awlen  [0:NS-1];
    wire [2:0]          sl_awsize [0:NS-1];
    wire [1:0]          sl_awburst[0:NS-1];
    wire [S_ID_W-1:0]   sl_awid   [0:NS-1];
    wire [DATA_W-1:0]   sl_wdata  [0:NS-1];
    wire [DATA_W/8-1:0] sl_wstrb  [0:NS-1];

    generate
        for (gs = 0; gs < NS; gs = gs + 1) begin : g_fwd
            wire ro = r_own[gs];
            wire wo = w_own[gs];
            assign sl_arvalid[gs] = r_busy[gs] && !r_ar_done[gs] && (ro ? m1_arvalid : m0_arvalid);
            assign sl_araddr[gs]  = ro ? m1_araddr  : m0_araddr;
            assign sl_arlen[gs]   = ro ? m1_arlen   : m0_arlen;
            assign sl_arsize[gs]  = ro ? m1_arsize  : m0_arsize;
            assign sl_arburst[gs] = ro ? m1_arburst : m0_arburst;
            assign sl_arid[gs]    = {ro, (ro ? m1_arid : m0_arid)};
            assign sl_rready[gs]  = r_busy[gs] && (ro ? m1_rready : m0_rready);

            assign sl_awvalid[gs] = w_busy[gs] && !w_aw_done[gs] && (wo ? m1_awvalid : m0_awvalid);
            assign sl_awaddr[gs]  = wo ? m1_awaddr  : m0_awaddr;
            assign sl_awlen[gs]   = wo ? m1_awlen   : m0_awlen;
            assign sl_awsize[gs]  = wo ? m1_awsize  : m0_awsize;
            assign sl_awburst[gs] = wo ? m1_awburst : m0_awburst;
            assign sl_awid[gs]    = {wo, (wo ? m1_awid : m0_awid)};
            assign sl_wvalid[gs]  = w_busy[gs] && !w_w_done[gs] && (wo ? m1_wvalid : m0_wvalid);
            assign sl_wdata[gs]   = wo ? m1_wdata : m0_wdata;
            assign sl_wstrb[gs]   = wo ? m1_wstrb : m0_wstrb;
            assign sl_wl[gs]      = wo ? m1_wlast : m0_wlast;
            assign sl_bready[gs]  = w_busy[gs] && (wo ? m1_bready : m0_bready);
        end
    endgenerate

    // ---------------------------------------------------------------- S0
    assign s0_arvalid = sl_arvalid[0];
    assign s0_araddr  = sl_araddr[0];
    assign s0_arlen   = sl_arlen[0];
    assign s0_arsize  = sl_arsize[0];
    assign s0_arburst = sl_arburst[0];
    assign s0_arid    = sl_arid[0];
    assign s0_rready  = sl_rready[0];
    assign s0_awvalid = sl_awvalid[0];
    assign s0_awaddr  = sl_awaddr[0];
    assign s0_awlen   = sl_awlen[0];
    assign s0_awsize  = sl_awsize[0];
    assign s0_awburst = sl_awburst[0];
    assign s0_awid    = sl_awid[0];
    assign s0_wvalid  = sl_wvalid[0];
    assign s0_wdata   = sl_wdata[0];
    assign s0_wstrb   = sl_wstrb[0];
    assign s0_wlast   = sl_wl[0];
    assign s0_bready  = sl_bready[0];

    // ---------------------------------------------------------------- S1
    assign s1_arvalid = sl_arvalid[1];
    assign s1_araddr  = sl_araddr[1];
    assign s1_arlen   = sl_arlen[1];
    assign s1_arsize  = sl_arsize[1];
    assign s1_arburst = sl_arburst[1];
    assign s1_arid    = sl_arid[1];
    assign s1_rready  = sl_rready[1];
    assign s1_awvalid = sl_awvalid[1];
    assign s1_awaddr  = sl_awaddr[1];
    assign s1_awlen   = sl_awlen[1];
    assign s1_awsize  = sl_awsize[1];
    assign s1_awburst = sl_awburst[1];
    assign s1_awid    = sl_awid[1];
    assign s1_wvalid  = sl_wvalid[1];
    assign s1_wdata   = sl_wdata[1];
    assign s1_wstrb   = sl_wstrb[1];
    assign s1_wlast   = sl_wl[1];
    assign s1_bready  = sl_bready[1];

    // =================================================================
    // Slave padrao (indice 2): DECERR com o burst inteiro
    // =================================================================
    reg              ds_r_act;               // entregando os beats de R
    reg [7:0]        ds_r_cnt, ds_r_len;
    reg [S_ID_W-1:0] ds_r_id;
    reg [1:0]        ds_w_st;                // 0 = espera AW, 1 = consome W, 2 = B
    reg [S_ID_W-1:0] ds_w_id;

    localparam [1:0] DS_W_IDLE = 2'd0, DS_W_DATA = 2'd1, DS_W_RESP = 2'd2;

    assign sl_arready[SD] = !ds_r_act;
    assign sl_rvalid[SD]  = ds_r_act;
    assign sl_rlast[SD]   = ds_r_act && (ds_r_cnt == ds_r_len);
    assign sl_awready[SD] = (ds_w_st == DS_W_IDLE);
    assign sl_wready[SD]  = (ds_w_st == DS_W_DATA);
    assign sl_bvalid[SD]  = (ds_w_st == DS_W_RESP);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ds_r_act <= 1'b0; ds_r_cnt <= 8'd0; ds_r_len <= 8'd0; ds_r_id <= {S_ID_W{1'b0}};
            ds_w_st  <= DS_W_IDLE; ds_w_id <= {S_ID_W{1'b0}};
        end else begin
            if (!ds_r_act) begin
                if (sl_arvalid[SD]) begin
                    ds_r_act <= 1'b1;
                    ds_r_cnt <= 8'd0;
                    ds_r_len <= sl_arlen[SD];
                    ds_r_id  <= sl_arid[SD];
                end
            end else if (sl_rready[SD]) begin
                if (ds_r_cnt == ds_r_len)
                    ds_r_act <= 1'b0;
                else
                    ds_r_cnt <= ds_r_cnt + 8'd1;
            end

            case (ds_w_st)
                DS_W_IDLE: if (sl_awvalid[SD]) begin
                    ds_w_st <= DS_W_DATA;
                    ds_w_id <= sl_awid[SD];
                end
                DS_W_DATA: if (sl_wvalid[SD] && sl_wl[SD]) ds_w_st <= DS_W_RESP;
                DS_W_RESP: if (sl_bready[SD]) ds_w_st <= DS_W_IDLE;
                default:   ds_w_st <= DS_W_IDLE;
            endcase
        end
    end

    // =================================================================
    // Caminho slave -> master (prontidao de AR/AW/W e respostas R/B)
    // =================================================================
    assign sl_arready[0] = s0_arready;  assign sl_arready[1] = s1_arready;
    assign sl_rvalid[0]  = s0_rvalid;   assign sl_rvalid[1]  = s1_rvalid;
    assign sl_rlast[0]   = s0_rlast;    assign sl_rlast[1]   = s1_rlast;
    assign sl_awready[0] = s0_awready;  assign sl_awready[1] = s1_awready;
    assign sl_wready[0]  = s0_wready;   assign sl_wready[1]  = s1_wready;
    assign sl_bvalid[0]  = s0_bvalid;   assign sl_bvalid[1]  = s1_bvalid;

    wire [S_ID_W-1:0] sl_rid   [0:NS-1];
    wire [DATA_W-1:0] sl_rdata [0:NS-1];
    wire [1:0]        sl_rresp [0:NS-1];
    wire [S_ID_W-1:0] sl_bid   [0:NS-1];
    wire [1:0]        sl_bresp [0:NS-1];
    assign sl_rid[0] = s0_rid;  assign sl_rdata[0] = s0_rdata;  assign sl_rresp[0] = s0_rresp;
    assign sl_rid[1] = s1_rid;  assign sl_rdata[1] = s1_rdata;  assign sl_rresp[1] = s1_rresp;
    assign sl_rid[2] = ds_r_id; assign sl_rdata[2] = {DATA_W{1'b0}}; assign sl_rresp[2] = RESP_DECERR;
    assign sl_bid[0] = s0_bid;  assign sl_bresp[0] = s0_bresp;
    assign sl_bid[1] = s1_bid;  assign sl_bresp[1] = s1_bresp;
    assign sl_bid[2] = ds_w_id; assign sl_bresp[2] = RESP_DECERR;

    // Para cada master: o slave em que ele tem a grant (no maximo 1 por direcao)
    reg              mr_hit0, mr_hit1, mw_hit0, mw_hit1;
    reg [1:0]        mr_sel0, mr_sel1, mw_sel0, mw_sel1;
    reg              m0_arready_r, m1_arready_r, m0_awready_r, m1_awready_r;
    reg              m0_wready_r, m1_wready_r;
    integer          k;
    always @(*) begin
        mr_hit0 = 1'b0; mr_hit1 = 1'b0; mw_hit0 = 1'b0; mw_hit1 = 1'b0;
        mr_sel0 = 2'd0; mr_sel1 = 2'd0; mw_sel0 = 2'd0; mw_sel1 = 2'd0;
        m0_arready_r = 1'b0; m1_arready_r = 1'b0;
        m0_awready_r = 1'b0; m1_awready_r = 1'b0;
        m0_wready_r  = 1'b0; m1_wready_r  = 1'b0;
        for (k = 0; k < NS; k = k + 1) begin
            if (r_busy[k] && !r_own[k]) begin mr_hit0 = 1'b1; mr_sel0 = k[1:0]; end
            if (r_busy[k] &&  r_own[k]) begin mr_hit1 = 1'b1; mr_sel1 = k[1:0]; end
            if (w_busy[k] && !w_own[k]) begin mw_hit0 = 1'b1; mw_sel0 = k[1:0]; end
            if (w_busy[k] &&  w_own[k]) begin mw_hit1 = 1'b1; mw_sel1 = k[1:0]; end
            if (r_busy[k] && !r_ar_done[k] && sl_arready[k]) begin
                if (r_own[k]) m1_arready_r = 1'b1; else m0_arready_r = 1'b1;
            end
            if (w_busy[k] && !w_aw_done[k] && sl_awready[k]) begin
                if (w_own[k]) m1_awready_r = 1'b1; else m0_awready_r = 1'b1;
            end
            if (w_busy[k] && !w_w_done[k] && sl_wready[k]) begin
                if (w_own[k]) m1_wready_r = 1'b1; else m0_wready_r = 1'b1;
            end
        end
    end

    assign m0_arready = m0_arready_r;
    assign m1_arready = m1_arready_r;
    assign m0_awready = m0_awready_r;
    assign m1_awready = m1_awready_r;
    assign m0_wready  = m0_wready_r;
    assign m1_wready  = m1_wready_r;

    assign m0_rvalid = mr_hit0 && sl_rvalid[mr_sel0];
    assign m0_rdata  = sl_rdata[mr_sel0];
    assign m0_rresp  = sl_rresp[mr_sel0];
    assign m0_rlast  = sl_rlast[mr_sel0];
    assign m0_rid    = sl_rid[mr_sel0][ID_W-1:0];
    assign m1_rvalid = mr_hit1 && sl_rvalid[mr_sel1];
    assign m1_rdata  = sl_rdata[mr_sel1];
    assign m1_rresp  = sl_rresp[mr_sel1];
    assign m1_rlast  = sl_rlast[mr_sel1];
    assign m1_rid    = sl_rid[mr_sel1][ID_W-1:0];

    assign m0_bvalid = mw_hit0 && sl_bvalid[mw_sel0];
    assign m0_bresp  = sl_bresp[mw_sel0];
    assign m0_bid    = sl_bid[mw_sel0][ID_W-1:0];
    assign m1_bvalid = mw_hit1 && sl_bvalid[mw_sel1];
    assign m1_bresp  = sl_bresp[mw_sel1];
    assign m1_bid    = sl_bid[mw_sel1][ID_W-1:0];

endmodule

`default_nettype wire
