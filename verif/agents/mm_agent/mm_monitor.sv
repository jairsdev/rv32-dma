// Monitor passivo (plano, secao 7.5). Tudo o que publica vem do DUT: a caixa de
// correio, A, B e C lidas da DMEM e o pino irq. Nao consulta driver nem sequence.
class mm_monitor extends uvm_monitor;
    `uvm_component_utils(mm_monitor)

    mm_agent_cfg                        cfg;
    virtual mm_if                       vif;
    uvm_analysis_port #(mm_obs_item)    ap;
    int unsigned                        n_pub = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ap = new("ap", this);
        if (!uvm_config_db #(mm_agent_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_monitor sem mm_agent_cfg no config_db")
        vif = cfg.vif;
    endfunction

    function bit [31:0] mb(bit [31:0] off);
        return vif.dmem_read(MB_BASE + off);
    endfunction

    // Elemento int8 de A ou B: elem = sext8(palavra >> 8*end[1:0]) (README 3.3)
    function byte rd_byte(bit [31:0] addr);
        bit [31:0] w = vif.dmem_read({addr[31:2], 2'b00});
        return byte'(w >> (8 * addr[1:0]));
    endfunction

    task run_phase(uvm_phase phase);
        int unsigned last = 0;
        forever begin
            mm_obs_item obs;
            bit [31:0]  db;
            int unsigned waited;
            bit         irq_seen = 0;
            process     irq_proc;

            // inicio: MB_STATE = RUN com uma campainha nova (sem timeout: quem
            // limita a duracao e o teste)
            forever begin
                vif.wait_clks(cfg.poll_period);
                db = mb(MB_DOORBELL);
                if (vif.rst_n === 1'b1 && mb(MB_STATE) == ST_RUN && db != last && db != MB_EXIT)
                    break;
            end

            obs = mm_obs_item::type_id::create("obs");
            obs.start_time = $time;
            obs.job_id = db;
            obs.flags  = mb(MB_FLAGS);
            obs.addr_a = mb(MB_ADDR_A);
            obs.addr_b = mb(MB_ADDR_B);
            obs.addr_c = mb(MB_ADDR_C);
            obs.m      = mb(MB_DIM_M);
            obs.n      = mb(MB_DIM_N);
            obs.k      = mb(MB_DIM_K);
            read_ab(obs);

            // irq entre o inicio e o MB_END
            fork
                begin
                    irq_proc = process::self();
                    forever begin
                        @(vif.mon_cb);
                        if (vif.mon_cb.irq === 1'b1) irq_seen = 1;
                    end
                end
            join_none

            waited = 0;
            while (mb(MB_END) != obs.job_id) begin
                vif.wait_clks(cfg.poll_period);
                waited += cfg.poll_period;
                if (waited > cfg.job_timeout_cycles) begin
                    `uvm_error("MON_TIMEOUT", $sformatf("job %0d sem MB_END depois de %0d ciclos",
                                                        obs.job_id, cfg.job_timeout_cycles))
                    obs.timeout = 1;
                    break;
                end
            end
            if (irq_proc != null) irq_proc.kill();

            obs.end_time    = $time;
            obs.irq_seen    = irq_seen;
            obs.state       = mb(MB_STATE);
            obs.status      = mb(MB_STATUS);
            obs.status_w1c  = mb(MB_STATUS_W1C);
            obs.cycles      = mb(MB_CYCLES);
            obs.cyc_compute = mb(MB_CYC_COMPUTE);
            obs.info        = mb(MB_INFO);
            obs.wait_count  = mb(MB_WAIT_COUNT);
            read_c(obs);

            `uvm_info("MON", {"observado: ", obs.convert2string()}, UVM_MEDIUM)
            ap.write(obs);
            n_pub++;
            last = obs.job_id;
        end
    endtask

    function void read_ab(mm_obs_item obs);
        int sa = (obs.k + 3) / 4 * 4;      // STRIDE_A
        int sb = (obs.n + 3) / 4 * 4;      // STRIDE_B
        obs.a = new[obs.m];
        foreach (obs.a[i]) begin
            obs.a[i] = new[obs.k];
            foreach (obs.a[i][j]) obs.a[i][j] = rd_byte(obs.addr_a + i * sa + j);
        end
        obs.b = new[obs.k];
        foreach (obs.b[i]) begin
            obs.b[i] = new[obs.n];
            foreach (obs.b[i][j]) obs.b[i][j] = rd_byte(obs.addr_b + i * sb + j);
        end
    endfunction

    function void read_c(mm_obs_item obs);
        obs.c = new[obs.m];
        foreach (obs.c[i]) begin
            obs.c[i] = new[obs.n];
            foreach (obs.c[i][j]) obs.c[i][j] = int'(vif.dmem_read(obs.addr_c + 4 * (i * obs.n + j)));
        end
        obs.guard = vif.dmem_read(obs.addr_c + 4 * obs.m * obs.n);
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("MON", $sformatf("jobs publicados: %0d", n_pub), UVM_LOW)
    endfunction

endclass
