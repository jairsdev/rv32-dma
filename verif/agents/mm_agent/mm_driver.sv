// Driver (plano, secao 7.4): reset, carga do firmware e da DMEM por backdoor,
// MB_DOORBELL por ultimo. Nao publica nada e nao fala com o monitor.
class mm_driver extends uvm_driver #(mm_job_item);
    `uvm_component_utils(mm_driver)

    mm_agent_cfg   cfg;
    virtual mm_if  vif;
    int unsigned   job_id = 0;
    bit            first  = 1;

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
    task wait_mb(bit [31:0] off, bit [31:0] val, string what);
        int unsigned n = 0;
        while (vif.dmem_read(MB_BASE + off) != val) begin
            vif.wait_clks(cfg.poll_period);
            n += cfg.poll_period;
            if (n > cfg.job_timeout_cycles)
                `uvm_fatal("DRV_TIMEOUT", $sformatf("%0d ciclos esperando %s (job %0d)",
                                                    cfg.job_timeout_cycles, what, job_id))
        end
    endtask

    // A e B com o layout do README 3.3: int8 empacotados, linhas alinhadas em 4 bytes
    task write_mat(bit [31:0] base, const ref byte x[][], input int rows, input int cols);
        int stride = (cols + 3) / 4 * 4;
        for (int i = 0; i < rows; i++)
            for (int w = 0; w < stride / 4; w++) begin
                bit [31:0] word = 32'h0;
                for (int bb = 0; bb < 4; bb++)
                    if (4 * w + bb < cols) word[8 * bb +: 8] = x[i][4 * w + bb];
                vif.dmem_write(base + i * stride + 4 * w, word);
            end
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

        // A, B, C zerada e a palavra-guarda
        write_mat(it.addr_a, it.a, it.m, it.k);
        write_mat(it.addr_b, it.b, it.k, it.n);
        for (int i = 0; i < it.m * it.n; i++) vif.dmem_write(it.addr_c + 4 * i, 32'h0);
        vif.dmem_write(it.addr_c + 4 * it.m * it.n, 32'hDEAD_BEEF);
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

        // entrada da caixa e, por ultimo, a campainha
        vif.dmem_write(MB_BASE + MB_FLAGS,  it.flags);
        vif.dmem_write(MB_BASE + MB_ADDR_A, it.addr_a);
        vif.dmem_write(MB_BASE + MB_ADDR_B, it.addr_b);
        vif.dmem_write(MB_BASE + MB_ADDR_C, it.addr_c);
        vif.dmem_write(MB_BASE + MB_DIM_M,  it.m);
        vif.dmem_write(MB_BASE + MB_DIM_N,  it.n);
        vif.dmem_write(MB_BASE + MB_DIM_K,  it.k);
        job_id++;
        vif.dmem_write(MB_BASE + MB_DOORBELL, job_id);
        `uvm_info("DRV", $sformatf("job %0d entregue: %0dx%0dx%0d (MxKxN) flags=%0h modo=%s",
                                   job_id, it.m, it.k, it.n, it.flags, it.data_mode.name()), UVM_MEDIUM)
        if (first) begin
            vif.rst_n <= 1'b1;
            first = 0;
        end

        wait_mb(MB_END, job_id, $sformatf("MB_END = %0d", job_id));
        // O monitor tambem le a caixa a cada poll_period ciclos. Antes de liberar o
        // proximo item (que reescreve A, B e C), espera o bastante para ele ter
        // visto o MB_END e lido C.
        vif.wait_clks(2 * cfg.poll_period);
    endtask

endclass
