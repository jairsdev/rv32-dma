// Driver (plano, secao 7.4): reset, carga do firmware e da DMEM por backdoor,
// MB_DOORBELL por ultimo. Nao publica nada e nao fala com o monitor.
class mm_driver extends uvm_driver #(mm_job_item);
    `uvm_component_utils(mm_driver)

    mm_agent_cfg   cfg;
    virtual mm_if  vif;
    int unsigned   job_id      = 0;
    bit            first       = 1;
    int unsigned   n_reset_mid = 0;     // jobs com reset no meio (o monitor descarta)
    int unsigned   n_reset_idle = 0;    // resets entre jobs

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(mm_agent_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_driver sem mm_agent_cfg no config_db")
        vif = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
        vif.rst_n <= 1'b0;
        forever begin
            seq_item_port.get_next_item(req);
            `uvm_info("DRV", {"recebido: ", req.convert2string()}, UVM_HIGH)
            drive(req);
            seq_item_port.item_done();
        end
    endtask

    // Le a caixa a cada poll_period ciclos ate a palavra valer 'val'
    task wait_mb(bit [31:0] off, bit [31:0] val, string what, int unsigned limit = 0);
        int unsigned n = 0;
        if (limit == 0) limit = cfg.job_timeout(64, 64, 64);
        while (vif.dmem_read(MB_BASE + off) != val) begin
            vif.wait_clks(cfg.poll_period);
            n += cfg.poll_period;
            if (n > limit)
                `uvm_fatal("DRV_TIMEOUT", $sformatf("%0d ciclos esperando %s (job %0d)", limit, what, job_id))
        end
    endtask

    // A e B com o layout do README 3.3: int8 empacotados, linhas alinhadas em 4
    // bytes. So as palavras dentro da DMEM (INJ_SLV_A_PARTIAL: A sai da DMEM).
    task write_mat(bit [31:0] base, const ref byte x[][], input int rows, input int cols);
        int stride = mm_stride8(cols);
        for (int i = 0; i < rows; i++)
            for (int w = 0; w < stride / 4; w++) begin
                bit [31:0] word = 32'h0;
                bit [31:0] addr = base + i * stride + 4 * w;
                for (int bb = 0; bb < 4; bb++)
                    if (4 * w + bb < cols) word[8 * bb +: 8] = x[i][4 * w + bb];
                if (mm_in_dmem(addr)) vif.dmem_write(addr, word);
            end
    endtask

    // Reset com o sistema parado: rst_n = 0 por 'len' ciclos. Durante o reset a
    // caixa volta ao estado inicial por backdoor (SD242 6: carga com o sistema
    // em reset): MB_DOORBELL = 0 para o firmware nao repetir o job, MB_END = 0 e
    // MB_STATE = ST_RESET. Depois espera o firmware voltar a ST_IDLE.
    task do_reset(int unsigned len);
        vif.rst_n <= 1'b0;
        vif.wait_clks(2);
        vif.dmem_write(MB_BASE + MB_DOORBELL, 32'h0);
        vif.dmem_write(MB_BASE + MB_END,      32'h0);
        vif.dmem_write(MB_BASE + MB_STATE,    ST_RESET);
        vif.wait_clks(len > 2 ? len - 2 : 1);
        vif.rst_n <= 1'b1;
        wait_mb(MB_STATE, ST_IDLE, "MB_STATE = IDLE depois do reset", 20000);
    endtask

    task drive(mm_job_item it);
        if (first) begin
            // 1o item: reset, firmware na IMEM e DMEM zerada
            vif.rst_n <= 1'b0;
            vif.wait_clks(2);
            vif.imem_load(cfg.fw_hex);
            vif.dmem_clear();
            vif.wait_clks(10);
        end else begin
            wait_mb(MB_STATE, ST_IDLE, "MB_STATE = IDLE");
        end

        if (it.kind == EXIT) begin
            vif.dmem_write(MB_BASE + MB_DOORBELL, MB_EXIT);
            if (first) begin vif.rst_n <= 1'b1; first = 0; end
            wait_mb(MB_END, MB_EXIT, "MB_END = MB_EXIT");
            `uvm_info("DRV", "MB_EXIT confirmado pelo firmware", UVM_MEDIUM)
            return;
        end

        if (it.kind == RESET) begin
            if (first) begin
                vif.rst_n <= 1'b1;
                first = 0;
                wait_mb(MB_STATE, ST_IDLE, "MB_STATE = IDLE", 20000);
            end
            `uvm_info("DRV", $sformatf("reset entre jobs: %0d ciclos", it.reset_len), UVM_MEDIUM)
            do_reset(it.reset_len);
            n_reset_idle++;
            return;
        end

        // A, B, C preenchida com C_POISON (LIM-02) e a palavra-guarda, nos
        // enderecos reais; na caixa vao os valores com o defeito pedido (mb_*)
        write_mat(it.addr_a, it.a, it.m, it.k);
        write_mat(it.addr_b, it.b, it.k, it.n);
        for (int i = 0; i < it.m * it.n; i++)
            if (mm_in_dmem(it.addr_c + 4 * i)) vif.dmem_write(it.addr_c + 4 * i, C_POISON);
        if (mm_in_dmem(it.addr_c + 4 * it.m * it.n))
            vif.dmem_write(it.addr_c + 4 * it.m * it.n, GUARD_WORD);
`ifdef MM_ENV_CHECK
        // Checagem do proprio ambiente (plano 13.2), so com -define MM_ENV_CHECK:
        // A[0][0] na DMEM fica diferente do item. Como o ref model usa a A lida da
        // DMEM pelo monitor, o teste tem de continuar passando.
        begin
            bit [31:0] w = vif.dmem_read(it.addr_a);
            vif.dmem_write(it.addr_a, {w[31:8], w[7:0] ^ 8'h01});
            `uvm_info("DRV", $sformatf("MM_ENV_CHECK: A[0][0] na DMEM = %0d, no item = %0d",
                                       $signed(w[7:0] ^ 8'h01), it.a[0][0]), UVM_LOW)
        end
`endif
`ifdef MM_ENV_CHECK_X
        // Autoteste (plano 13.3): X na palavra de A[0][0]. O monitor tem de
        // acusar X em A (e o DUT propaga o X para C): SB_X.
        vif.dmem_write4(it.addr_a, 32'hxxxx_xxxx);
        `uvm_info("DRV", "MM_ENV_CHECK_X: X escrito em A[0][0]", UVM_LOW)
`endif

        // entrada da caixa e, por ultimo, a campainha
        vif.dmem_write(MB_BASE + MB_FLAGS,    it.flags);
        vif.dmem_write(MB_BASE + MB_ADDR_A,   it.mb_addr_a);
        vif.dmem_write(MB_BASE + MB_ADDR_B,   it.mb_addr_b);
        vif.dmem_write(MB_BASE + MB_ADDR_C,   it.mb_addr_c);
        vif.dmem_write(MB_BASE + MB_DIM_M,    it.mb_m);
        vif.dmem_write(MB_BASE + MB_DIM_N,    it.mb_n);
        vif.dmem_write(MB_BASE + MB_DIM_K,    it.mb_k);
        vif.dmem_write(MB_BASE + MB_SR_DELAY, it.sr_delay);
        job_id++;
        vif.dmem_write(MB_BASE + MB_DOORBELL, job_id);
        `uvm_info("DRV", $sformatf("job %0d entregue: %s", job_id, it.convert2string()), UVM_MEDIUM)
        if (first) begin
            vif.rst_n <= 1'b1;
            first = 0;
        end

        if (it.reset_mid) begin
            // CEN-09: reset assincrono 'reset_delay' ciclos depois do inicio do job.
            // Se o job terminar antes (MB_END), o reset vira um reset entre jobs:
            // o monitor publica o job normalmente e os contadores continuam batendo.
            bit ended = 0;
            wait_mb(MB_STATE, ST_RUN, "MB_STATE = RUN", 20000);
            for (int unsigned c = 0; c < it.reset_delay; c++) begin
                vif.wait_clks(1);
                if (vif.dmem_read(MB_BASE + MB_END) == job_id) begin ended = 1; break; end
            end
            if (ended) begin
                vif.wait_clks(2 * cfg.poll_period);
                `uvm_info("DRV", $sformatf("job %0d terminou antes do reset (atraso %0d): reset entre jobs de %0d ciclos",
                                           job_id, it.reset_delay, it.reset_len), UVM_MEDIUM)
                do_reset(it.reset_len);
                n_reset_idle++;
                return;
            end
            `uvm_info("DRV", $sformatf("job %0d: reset no meio do job (%0d ciclos depois do RUN, %0d ciclos)",
                                       job_id, it.reset_delay, it.reset_len), UVM_MEDIUM)
            do_reset(it.reset_len);
            n_reset_mid++;
            return;
        end

        wait_mb(MB_END, job_id, $sformatf("MB_END = %0d", job_id), cfg.job_timeout(it.m, it.n, it.k));
        // O monitor tambem le a caixa a cada poll_period ciclos. Antes de liberar o
        // proximo item (que reescreve A, B e C), espera o bastante para ele ter
        // visto o MB_END e lido C.
        vif.wait_clks(2 * cfg.poll_period);
    endtask

endclass
