`timescale 1ns/1ps
`default_nettype none

// TB do cpu_axi_adapter (MAS 12.3): a Porta D dirigida como a CPU multiciclo faz
// (d_valid em nivel ate o d_ready, d_rdata amostrado no ciclo do d_ready),
//
//   driver -> cpu_axi_adapter -> axi_checker -> axi_rand_stall -> axi_mem_model
//
// O axi_mem_model responde DECERR fora de 0x1xxx_xxxx e SLVERR fora dos 64 KiB.
// Ele devolve RDATA = 0 em erro, entao o TB poe 0xBADBAD00 no RDATA de todo beat
// com erro no caminho de volta: assim da para ver que o adapter zera o dado.
//
// Conferido:
//   - cada acesso vira exatamente 1 transacao de 1 beat (AR ou AW+W), com
//     AxADDR = {d_addr[31:2], 2'b00}, AxLEN = 0, AxSIZE = 4 B, INCR, ID = 0,
//     WSTRB = d_wstrb, WDATA = d_wdata, WLAST = 1 (checker com perfil + placar);
//   - 1 pulso de d_ready por acesso, nunca sem d_valid;
//   - leitura OKAY: d_rdata = palavra da memoria (referencia mantida aqui);
//     leitura com erro: d_rdata = 0; escrita com erro: memoria intacta, d_ready;
//   - pedidos colados (d_valid de volta no ciclo seguinte ao d_ready, ou sem cair).
// Plusargs: +STALL +SEED=<s> (backpressure aleatoria)  +WFIRST (o slave aceita
//           o W antes do AW)  +N=<acessos aleatorios>  +VCD=<arq>
module tb_cpu_axi_adapter;

    localparam MEM_WORDS = 16384;
    localparam [31:0] BASE = 32'h1000_0000;
    localparam [31:0] BAD  = 32'hBADB_AD00;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    always #5 clk = ~clk;

    reg        stall_en = 1'b0;
    reg        w_first  = 1'b0;
    reg [31:0] seed     = 32'd1;
    integer    errors = 0, checks = 0;

    integer cyc = 0;
    always @(posedge clk) cyc = cyc + 1;

    // ------------------------------------------------------------------ Porta D
    reg         d_valid = 1'b0;
    reg  [31:0] d_addr  = 32'd0;
    reg  [3:0]  d_wstrb = 4'd0;
    reg  [31:0] d_wdata = 32'd0;
    wire        d_ready;
    wire [31:0] d_rdata;

    // ------------------------------------------------------------------ AXI
    wire [0:0]  awid, bid, arid, rid;
    wire [31:0] awaddr, wdata, araddr, rdata_a;
    wire [7:0]  awlen, arlen;
    wire [2:0]  awsize, arsize;
    wire [1:0]  awburst, arburst, bresp, rresp;
    wire [3:0]  wstrb;
    wire        awvalid, awready, wlast, wvalid, wready, bvalid, bready;
    wire        arvalid, arready, rlast, rvalid, rready;

    wire [0:0]  s_awid, s_bid, s_arid, s_rid;
    wire [31:0] s_awaddr, s_wdata, s_araddr, s_rdata;
    wire [7:0]  s_awlen, s_arlen;
    wire [2:0]  s_awsize, s_arsize;
    wire [1:0]  s_awburst, s_arburst, s_bresp, s_rresp;
    wire [3:0]  s_wstrb;
    wire        s_awvalid, s_awready, s_wlast, s_wvalid, s_wready, s_bvalid, s_bready;
    wire        s_arvalid, s_arready, s_rlast, s_rvalid, s_rready;

    // RDATA "sujo" em todo beat com erro (ver cabecalho)
    wire [31:0] rdata = (rresp != 2'b00) ? BAD : rdata_a;

    cpu_axi_adapter #(.ID_W(1)) u_dut (
        .clk(clk), .rst_n(rst_n),
        .d_valid(d_valid), .d_addr(d_addr), .d_wstrb(d_wstrb), .d_wdata(d_wdata),
        .d_ready(d_ready), .d_rdata(d_rdata),
        .m_awid(awid), .m_awaddr(awaddr), .m_awlen(awlen), .m_awsize(awsize),
        .m_awburst(awburst), .m_awvalid(awvalid), .m_awready(awready),
        .m_wdata(wdata), .m_wstrb(wstrb), .m_wlast(wlast), .m_wvalid(wvalid), .m_wready(wready),
        .m_bid(bid), .m_bresp(bresp), .m_bvalid(bvalid), .m_bready(bready),
        .m_arid(arid), .m_araddr(araddr), .m_arlen(arlen), .m_arsize(arsize),
        .m_arburst(arburst), .m_arvalid(arvalid), .m_arready(arready),
        .m_rid(rid), .m_rdata(rdata), .m_rresp(rresp), .m_rlast(rlast),
        .m_rvalid(rvalid), .m_rready(rready)
    );

    axi_checker #(.ID_W(1), .CHECK_PROFILE(1), .NAME("adapter")) u_chk (
        .clk(clk), .rst_n(rst_n),
        .awid(awid), .awaddr(awaddr), .awlen(awlen), .awsize(awsize), .awburst(awburst),
        .awvalid(awvalid), .awready(awready),
        .wdata(wdata), .wstrb(wstrb), .wlast(wlast), .wvalid(wvalid), .wready(wready),
        .bid(bid), .bresp(bresp), .bvalid(bvalid), .bready(bready),
        .arid(arid), .araddr(araddr), .arlen(arlen), .arsize(arsize), .arburst(arburst),
        .arvalid(arvalid), .arready(arready),
        .rid(rid), .rdata(rdata), .rresp(rresp), .rlast(rlast), .rvalid(rvalid), .rready(rready)
    );

    axi_rand_stall #(.ID_W(1)) u_stall (
        .clk(clk), .rst_n(rst_n), .enable(stall_en), .seed(seed),
        .m_awid(awid), .m_awaddr(awaddr), .m_awlen(awlen), .m_awsize(awsize),
        .m_awburst(awburst), .m_awvalid(awvalid), .m_awready(awready),
        .m_wdata(wdata), .m_wstrb(wstrb), .m_wlast(wlast), .m_wvalid(wvalid), .m_wready(wready),
        .m_bid(bid), .m_bresp(bresp), .m_bvalid(bvalid), .m_bready(bready),
        .m_arid(arid), .m_araddr(araddr), .m_arlen(arlen), .m_arsize(arsize),
        .m_arburst(arburst), .m_arvalid(arvalid), .m_arready(arready),
        .m_rid(rid), .m_rdata(rdata_a), .m_rresp(rresp), .m_rlast(rlast),
        .m_rvalid(rvalid), .m_rready(rready),
        .s_awid(s_awid), .s_awaddr(s_awaddr), .s_awlen(s_awlen), .s_awsize(s_awsize),
        .s_awburst(s_awburst), .s_awvalid(s_awvalid), .s_awready(s_awready),
        .s_wdata(s_wdata), .s_wstrb(s_wstrb), .s_wlast(s_wlast), .s_wvalid(s_wvalid),
        .s_wready(s_wready),
        .s_bid(s_bid), .s_bresp(s_bresp), .s_bvalid(s_bvalid), .s_bready(s_bready),
        .s_arid(s_arid), .s_araddr(s_araddr), .s_arlen(s_arlen), .s_arsize(s_arsize),
        .s_arburst(s_arburst), .s_arvalid(s_arvalid), .s_arready(s_arready),
        .s_rid(s_rid), .s_rdata(s_rdata), .s_rresp(s_rresp), .s_rlast(s_rlast),
        .s_rvalid(s_rvalid), .s_rready(s_rready)
    );

    axi_mem_model #(.ID_W(1), .MEM_WORDS(MEM_WORDS)) u_mem (
        .clk(clk), .rst_n(rst_n), .w_first(w_first),
        .awid(s_awid), .awaddr(s_awaddr), .awlen(s_awlen), .awsize(s_awsize),
        .awburst(s_awburst), .awvalid(s_awvalid), .awready(s_awready),
        .wdata(s_wdata), .wstrb(s_wstrb), .wlast(s_wlast), .wvalid(s_wvalid), .wready(s_wready),
        .bid(s_bid), .bresp(s_bresp), .bvalid(s_bvalid), .bready(s_bready),
        .arid(s_arid), .araddr(s_araddr), .arlen(s_arlen), .arsize(s_arsize),
        .arburst(s_arburst), .arvalid(s_arvalid), .arready(s_arready),
        .rid(s_rid), .rdata(s_rdata), .rresp(s_rresp), .rlast(s_rlast), .rvalid(s_rvalid),
        .rready(s_rready)
    );

    // ------------------------------------------------------------------ apoio
    reg [31:0] golden [0:MEM_WORDS-1];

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

    // ------------------------------------------------------------------ placar
    // O pedido corrente da Porta D (registrado no driver) contra o que sai no AXI
    reg  [31:0] cur_addr, cur_wdata;
    reg  [3:0]  cur_wstrb;
    integer n_rd = 0, n_wr = 0, n_ar = 0, n_aw = 0, n_w = 0, n_dready = 0, mon_err = 0;

    task mon_fail;
        input [8*80-1:0] msg;
        begin
            mon_err = mon_err + 1;
            errors  = errors + 1;
            if (mon_err <= 10) $display("[%0t] FALHA placar: %0s", $time, msg);
        end
    endtask

    always @(posedge clk) if (rst_n) begin
        if (arvalid && arready) begin
            n_ar = n_ar + 1;
            if (araddr !== {cur_addr[31:2], 2'b00}) mon_fail("ARADDR diferente de {d_addr[31:2], 00}");
            if (arid !== 1'b0 || arlen !== 8'd0) mon_fail("ARID ou ARLEN diferente de 0");
            if (cur_wstrb !== 4'd0) mon_fail("AR para um pedido de escrita");
        end
        if (awvalid && awready) begin
            n_aw = n_aw + 1;
            if (awaddr !== {cur_addr[31:2], 2'b00}) mon_fail("AWADDR diferente de {d_addr[31:2], 00}");
            if (awid !== 1'b0 || awlen !== 8'd0) mon_fail("AWID ou AWLEN diferente de 0");
            if (cur_wstrb === 4'd0) mon_fail("AW para um pedido de leitura");
        end
        if (wvalid && wready) begin
            n_w = n_w + 1;
            if (wdata !== cur_wdata || wstrb !== cur_wstrb || wlast !== 1'b1)
                mon_fail("W diferente de d_wdata / d_wstrb ou sem WLAST");
        end
        if (d_ready) begin
            n_dready = n_dready + 1;
            if (!d_valid) mon_fail("d_ready sem d_valid");
        end
    end

    // ------------------------------------------------------------------ driver
    // Um acesso como a CPU: d_valid sobe numa borda e cai na borda em que o
    // d_ready e visto. gap = ciclos com d_valid em 0 antes do proximo (0 = colado).
    reg [31:0] rd_val;
    integer    lat;

    task access;
        input [31:0] addr;
        input [3:0]  strb;
        input [31:0] data;
        input integer gap;
        integer t0;
        begin
            if (gap > 0) repeat (gap) @(posedge clk);
            // pedido novo na borda (com gap = 0, sem d_valid cair)
            d_valid   <= 1'b1;
            d_addr    <= addr;
            d_wstrb   <= strb;
            d_wdata   <= data;
            cur_addr  = addr;
            cur_wstrb = strb;
            cur_wdata = data;
            t0 = cyc;
            @(negedge clk);
            while (!d_ready && cyc - t0 < 2000) @(negedge clk);
            if (!d_ready) fail("timeout esperando d_ready");
            rd_val = d_rdata;
            lat = cyc - t0;
            if (strb == 4'd0) n_rd = n_rd + 1; else n_wr = n_wr + 1;
            @(posedge clk);
            d_valid <= 1'b0;
        end
    endtask

    // Erro esperado para o endereco (o mesmo criterio do axi_mem_model)
    function is_err;
        input [31:0] a;
        is_err = (a[31:28] != 4'h1) || (a[27:16] != 12'd0);
    endfunction

    task do_store;
        input [31:0] addr;
        input [1:0]  size;     // 0 = sb, 1 = sh, 2 = sw
        input [31:0] val;
        input integer gap;
        reg [3:0]  strb;
        reg [31:0] lane;
        integer b, idx;
        begin
            case (size)
                2'd0:    begin strb = 4'b0001 << addr[1:0];          lane = val << (8 * addr[1:0]); end
                2'd1:    begin strb = 4'b0011 << {addr[1], 1'b0};    lane = val << (16 * addr[1]); end
                default: begin strb = 4'b1111;                       lane = val; end
            endcase
            access(addr, strb, lane, gap);
            if (!is_err(addr)) begin
                idx = addr[15:2];
                for (b = 0; b < 4; b = b + 1)
                    if (strb[b]) golden[idx][8 * b +: 8] = lane[8 * b +: 8];
            end
        end
    endtask

    task do_load;
        input [31:0] addr;
        input integer gap;
        reg [31:0] exp;
        begin
            access(addr, 4'd0, 32'd0, gap);
            exp = is_err(addr) ? 32'd0 : golden[addr[15:2]];
            checks = checks + 1;
            if (rd_val !== exp) begin
                errors = errors + 1;
                $display("[%0t] FALHA: leitura em %h: d_rdata = %h, esperado %h", $time, addr, rd_val, exp);
            end
        end
    endtask

    // ------------------------------------------------------------------ sequencia
    reg [8*256-1:0] vcd_file;
    integer i, n, gap, kind, lat_rd, lat_wr, mismatch;
    reg [31:0] r, a;
    integer    rseed;

    initial begin : main
        n = 2000;
        if ($test$plusargs("STALL"))  stall_en = 1'b1;
        if ($test$plusargs("WFIRST")) w_first  = 1'b1;
        if ($value$plusargs("SEED=%d", seed)) ;
        if ($value$plusargs("N=%d", n)) ;
        rseed = seed * 17 + 1;
        if ($value$plusargs("VCD=%s", vcd_file)) begin
            $dumpfile(vcd_file);
            $dumpvars(0, tb_cpu_axi_adapter);
        end
        #1;
        for (i = 0; i < MEM_WORDS; i = i + 1) golden[i] = 32'd0;   // o modelo zera no inicio

        repeat (3) @(posedge clk);
        rst_n <= 1'b1;
        repeat (3) @(posedge clk);

        // 1. palavra, meia e byte em todas as posicoes; releitura de cada uma
        do_store(BASE | 32'h100, 2'd2, 32'h1122_3344, 2);  lat_wr = lat;
        do_load (BASE | 32'h100, 2);                       lat_rd = lat;
        for (i = 0; i < 4; i = i + 1) begin
            do_store(BASE | 32'h200 | i, 2'd0, 32'hA0 + i, 1);
            do_load (BASE | 32'h200 | i, 1);                // endereco desalinhado: AxADDR alinha
        end
        do_store(BASE | 32'h300, 2'd1, 32'hBEEF, 1);
        do_store(BASE | 32'h302, 2'd1, 32'hCAFE, 1);
        do_load (BASE | 32'h303, 1);
        if (!stall_en) $display("MEDIDA: leitura %0d ciclos e escrita %0d ciclos do d_valid ao d_ready",
                                lat_rd, lat_wr);

        // 2. erros: DECERR (fora do mapa) e SLVERR (fora dos 64 KiB) em leitura e escrita
        do_store(32'h2000_0040, 2'd2, 32'hDEAD_0001, 1);
        do_load (32'h2000_0040, 1);
        do_store(32'h1003_0000, 2'd2, 32'hDEAD_0002, 1);
        do_load (32'h1003_0000, 1);
        do_load (32'h0000_0010, 0);                         // IMEM nao e visivel pela Porta D
        do_load (BASE | 32'h100, 0);                        // e o caminho bom continua

        // 3. pedidos colados: d_valid nao cai entre um pedido e o outro
        for (i = 0; i < 16; i = i + 1) begin
            do_store(BASE | 32'h400 | (4 * i), 2'd2, 32'h5000 + i, 0);
            do_load (BASE | 32'h400 | (4 * i), 0);
        end

        // 4. aleatorio: sb/sh/sw/lw, 5 % de erro, gap 0 a 3
        for (i = 0; i < n; i = i + 1) begin
            r = $random(rseed);
            a = BASE | {16'd0, 4'd0, r[11:2], 2'b00} | r[13:12];
            if (r[20:16] == 5'd0)      a = 32'h3000_0000 | (a & 32'hFFFF);
            else if (r[20:16] == 5'd1) a = 32'h1001_0000 | (a & 32'hFFFF);
            gap  = r[23:22];
            kind = r[26:24];
            if (kind < 3)
                do_load(a, gap);
            else if (kind == 3)
                do_store(a, 2'd0, $random(rseed), gap);
            else if (kind == 4)
                do_store({a[31:1], 1'b0}, 2'd1, $random(rseed), gap);
            else
                do_store({a[31:2], 2'b00}, 2'd2, $random(rseed), gap);
        end

        // ---------------------------------------------------------- fim
        repeat (10) @(posedge clk);
        mismatch = 0;
        for (i = 0; i < MEM_WORDS; i = i + 1)
            if (u_mem.mem[i] !== golden[i]) mismatch = mismatch + 1;
        expect_eq("palavras da memoria fora da referencia", mismatch, 0);
        expect_eq("AR aceitos = leituras", n_ar, n_rd);
        expect_eq("AW aceitos = escritas", n_aw, n_wr);
        expect_eq("beats de W = escritas", n_w, n_wr);
        expect_eq("pulsos de d_ready = acessos", n_dready, n_rd + n_wr);
        expect_eq("violacoes do axi_checker", u_chk.violations, 0);
        expect_eq("erros do placar", mon_err, 0);

        if (errors == 0)
            $display("TB_ADAPTER STALL=%0d WFIRST=%0d SEED=%0d: PASS (%0d leituras, %0d escritas, %0d checagens)",
                     stall_en, w_first, seed, n_rd, n_wr, checks);
        else
            $display("TB_ADAPTER STALL=%0d WFIRST=%0d SEED=%0d: FAIL (%0d erros)", stall_en, w_first, seed, errors);
        $finish;
    end

    initial begin
        #20_000_000;
        $display("TB_ADAPTER: FAIL (timeout global)");
        $finish;
    end

endmodule

`default_nettype wire
