// Monitor passivo (plano, secao 7.5). Tudo o que publica vem do DUT: a caixa de
// correio, A, B e C lidas da DMEM, a DMEM inteira antes e depois do job e os
// pinos irq e halt. Nao consulta driver nem sequence.
class mm_monitor extends uvm_monitor;
    `uvm_component_utils(mm_monitor)

    mm_agent_cfg                        cfg;
    virtual mm_if                       vif;
    uvm_analysis_port #(mm_obs_item)    ap;
    int unsigned                        n_pub = 0;
    int unsigned                        n_reset_discard = 0;   // jobs interrompidos por reset (CEN-09)
    int unsigned                        n_irq_in_reset  = 0;   // irq = 1 com rst_n = 0 (SB_RST)
    longint unsigned                    min_cycles = 0;        // menor job observado (LIM-11)
    bit                                 rst_seen;              // rst_n caiu desde o inicio do job
    bit                                 started_any = 0;       // ja houve inicio de job (ignora o reset de power-on)
    bit                                 rst_pending = 0;       // houve reset desde a ultima publicacao (cg_seq)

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

    // Elemento int8 de A ou B: elem = sext8(palavra >> 8*end[1:0]) (README 3.3).
    // Conta X/Z na palavra (LIM-03); fora da DMEM o elemento nao e observavel.
    function byte rd_byte(bit [31:0] addr, ref int unsigned nx);
        logic [31:0] w;
        if (!mm_in_dmem(addr)) return 0;
        w = vif.dmem_read4({addr[31:2], 2'b00});
        if ($isunknown(w[8 * addr[1:0] +: 8])) nx++;
        return byte'(w >> (8 * addr[1:0]));
    endfunction

    // rst_n = 0 em qualquer borda desde o inicio do job; irq tem de ficar em 0
    // durante o reset (o pino e registrado com reset assincrono)
    task watch_reset();
        forever begin
            @(posedge vif.clk);
            if (vif.rst_n !== 1'b1) begin
                rst_seen = 1;
                if (started_any) rst_pending = 1;
                if (vif.irq === 1'b1) begin
                    n_irq_in_reset++;
                    `uvm_error("SB_RST", "irq = 1 com rst_n = 0")
                end
            end
        end
    endtask

    task run_phase(uvm_phase phase);
        int unsigned last = 0;
        fork watch_reset(); join_none
        forever begin
            mm_obs_item   obs;
            bit [31:0]    db;
            int unsigned  waited, limit, cont0;
            bit           irq_seen = 0;
            bit           discard  = 0;
            process       irq_proc;
            logic [31:0]  snap0[], snap1[];

            // inicio: MB_STATE = RUN com uma campainha nova (sem timeout: quem
            // limita a duracao e o teste)
            forever begin
                vif.wait_clks(cfg.poll_period);
                db = mb(MB_DOORBELL);
                if (vif.rst_n === 1'b1 && mb(MB_STATE) == ST_RUN && db != last && db != MB_EXIT && db != 0)
                    break;
            end
            rst_seen    = 0;
            started_any = 1;
            // DMEM inteira no inicio (LIM-04). O START do firmware vem centenas de
            // ciclos depois de MB_STATE = RUN, entao o DMA ainda nao escreveu nada.
            vif.dmem_snapshot(snap0);
            cont0 = vif.contention_cycles;

            obs = mm_obs_item::type_id::create("obs");
            obs.start_time = $time;
            obs.job_id   = db;
            obs.flags    = mb(MB_FLAGS);
            obs.addr_a   = mb(MB_ADDR_A);
            obs.addr_b   = mb(MB_ADDR_B);
            obs.addr_c   = mb(MB_ADDR_C);
            obs.m        = mb(MB_DIM_M);
            obs.n        = mb(MB_DIM_N);
            obs.k        = mb(MB_DIM_K);
            obs.sr_delay = mb(MB_SR_DELAY);
            obs.stall_on = cfg.stall;
            read_ab(obs);
            foreach (obs.scratch_before[i]) obs.scratch_before[i] = snap0[(MB_SCRATCH >> 2) + i];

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
            limit  = cfg.job_timeout(obs.m, obs.n, obs.k);
            while (mb(MB_END) != obs.job_id) begin
                vif.wait_clks(cfg.poll_period);
                waited += cfg.poll_period;
                if (rst_seen) begin discard = 1; break; end
                if (waited > limit) begin
                    `uvm_error("MON_TIMEOUT", $sformatf("job %0d sem MB_END depois de %0d ciclos",
                                                        obs.job_id, limit))
                    obs.timeout = 1;
                    break;
                end
            end
            if (irq_proc != null) irq_proc.kill();
            if (rst_seen) discard = 1;

            if (discard) begin
                // reset no meio do job (CEN-09): o job nao tem resultado definido
                n_reset_discard++;
                `uvm_info("MON", $sformatf("job %0d interrompido por reset: descartado", obs.job_id), UVM_MEDIUM)
                last = obs.job_id;
                continue;
            end

            obs.end_time    = $time;
            obs.irq_seen    = irq_seen;
            obs.halt_at_end = (vif.halt === 1'b1);
            obs.state       = mb(MB_STATE);
            obs.status      = mb(MB_STATUS);
            obs.status_w1c  = mb(MB_STATUS_W1C);
            obs.cycles      = mb(MB_CYCLES);
            obs.cyc_compute = mb(MB_CYC_COMPUTE);
            obs.info        = mb(MB_INFO);
            obs.wait_count  = mb(MB_WAIT_COUNT);
            obs.busy_status = mb(MB_BUSY_STATUS);
            obs.rb_addr_a   = mb(MB_RB_ADDR_A);
            obs.rb_dim_m    = mb(MB_RB_DIM_M);
            obs.contention  = vif.contention_cycles - cont0;
            read_c(obs);
            vif.dmem_snapshot(snap1);
            foreach (obs.scratch_after[i]) obs.scratch_after[i] = snap1[(MB_SCRATCH >> 2) + i];
            diff_mem(obs, snap0, snap1);

            if (!obs.timeout) begin
                longint unsigned d = (obs.end_time - obs.start_time) / 10;   // ciclos de 10 ns
                if (min_cycles == 0 || d < min_cycles) min_cycles = d;
            end

            obs.after_reset = rst_pending;
            rst_pending     = 0;
            `uvm_info("MON", {"observado: ", obs.convert2string()}, UVM_MEDIUM)
            ap.write(obs);
            n_pub++;
            last = db;
        end
    endtask

    function void read_ab(mm_obs_item obs);
        int sa = mm_stride8(obs.k);      // STRIDE_A
        int sb = mm_stride8(obs.n);      // STRIDE_B
        int unsigned xa = 0, xb = 0;
        obs.a = new[obs.m];
        foreach (obs.a[i]) begin
            obs.a[i] = new[obs.k];
            foreach (obs.a[i][j]) obs.a[i][j] = rd_byte(obs.addr_a + i * sa + j, xa);
        end
        obs.b = new[obs.k];
        foreach (obs.b[i]) begin
            obs.b[i] = new[obs.n];
            foreach (obs.b[i][j]) obs.b[i][j] = rd_byte(obs.addr_b + i * sb + j, xb);
        end
        obs.x_a = xa;
        obs.x_b = xb;
    endfunction

    function void read_c(mm_obs_item obs);
        obs.c = new[obs.m];
        foreach (obs.c[i]) begin
            obs.c[i] = new[obs.n];
            foreach (obs.c[i][j]) begin
                bit [31:0]   addr = obs.addr_c + 4 * (i * obs.n + j);
                logic [31:0] w;
                if (!mm_in_dmem(addr) || addr[1:0] != 0) begin obs.c[i][j] = 0; continue; end
                w = vif.dmem_read4(addr);
                if ($isunknown(w)) obs.x_c++;
                obs.c[i][j] = int'(w);
            end
        end
        begin
            bit [31:0] ga = obs.addr_c + 4 * obs.m * obs.n;
            obs.guard_valid = mm_in_dmem(ga) && ga[1:0] == 0;
            obs.guard = obs.guard_valid ? vif.dmem_read(ga) : 0;
        end
        // campos de saida da caixa
        for (bit [31:0] off = MB_STATE; off <= MB_END; off += 4)
            if ($isunknown(vif.dmem_read4(MB_BASE + off))) obs.x_mb++;
    endfunction

    // Toda palavra da DMEM que mudou durante o job (sem filtro: quem decide o
    // que era permitido e o scoreboard, com as regioes do ref model)
    function void diff_mem(mm_obs_item obs, const ref logic [31:0] s0[], const ref logic [31:0] s1[]);
        foreach (s1[i]) begin
            if (s1[i] !== s0[i]) begin
                mm_mem_diff_t d;
                d.addr   = DMEM_BASE_A + 4 * i;
                d.val0   = s0[i];
                d.val1   = s1[i];
                obs.mem_diff.push_back(d);
            end
            if ($isunknown(s1[i])) obs.x_any++;
        end
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("MON", $sformatf("jobs publicados: %0d  descartados por reset: %0d  menor job: %0d ciclos (polling a cada %0d)",
                                   n_pub, n_reset_discard, min_cycles, cfg.poll_period), UVM_LOW)
    endfunction

endclass
