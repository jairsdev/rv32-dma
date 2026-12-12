`timescale 1ns/1ps
`default_nettype none

`include "axi_defs.vh"

// Porta D da CPU (valid/ready, README 4.1) -> master AXI4 M0 do xbar (MAS 12.3).
//
// Cada acesso vira uma transacao de 1 beat:
//   AxLEN = 0, AxSIZE = 4 bytes, AxBURST = INCR, AxID = 0,
//   AxADDR = {d_addr[31:2], 2'b00} (a CPU ja poe o dado na byte lane certa),
//   WSTRB = d_wstrb, WLAST = 1.
// d_wstrb = 0 indica leitura.
//
//   A_IDLE    espera d_valid; registra endereco, dado e strobe
//   A_RD      ARVALID ate ARREADY, RREADY = 1; no beat de R: pulso de d_ready,
//             d_rdata = RDATA se RRESP = OKAY, senao 0
//   A_WR      AWVALID e WVALID juntos, cada um cai no seu handshake
//   A_WR_RESP BREADY = 1; no B: pulso de d_ready (erro ignorado, README 4.1)
//
// d_ready e d_rdata sao combinacionais a partir de RVALID/BVALID: a CPU amostra
// d_rdata no mesmo ciclo do d_ready (mdr_we = S_MEM & d_ready) e sai de S_MEM na
// mesma borda em que o adapter volta para A_IDLE, entao d_valid ja esta em 0
// quando o adapter pode aceitar o proximo pedido.
module cpu_axi_adapter #(
    parameter ID_W = 1
)(
    input  wire             clk,
    input  wire             rst_n,

    // Porta D da CPU
    input  wire             d_valid,
    input  wire [31:0]      d_addr,
    input  wire [3:0]       d_wstrb,
    input  wire [31:0]      d_wdata,
    output wire             d_ready,
    output wire [31:0]      d_rdata,

    // Master AXI4
    output wire [ID_W-1:0]  m_awid,
    output reg  [31:0]      m_awaddr,
    output wire [7:0]       m_awlen,
    output wire [2:0]       m_awsize,
    output wire [1:0]       m_awburst,
    output reg              m_awvalid,
    input  wire             m_awready,
    output reg  [31:0]      m_wdata,
    output reg  [3:0]       m_wstrb,
    output wire             m_wlast,
    output reg              m_wvalid,
    input  wire             m_wready,
    input  wire [ID_W-1:0]  m_bid,
    input  wire [1:0]       m_bresp,
    input  wire             m_bvalid,
    output wire             m_bready,
    output wire [ID_W-1:0]  m_arid,
    output reg  [31:0]      m_araddr,
    output wire [7:0]       m_arlen,
    output wire [2:0]       m_arsize,
    output wire [1:0]       m_arburst,
    output reg              m_arvalid,
    input  wire             m_arready,
    input  wire [ID_W-1:0]  m_rid,
    input  wire [31:0]      m_rdata,
    input  wire [1:0]       m_rresp,
    input  wire             m_rlast,
    input  wire             m_rvalid,
    output wire             m_rready
);

    localparam [1:0] A_IDLE    = 2'd0,
                     A_RD      = 2'd1,
                     A_WR      = 2'd2,
                     A_WR_RESP = 2'd3;

    reg [1:0] state, next;

    // Campos fixos do perfil (1 beat de 4 bytes, ID 0)
    assign m_awid    = {ID_W{1'b0}};
    assign m_awlen   = 8'd0;
    assign m_awsize  = `AXI_SIZE_4B;
    assign m_awburst = `AXI_BURST_INCR;
    assign m_wlast   = 1'b1;
    assign m_arid    = {ID_W{1'b0}};
    assign m_arlen   = 8'd0;
    assign m_arsize  = `AXI_SIZE_4B;
    assign m_arburst = `AXI_BURST_INCR;

    // READY dos canais de resposta: so no estado que espera a resposta
    assign m_rready = (state == A_RD);
    assign m_bready = (state == A_WR_RESP);

    wire r_hs  = m_rvalid  && m_rready;
    wire b_hs  = m_bvalid  && m_bready;
    wire aw_hs = m_awvalid && m_awready;
    wire w_hs  = m_wvalid  && m_wready;

    // AW e W aceitos (neste ciclo ou antes): a escrita pode esperar o B
    wire aw_ok = !m_awvalid || aw_hs;
    wire w_ok  = !m_wvalid  || w_hs;

    assign d_ready = r_hs || b_hs;
    assign d_rdata = (r_hs && (m_rresp == `AXI_RESP_OKAY)) ? m_rdata : 32'd0;

    always @(*) begin
        next = state;
        case (state)
            A_IDLE:    if (d_valid) next = (d_wstrb == 4'b0000) ? A_RD : A_WR;
            A_RD:      if (r_hs) next = A_IDLE;
            A_WR:      if (aw_ok && w_ok) next = A_WR_RESP;
            A_WR_RESP: if (b_hs) next = A_IDLE;
            default:   next = A_IDLE;
        endcase
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= A_IDLE;
            m_arvalid <= 1'b0;
            m_araddr  <= 32'd0;
            m_awvalid <= 1'b0;
            m_awaddr  <= 32'd0;
            m_wvalid  <= 1'b0;
            m_wdata   <= 32'd0;
            m_wstrb   <= 4'd0;
        end else begin
            state <= next;
            case (state)
                A_IDLE: if (d_valid) begin
                    if (d_wstrb == 4'b0000) begin
                        m_arvalid <= 1'b1;
                        m_araddr  <= {d_addr[31:2], 2'b00};
                    end else begin
                        m_awvalid <= 1'b1;
                        m_awaddr  <= {d_addr[31:2], 2'b00};
                        m_wvalid  <= 1'b1;
                        m_wdata   <= d_wdata;
                        m_wstrb   <= d_wstrb;
                    end
                end
                A_RD: if (m_arvalid && m_arready) m_arvalid <= 1'b0;
                A_WR: begin
                    if (aw_hs) m_awvalid <= 1'b0;
                    if (w_hs)  m_wvalid  <= 1'b0;
                end
                default: ;
            endcase
        end
    end

`ifdef DMA_ASSERT
    // A transacao e de 1 beat: o unico beat de R tem RLAST
    always @(posedge clk) begin
        if (rst_n && r_hs && !m_rlast)
            $error("cpu_axi_adapter: beat de R sem RLAST numa leitura de 1 beat");
        if (rst_n && (state == A_RD) && d_valid && (d_wstrb != 4'b0000))
            $error("cpu_axi_adapter: d_wstrb mudou durante uma leitura");
    end
`endif

    // RID e BID sao sempre 0 (1 transacao por vez); nao precisam ser conferidos
    wire unused_ok = &{1'b0, m_rid, m_bid, m_bresp};

endmodule

`default_nettype wire
