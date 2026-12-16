// Biblioteca de sequences (plano, secao 9)

// ---------------------------------------------------------------------------
// Base: cfg do agente e os send_* com start_item / randomize / finish_item
// ---------------------------------------------------------------------------
class mm_base_seq extends uvm_sequence #(mm_job_item);
    `uvm_object_utils(mm_base_seq)

    mm_agent_cfg         cfg;
    static int unsigned  n_sent = 0;     // jobs entregues ao driver (sem EXIT e RESET)

    function new(string name = "mm_base_seq");
        super.new(name);
    endfunction

    task pre_body();
        if (!uvm_config_db #(mm_agent_cfg)::get(m_sequencer, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "sequence sem mm_agent_cfg (rodar num sequencer do mm_agent)")
    endtask

    // Item novo com T do cfg. dirigido = 1: dimensoes livres ate 64 sem a
    // distribuicao do aleatorio. fixed_addr = 1: enderecos do mapa original.
    function mm_job_item new_item(bit dirigido, bit fixed_addr);
        mm_job_item it = mm_job_item::type_id::create("job");
        it.t = cfg.array_size;
        if (dirigido) begin
            it.c_dims_range.constraint_mode(0);
            it.c_dims_dist.constraint_mode(0);
            it.c_flags.constraint_mode(0);       // o teste dirigido escolhe as flags
        end
        it.c_addr_fixed.constraint_mode(fixed_addr);
        return it;
    endfunction

    task finish_job(mm_job_item it);
        finish_item(it);
        n_sent++;
    endtask

    // Job dirigido: dimensoes, flags e modo fixos, enderecos do mapa original
    task send_job(int unsigned m, int unsigned n, int unsigned k, bit [31:0] flags,
                  mm_data_mode_e mode);
        mm_job_item it = new_item(1, 1);
        start_item(it);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k;
                                   flags == local::flags; data_mode == local::mode; })
            `uvm_fatal("RAND", $sformatf("randomize falhou para %0dx%0dx%0d", m, k, n))
        finish_job(it);
    endtask

    // Job dirigido com enderecos aleatorios validos (LIM-12)
    task send_job_ra(int unsigned m, int unsigned n, int unsigned k, bit [31:0] flags,
                     mm_data_mode_e mode);
        mm_job_item it = new_item(1, 0);
        start_item(it);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k;
                                   flags == local::flags; data_mode == local::mode; })
            `uvm_fatal("RAND", $sformatf("randomize falhou para %0dx%0dx%0d", m, k, n))
        finish_job(it);
    endtask

    // Job dirigido com enderecos dados
    task send_job_at(int unsigned m, int unsigned n, int unsigned k, bit [31:0] flags,
                     bit [31:0] aa, bit [31:0] ab, bit [31:0] ac);
        mm_job_item it = new_item(1, 0);
        start_item(it);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k; flags == local::flags;
                                   data_mode == RANDOM; addr_a == aa; addr_b == ab; addr_c == ac; })
            `uvm_fatal("RAND", $sformatf("randomize falhou: %0dx%0dx%0d em A=%08h B=%08h C=%08h",
                                         m, k, n, aa, ab, ac))
        finish_job(it);
    endtask

    // Job com defeito na caixa (CEN-01 a CEN-04), enderecos aleatorios
    task send_err_job(mm_inj_e inj, int unsigned m, int unsigned n, int unsigned k, bit [31:0] flags);
        mm_job_item it = new_item(1, 0);
        start_item(it);
        it.c_inj_default.constraint_mode(0);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k;
                                   flags == local::flags; data_mode == RANDOM; inj == local::inj; })
            `uvm_fatal("RAND", $sformatf("randomize falhou para %s %0dx%0dx%0d", inj.name(), m, k, n))
        finish_job(it);
    endtask

    // F_SOFT_RESET com MB_SR_DELAY dado (CEN-07)
    task send_sr_job(int unsigned m, int unsigned n, int unsigned k, bit [31:0] flags,
                     int unsigned delay, mm_inj_e inj = INJ_NONE);
        mm_job_item it = new_item(1, 0);
        start_item(it);
        it.c_inj_default.constraint_mode(0);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k; data_mode == RANDOM;
                                   flags == (local::flags | F_SOFT_RESET); sr_delay == delay;
                                   inj == local::inj; })
            `uvm_fatal("RAND", $sformatf("randomize falhou para SOFT_RESET %0dx%0dx%0d", m, k, n))
        finish_job(it);
    endtask

    // Reset no meio do job (CEN-09)
    task send_reset_mid_job(int unsigned m, int unsigned n, int unsigned k, int unsigned delay,
                            int unsigned len);
        mm_job_item it = new_item(1, 0);
        start_item(it);
        it.c_reset_default.constraint_mode(0);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k; flags == F_IRQ;
                                   data_mode == RANDOM; reset_mid == 1; reset_delay == delay;
                                   reset_len == len; })
            `uvm_fatal("RAND", "randomize falhou para o reset no meio do job")
        finish_job(it);
    endtask

    // Reset entre jobs, com o sistema ocioso (nao conta como job)
    task send_idle_reset(int unsigned len);
        mm_job_item it = mm_job_item::type_id::create("reset");
        start_item(it);
        it.kind      = RESET;
        it.reset_len = len;
        finish_item(it);
    endtask

    // Job com todos os campos aleatorios (constraints do item), enderecos aleatorios
    task send_rand_job();
        mm_job_item it = new_item(0, 0);
        start_item(it);
        if (!it.randomize())
            `uvm_fatal("RAND", "randomize do job aleatorio falhou")
        finish_job(it);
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
// Valores: 8x8x8 e 6x5x7 em cada modo de dados; EXTREMES e MIN_ALL com K = 64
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
        send_job(8, 8, 64, F_IRQ, EXTREMES);     // maior |C| com sinais variados
        send_job(4, 4, 64, F_IRQ, NEGATIVE);     // so negativos com muitos blocos de K
        send_job(4, 4, 64, F_IRQ, MIN_ALL);      // |C| = 64 * 128 * 128 = 2^20, o maior possivel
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
// Cruzamento M x N (cg_dims.x_m_n, LIM-21): todos os pares de categoria de M e
// de N, com K percorrendo as categorias, enderecos aleatorios
// ---------------------------------------------------------------------------
class mm_dim_mn_seq extends mm_base_seq;
    `uvm_object_utils(mm_dim_mn_seq)
    function new(string name = "mm_dim_mn_seq"); super.new(name); endfunction

    task body();
        int unsigned t = cfg.array_size;
        int unsigned v[6];
        int unsigned kk = 0;
        v = '{1, (t > 1) ? t - 1 : 1, t, 2 * t, t + 1, 40};
        foreach (v[i])
            foreach (v[j]) begin
                send_job_ra(v[i], v[j], v[kk % 6], F_IRQ, RANDOM);   // M = v[i], N = v[j]
                kk++;
            end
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
// Enderecos (LIM-12, CEN-10): A logo depois da caixa, A|B|C contiguos, C
// terminando no fim da DMEM, regioes cruzando 4 KiB, ordem invertida e
// enderecos aleatorios
// ---------------------------------------------------------------------------
class mm_addr_seq extends mm_base_seq;
    `uvm_object_utils(mm_addr_seq)
    int unsigned num_rand = 20;
    function new(string name = "mm_addr_seq"); super.new(name); endfunction

    task body();
        bit [31:0] a0 = DATA_BASE_A;
        // 16x16x16 contiguo: A = 256 B, B = 256 B, C = 1 KiB + guarda
        send_job_at(16, 16, 16, F_IRQ, a0, a0 + 256, a0 + 512);
        // ordem invertida (C, B, A), contiguos
        send_job_at(16, 16, 16, 32'h0, a0 + 1024 + 4 + 256, a0 + 1024 + 4, a0);
        // A e C adjacentes (8x8x8: A = 64 B), B longe
        send_job_at(8, 8, 8, 32'h0, a0, a0 + 32'h2000, a0 + 64);
        // C terminando na ultima palavra antes da guarda, no fim da DMEM (8x8x8: C = 256 B)
        send_job_at(8, 8, 8, F_IRQ, a0, a0 + 64, DMEM_END_A - 256 - 4);
        // 64x64x64 com C no fim da DMEM: C = 16 KiB + guarda
        send_job_at(64, 64, 64, F_IRQ, a0, a0 + 4096, DMEM_END_A - 16384 - 4);
        // cada regiao cruzando uma fronteira de 4 KiB (32x32x32: A = B = 1 KiB, C = 4 KiB)
        send_job_at(32, 32, 32, F_IRQ, 32'h1000_1E00, 32'h1000_2E00, 32'h1000_3800);
        // B e C adjacentes no fim, A no meio
        send_job_at(20, 12, 9, F_IRQ | F_CONTEND, 32'h1000_7000, DMEM_END_A - 4 * 20 * 12 - 4 - 9 * 12,
                    DMEM_END_A - 4 * 20 * 12 - 4);
        repeat (num_rand) send_job_ra($urandom_range(64, 1), $urandom_range(64, 1), $urandom_range(64, 1),
                                      F_IRQ, RANDOM);
    endtask
endclass

// ---------------------------------------------------------------------------
// Erros (CEN-01 a CEN-04, CEN-06): cada defeito de configuracao em wfi e em
// polling, cada um seguido de um job valido
// ---------------------------------------------------------------------------
class mm_err_seq extends mm_base_seq;
    `uvm_object_utils(mm_err_seq)
    function new(string name = "mm_err_seq"); super.new(name); endfunction

    task body();
        int unsigned t = cfg.array_size;
        mm_inj_e inj;
        inj = inj.first();
        do begin
            if (inj != INJ_NONE) begin
                for (int w = 0; w < 2; w++) begin
                    bit [31:0] fl = (w == 0) ? F_IRQ : 32'h0;
                    send_err_job(inj, 2 * t + 1, t + 1, 2 * t, fl);
                    send_job_ra(t + 1, 2 * t, t, fl, RANDOM);         // job valido depois do erro
                end
            end
            inj = inj.next();
        end while (inj != inj.first());
        // erro de leitura com matriz grande (dreno com varios tiles em andamento)
        send_err_job(INJ_SLV_A_PARTIAL, 40, 33, 24, F_IRQ);
        send_job_ra(40, 33, 24, F_IRQ, RANDOM);
        send_err_job(INJ_DEC_C, 33, 40, 17, F_CONTEND);
        send_job_ra(33, 40, 17, F_IRQ | F_CONTEND, RANDOM);
    endtask
endclass

// ---------------------------------------------------------------------------
// SOFT_RESET (CEN-07): MB_SR_DELAY de 0 (aborta logo) ate depois do fim do
// job, com e sem F_IRQ, cada um seguido de um job valido
// ---------------------------------------------------------------------------
class mm_soft_reset_seq extends mm_base_seq;
    `uvm_object_utils(mm_soft_reset_seq)
    function new(string name = "mm_soft_reset_seq"); super.new(name); endfunction

    task body();
        int unsigned d[6] = '{0, 3, 40, 200, 800, 4000};
        // job 1x1x1 leva ~52 ciclos de DMA: termina antes mesmo do SOFT_RESET com atraso 0
        // (o firmware ainda le MB_SR_DELAY pelo AXI depois do START) -> x_sr done,zero/curto
        // (em T = 8 o 1x1x1 leva 83 ciclos e o atraso 0 ainda aborta: medido, plano 12.7);
        // 200 -> x_sr done,medio
        int unsigned dc[5] = '{0, 5, 20, 50, 200};
        foreach (d[i]) begin
            send_sr_job(16, 16, 16, F_IRQ, d[i]);
            send_job_ra(16, 16, 16, F_IRQ, RANDOM);
            send_sr_job(24, 9, 31, 32'h0, d[i]);
            send_job_ra(9, 24, 31, 32'h0, RANDOM);
        end
        // job pequeno: o SOFT_RESET chega depois do DONE e nao tem efeito
        send_sr_job(1, 1, 1, F_IRQ, 4000);
        send_job_ra(2, 2, 2, F_IRQ, RANDOM);
        // job minimo com atraso zero e curto: DONE antes do SOFT_RESET
        foreach (dc[i]) send_sr_job(1, 1, 1, 32'h0, dc[i]);
        send_job_ra(2, 2, 2, F_IRQ, RANDOM);
        // atraso longo num job longo em qualquer T (com T = 8 o 16x16x16 acaba antes
        // de 800 voltas) -> x_sr abort,longo
        send_sr_job(64, 64, 64, F_IRQ, 800);
        send_job_ra(5, 6, 7, F_IRQ, RANDOM);
        // SOFT_RESET num job com erro de leitura (o erro ou o aborto, o que vier antes)
        send_sr_job(16, 16, 16, F_IRQ, 20, INJ_SLV_B);
        send_job_ra(16, 16, 16, F_IRQ, RANDOM);
        // F_BUSY_WR junto com F_SOFT_RESET
        send_sr_job(16, 16, 16, F_BUSY_WR, 100);
        send_job_ra(16, 16, 16, F_IRQ, RANDOM);
    endtask
endclass

// ---------------------------------------------------------------------------
// Escritas com BUSY = 1 (CEN-08): ADDR_A, DIM_M e START reescritos com o DMA
// ocupado tem de ser ignorados, em cada modo de espera
// ---------------------------------------------------------------------------
class mm_busy_wr_seq extends mm_base_seq;
    `uvm_object_utils(mm_busy_wr_seq)
    function new(string name = "mm_busy_wr_seq"); super.new(name); endfunction

    task body();
        int unsigned t = cfg.array_size;
        int unsigned tb = (t < 4) ? 4 : t;      // job minimo do F_BUSY_WR (c_busy_wr)
        bit [31:0] fl[4] = '{F_IRQ, 32'h0, F_IRQ | F_CONTEND, F_CONTEND};
        foreach (fl[i]) begin
            send_job_ra(tb, tb, tb, fl[i] | F_BUSY_WR, RANDOM);
            send_job_ra(2 * tb + 1, tb + 1, 40, fl[i] | F_BUSY_WR, RANDOM);
            send_job_ra(t + 1, 2 * t + 1, t, fl[i], RANDOM);          // job normal depois
        end
    endtask
endclass

// ---------------------------------------------------------------------------
// Reset (CEN-09, LIM-15): reset no meio de jobs grandes em varios pontos e
// reset com o sistema ocioso, sempre seguido de um job que tem de passar
// ---------------------------------------------------------------------------
class mm_reset_seq extends mm_base_seq;
    `uvm_object_utils(mm_reset_seq)
    function new(string name = "mm_reset_seq"); super.new(name); endfunction

    task body();
        int unsigned d[5] = '{20, 150, 1500, 6000, 15000};
        send_job_ra(6, 7, 5, F_IRQ, RANDOM);
        foreach (d[i]) begin
            send_reset_mid_job(32, 32, 32, d[i], 20 + 40 * i);
            send_job_ra(6 + i, 7, 5 + i, F_IRQ, RANDOM);
        end
        send_idle_reset(50);
        send_job_ra(16, 16, 16, 32'h0, RANDOM);
        send_idle_reset(20);
        send_job_ra(16, 16, 16, F_IRQ | F_CONTEND, RANDOM);
    endtask
endclass

// ---------------------------------------------------------------------------
// Aleatorio: num_jobs jobs (+NUM_JOBS, padrao 20), enderecos aleatorios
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
// Aleatorio com todos os desfechos: jobs normais, defeitos na caixa,
// SOFT_RESET, escritas com BUSY e resets (no meio do job e ociosos)
// ---------------------------------------------------------------------------
class mm_rand_full_seq extends mm_base_seq;
    `uvm_object_utils(mm_rand_full_seq)
    int unsigned num_jobs = 20;
    function new(string name = "mm_rand_full_seq"); super.new(name); endfunction

    task body();
        repeat (num_jobs) begin
            int unsigned kind = $urandom_range(99);
            if (kind < 45) send_rand_job();
            else if (kind < 70) begin
                mm_job_item it = new_item(0, 0);
                start_item(it);
                it.c_inj_default.constraint_mode(0);
                if (!it.randomize() with { inj != INJ_NONE; })
                    `uvm_fatal("RAND", "randomize do job com erro falhou")
                finish_job(it);
            end else if (kind < 82) begin
                mm_job_item it = new_item(0, 0);
                start_item(it);
                it.c_flags.constraint_mode(0);
                if (!it.randomize() with { flags inside {F_SOFT_RESET, F_SOFT_RESET | F_IRQ}; })
                    `uvm_fatal("RAND", "randomize do job com SOFT_RESET falhou")
                finish_job(it);
            end else if (kind < 92) begin
                mm_job_item it = new_item(0, 0);
                start_item(it);
                it.c_flags.constraint_mode(0);
                if (!it.randomize() with { flags inside {F_BUSY_WR, F_BUSY_WR | F_IRQ, F_BUSY_WR | F_CONTEND}; })
                    `uvm_fatal("RAND", "randomize do job com BUSY_WR falhou")
                finish_job(it);
            end else if (kind < 97) begin
                mm_job_item it = new_item(0, 0);
                start_item(it);
                it.c_reset_default.constraint_mode(0);
                if (!it.randomize() with { reset_mid == 1; m >= 16; n >= 16; k >= 16; })
                    `uvm_fatal("RAND", "randomize do job com reset falhou")
                finish_job(it);
            end else
                send_idle_reset($urandom_range(100, 20));
        end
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
