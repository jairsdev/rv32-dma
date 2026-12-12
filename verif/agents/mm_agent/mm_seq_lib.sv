// Biblioteca de sequences (plano, secao 9)

// ---------------------------------------------------------------------------
// Base: cfg do agente e send_job() com start_item / randomize / finish_item
// ---------------------------------------------------------------------------
class mm_base_seq extends uvm_sequence #(mm_job_item);
    `uvm_object_utils(mm_base_seq)

    mm_agent_cfg         cfg;
    static int unsigned  n_sent = 0;     // jobs entregues ao driver (sem o EXIT)

    function new(string name = "mm_base_seq");
        super.new(name);
    endfunction

    task pre_body();
        if (!uvm_config_db #(mm_agent_cfg)::get(m_sequencer, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "sequence sem mm_agent_cfg (rodar num sequencer do mm_agent)")
    endtask

    // Job dirigido: dimensoes, flags e modo fixos; os dados vem do post_randomize
    task send_job(int unsigned m, int unsigned n, int unsigned k, bit [31:0] flags,
                  mm_data_mode_e mode);
        mm_job_item it = mm_job_item::type_id::create("job");
        start_item(it);
        it.t = cfg.array_size;
        it.c_dims_range.constraint_mode(0);      // dirigidos chegam a 64
        it.c_dims_dist.constraint_mode(0);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k;
                                   flags == local::flags; data_mode == local::mode; })
            `uvm_fatal("RAND", $sformatf("randomize falhou para %0dx%0dx%0d", m, k, n))
        finish_item(it);
        n_sent++;
    endtask

    // Job com todos os campos aleatorios (constraints do item)
    task send_rand_job();
        mm_job_item it = mm_job_item::type_id::create("job");
        start_item(it);
        it.t = cfg.array_size;
        if (!it.randomize())
            `uvm_fatal("RAND", "randomize do job aleatorio falhou")
        finish_item(it);
        n_sent++;
    endtask
endclass

// ---------------------------------------------------------------------------
// Casos do golden model (README 8) e o 16x16x16. send_job(M, N, K, ...)
// ---------------------------------------------------------------------------
class mm_case_seq extends mm_base_seq;
    `uvm_object_utils(mm_case_seq)
    function new(string name = "mm_case_seq"); super.new(name); endfunction

    task body();
        send_job( 2,  2,  2, F_IRQ, RANDOM);     // caso 1
        send_job( 4,  4,  4, F_IRQ, RANDOM);     // caso 2
        send_job( 6,  7,  5, F_IRQ, RANDOM);     // caso 3: 6x5x7
        send_job( 8,  8,  8, F_IRQ, EXTREMES);   // caso 4
        send_job( 1,  1,  1, F_IRQ, RANDOM);     // caso 5
        send_job( 3,  3, 64, F_IRQ, RANDOM);     // caso 6: 3x64x3
        send_job(16, 16, 16, F_IRQ, RANDOM);
    endtask
endclass

// ---------------------------------------------------------------------------
// Dimensoes de borda: cada dimensao em {1, T-1, T, T+1, 2T, 2T+1} com as outras
// em T+1; mais 1x64x1, 64x1x64 e 64x64x64 (MxKxN)
// ---------------------------------------------------------------------------
class mm_edge_dims_seq extends mm_base_seq;
    `uvm_object_utils(mm_edge_dims_seq)
    function new(string name = "mm_edge_dims_seq"); super.new(name); endfunction

    task body();
        int unsigned t = cfg.array_size;
        int unsigned v[6];
        v = '{1, (t > 1) ? t - 1 : 1, t, t + 1, 2 * t, 2 * t + 1};
        foreach (v[i]) send_job(v[i], t + 1, t + 1, F_IRQ, RANDOM);   // M
        foreach (v[i]) send_job(t + 1, v[i], t + 1, F_IRQ, RANDOM);   // N
        foreach (v[i]) send_job(t + 1, t + 1, v[i], F_IRQ, RANDOM);   // K
        send_job( 1,  1, 64, F_IRQ, RANDOM);     // 1x64x1
        send_job(64, 64,  1, F_IRQ, RANDOM);     // 64x1x64
        send_job(64, 64, 64, F_IRQ, RANDOM);     // 64x64x64
    endtask
endclass

// ---------------------------------------------------------------------------
// Valores: 8x8x8 e 6x5x7 em cada modo de dados; EXTREMES com K = 64
// ---------------------------------------------------------------------------
class mm_data_seq extends mm_base_seq;
    `uvm_object_utils(mm_data_seq)
    function new(string name = "mm_data_seq"); super.new(name); endfunction

    task body();
        mm_data_mode_e mode;
        mode = mode.first();
        do begin
            send_job(8, 8, 8, F_IRQ, mode);
            send_job(6, 7, 5, F_IRQ, mode);
            mode = mode.next();
        end while (mode != mode.first());
        send_job(8, 8, 64, F_IRQ, EXTREMES);     // maior |C|: 64 * 128 * 128
        send_job(4, 4, 64, F_IRQ, NEGATIVE);     // so negativos com muitos blocos de K
    endtask
endclass

// ---------------------------------------------------------------------------
// Cruzamento das categorias de dimensao (cg_dims.x_m_k e x_n_k): para cada par
// (categoria de M, categoria de K), um job com N na mesma categoria de M.
// Categorias: 1, T-1, T, 2T, T+1 e > 32 (40)
// ---------------------------------------------------------------------------
class mm_dim_cross_seq extends mm_base_seq;
    `uvm_object_utils(mm_dim_cross_seq)
    function new(string name = "mm_dim_cross_seq"); super.new(name); endfunction

    task body();
        int unsigned t = cfg.array_size;
        int unsigned v[6];
        v = '{1, (t > 1) ? t - 1 : 1, t, 2 * t, t + 1, 40};
        foreach (v[i])
            foreach (v[j])
                send_job(v[i], v[i], v[j], F_IRQ, RANDOM);   // M = N = v[i], K = v[j]
    endtask
endclass

// ---------------------------------------------------------------------------
// Modos de espera do firmware com o mesmo job (6x5x7)
// ---------------------------------------------------------------------------
class mm_wait_mode_seq extends mm_base_seq;
    `uvm_object_utils(mm_wait_mode_seq)
    function new(string name = "mm_wait_mode_seq"); super.new(name); endfunction

    task body();
        send_job(6, 7, 5, F_IRQ,             RANDOM);   // wfi
        send_job(6, 7, 5, 32'h0,             RANDOM);   // polling
        send_job(6, 7, 5, F_IRQ | F_CONTEND, RANDOM);   // wfi + disputa da DMEM
        send_job(6, 7, 5, F_CONTEND,         RANDOM);   // disputa da DMEM
    endtask
endclass

// ---------------------------------------------------------------------------
// Aleatorio: num_jobs jobs (+NUM_JOBS, padrao 20)
// ---------------------------------------------------------------------------
class mm_rand_seq extends mm_base_seq;
    `uvm_object_utils(mm_rand_seq)
    int unsigned num_jobs = 20;
    function new(string name = "mm_rand_seq"); super.new(name); endfunction

    task body();
        repeat (num_jobs) send_rand_job();
    endtask
endclass

// ---------------------------------------------------------------------------
// Controle: MB_EXIT, o firmware confirma e para
// ---------------------------------------------------------------------------
class mm_exit_seq extends mm_base_seq;
    `uvm_object_utils(mm_exit_seq)
    function new(string name = "mm_exit_seq"); super.new(name); endfunction

    task body();
        mm_job_item it = mm_job_item::type_id::create("exit");
        start_item(it);
        it.kind = EXIT;
        finish_item(it);
    endtask
endclass
