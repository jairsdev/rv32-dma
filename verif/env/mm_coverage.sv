// Cobertura funcional (plano, secao 12). Amostra so o item do monitor (tudo
// observado no DUT); itens com timeout ficam de fora e jobs interrompidos por
// reset nunca sao publicados. T = cfg.array_size (tsize).
//
// Quem e amostrado em cada grupo:
//   cg_dims, cg_data, cg_addr           so jobs com desfecho OK (dimensoes,
//                                       dados e enderecos validos)
//   cg_mode                             todos menos os abortados (o wfi com
//                                       MB_WAIT_COUNT = 0 so ocorre em job com erro)
//   cg_outcome, cg_seq, cg_bus          todos os jobs publicados
typedef enum {D_ONE, D_LT_T, D_EQ_T, D_MULT_T, D_NON_MULT, D_BIG, D_NONE} mm_dim_cat_e;
typedef enum {K_ZEROS, K_BOTH_EXT, K_HAS_MIN, K_HAS_MAX, K_MIXED_SIGN, K_POS_ONLY, K_NEG_ONLY} mm_data_kind_e;
typedef enum {S_ALL_ZERO, S_NEG, S_POS, S_MIXED} mm_c_sign_e;
typedef enum {W_IRQ, W_POLLING, W_IRQ_CONTEND, W_CONTEND, W_OTHER} mm_wait_mode_e;
typedef enum {P_LOW, P_MID, P_HIGH} mm_pos_e;
typedef enum {PREV_OK, PREV_ERR, PREV_ABORT, PREV_RESET} mm_prev_e;
typedef enum {TR_DOWN, TR_SAME, TR_UP} mm_tiles_tr_e;

class mm_coverage extends uvm_subscriber #(mm_obs_item);
    `uvm_component_utils(mm_coverage)

    mm_agent_cfg    cfg;
    int unsigned    tsize;          // T

    // valores amostrados
    mm_dim_cat_e    cat_m, cat_n, cat_k;
    int unsigned    rem_m, rem_n, rem_k, tiles, kblocks;
    mm_data_kind_e  data_kind;
    longint         c_mag;
    mm_c_sign_e     c_sign;
    mm_wait_mode_e  wmode;
    int unsigned    wait_count;
    mm_pos_e        pos_a, pos_b, pos_c;
    bit             adj_ab, adj_bc, adj_ca, x4k_a, x4k_b, x4k_c, c_at_end;
    mm_inj_e        cause;          // defeito de configuracao visto na caixa
    mm_outcome_e    outcome;        // desfecho observado (STATUS)
    bit             irq_flag, sr_flag, busy_flag, stall_on;
    int unsigned    sr_delay;
    mm_prev_e       prev;
    mm_tiles_tr_e   tiles_tr;
    bit             have_prev = 0, prev_ok_valid = 0;
    mm_outcome_e    prev_outcome;
    int unsigned    prev_tiles;
    int unsigned    contention;
    int unsigned    n_samples = 0, n_ok_samples = 0;

    // ------------------------------------------------------------ cg_dims
    covergroup cg_dims (int unsigned tt);
        option.per_instance = 1;
        option.name = "cg_dims";
        cp_m : coverpoint cat_m {
            bins one = {D_ONE}; bins lt_t = {D_LT_T}; bins eq_t = {D_EQ_T};
            bins mult_t = {D_MULT_T}; bins non_mult = {D_NON_MULT}; bins big = {D_BIG};
            // com T = 2 nao existe dimensao entre 2 e T-1
            ignore_bins lt_t_vazio = {(tt == 2) ? D_LT_T : D_NONE};
            ignore_bins nenhum = {D_NONE};
        }
        cp_n : coverpoint cat_n {
            bins one = {D_ONE}; bins lt_t = {D_LT_T}; bins eq_t = {D_EQ_T};
            bins mult_t = {D_MULT_T}; bins non_mult = {D_NON_MULT}; bins big = {D_BIG};
            ignore_bins lt_t_vazio = {(tt == 2) ? D_LT_T : D_NONE};
            ignore_bins nenhum = {D_NONE};
        }
        cp_k : coverpoint cat_k {
            bins one = {D_ONE}; bins lt_t = {D_LT_T}; bins eq_t = {D_EQ_T};
            bins mult_t = {D_MULT_T}; bins non_mult = {D_NON_MULT}; bins big = {D_BIG};
            ignore_bins lt_t_vazio = {(tt == 2) ? D_LT_T : D_NONE};
            ignore_bins nenhum = {D_NONE};
        }
        // LIM-20: cada resto visto pelo menos 2 vezes
        cp_rem_m : coverpoint rem_m { option.at_least = 2; bins rem[] = {[0:tt-1]}; }
        cp_rem_n : coverpoint rem_n { option.at_least = 2; bins rem[] = {[0:tt-1]}; }
        cp_rem_k : coverpoint rem_k { option.at_least = 2; bins rem[] = {[0:tt-1]}; }
        cp_tiles : coverpoint tiles {
            bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]};
        }
        cp_kblocks : coverpoint kblocks {
            bins one = {1}; bins few = {[2:3]}; bins many = {[4:$]};
        }
        // LIM-20: o maior numero de tiles e de blocos de K (M = N = 64, K = 64)
        cp_tiles_max   : coverpoint tiles   { bins max = {((64 + tt - 1) / tt) * ((64 + tt - 1) / tt)}; }
        cp_kblocks_max : coverpoint kblocks { bins max = {(64 + tt - 1) / tt}; }
        // LIM-20: combinacoes de borda (resto zero ou nao em M, N e K)
        cp_m_exact : coverpoint (rem_m == 0) { bins nao = {0}; bins sim = {1}; }
        cp_n_exact : coverpoint (rem_n == 0) { bins nao = {0}; bins sim = {1}; }
        cp_k_exact : coverpoint (rem_k == 0) { bins nao = {0}; bins sim = {1}; }
        x_m_k           : cross cp_m, cp_k;
        x_n_k           : cross cp_n, cp_k;
        x_m_n           : cross cp_m, cp_n;           // LIM-21
        x_tiles_kblocks : cross cp_tiles, cp_kblocks;
        x_rem_edge      : cross cp_m_exact, cp_n_exact, cp_k_exact;
    endgroup

    // ------------------------------------------------------------ cg_data
    covergroup cg_data;
        option.per_instance = 1;
        option.name = "cg_data";
        cp_data_kind : coverpoint data_kind {
            bins zeros = {K_ZEROS}; bins both_ext = {K_BOTH_EXT}; bins has_min = {K_HAS_MIN};
            bins has_max = {K_HAS_MAX}; bins mixed_sign = {K_MIXED_SIGN};
            bins pos_only = {K_POS_ONLY}; bins neg_only = {K_NEG_ONLY};
        }
        cp_c_mag : coverpoint c_mag {
            bins le_8b = {[0:255]}; bins le_16b = {[256:65535]}; bins gt_16b = {[65536:$]};
            bins max = {1048576};                     // LIM-23: 64 * 128 * 128 = 2^20
        }
        cp_c_sign : coverpoint c_sign {
            bins all_zero = {S_ALL_ZERO}; bins neg = {S_NEG}; bins pos = {S_POS}; bins mixed = {S_MIXED};
        }
        cp_kblocks : coverpoint kblocks {
            bins one = {1}; bins few = {[2:3]}; bins many = {[4:$]};
        }
        x_kind_kblocks : cross cp_data_kind, cp_kblocks;
    endgroup

    // ------------------------------------------------------------ cg_mode
    // LIM-22: o irq visto e uma consequencia das flags (o scoreboard confere em
    // todo job), entao nao e cobertura; no lugar entra o numero de wfi
    // executados (MB_WAIT_COUNT no modo wfi), observavel e independente das flags.
    covergroup cg_mode;
        option.per_instance = 1;
        option.name = "cg_mode";
        cp_flags : coverpoint wmode {
            bins irq = {W_IRQ}; bins polling = {W_POLLING};
            bins irq_contend = {W_IRQ_CONTEND}; bins contend = {W_CONTEND};
            ignore_bins outro = {W_OTHER};
        }
        cp_tiles : coverpoint tiles {
            bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]};
        }
        // Dois ou mais wfi num job sao impossiveis (U28, decisao da equipe em
        // 14/12/2026): o irq so sobe no DONE/ERROR e o firmware so executa o wfi
        // depois de ler o STATUS sem DONE; com o irq em 1 o wfi nao para. Logo ha
        // no maximo um wfi por job (0 quando o DONE vem antes do primeiro).
        cp_wfi_count : coverpoint wait_count iff (wmode == W_IRQ) {
            bins zero = {0}; bins one = {1};
            ignore_bins many_impossivel = {[2:$]};
        }
        x_flags_tiles : cross cp_flags, cp_tiles;
    endgroup

    // ------------------------------------------------------------ cg_addr (LIM-12, CEN-10)
    covergroup cg_addr;
        option.per_instance = 1;
        option.name = "cg_addr";
        cp_pos_a : coverpoint pos_a;
        cp_pos_b : coverpoint pos_b;
        cp_pos_c : coverpoint pos_c;
        cp_adj_ab : coverpoint adj_ab { bins sim = {1}; }
        cp_adj_bc : coverpoint adj_bc { bins sim = {1}; }
        cp_adj_ca : coverpoint adj_ca { bins sim = {1}; }
        cp_x4k_a  : coverpoint x4k_a  { bins sim = {1}; }
        cp_x4k_b  : coverpoint x4k_b  { bins sim = {1}; }
        cp_x4k_c  : coverpoint x4k_c  { bins sim = {1}; }
        cp_c_at_end : coverpoint c_at_end { bins sim = {1}; }
    endgroup

    // ------------------------------------------------------------ cg_outcome (CEN-01..04, 06..08)
    covergroup cg_outcome;
        option.per_instance = 1;
        option.name = "cg_outcome";
        cp_cause   : coverpoint cause;            // cada defeito de configuracao (e nenhum)
        cp_outcome : coverpoint outcome;          // OK, ERR_DIM, ERR_ALIGN, ERR_READ, ERR_WRITE, ABORT
        cp_irq     : coverpoint irq_flag { bins polling = {0}; bins wfi = {1}; }
        x_outcome_wait : cross cp_outcome, cp_irq;
        // F_SOFT_RESET: abortado ou DONE antes, por faixa de MB_SR_DELAY
        cp_sr_result : coverpoint outcome iff (sr_flag) {
            bins abort = {OC_ABORT}; bins done = {OC_OK};
        }
        cp_sr_delay : coverpoint sr_delay iff (sr_flag) {
            bins zero = {0}; bins curto = {[1:50]}; bins medio = {[51:500]}; bins longo = {[501:$]};
        }
        x_sr : cross cp_sr_result, cp_sr_delay;
        // F_BUSY_WR em cada modo de espera
        cp_busy_wait : coverpoint wmode iff (busy_flag) {
            bins irq = {W_IRQ}; bins polling = {W_POLLING};
            bins irq_contend = {W_IRQ_CONTEND}; bins contend = {W_CONTEND};
            ignore_bins outro = {W_OTHER};
        }
    endgroup

    // ------------------------------------------------------------ cg_seq (estado residual, U4)
    covergroup cg_seq;
        option.per_instance = 1;
        option.name = "cg_seq";
        // job OK depois de cada tipo de job anterior (ou de um reset)
        cp_ok_after : coverpoint prev iff (have_prev && outcome == OC_OK);
        // dois jobs OK seguidos: menos tiles, mesmos tiles, mais tiles
        cp_tiles_tr : coverpoint tiles_tr iff (prev_ok_valid && outcome == OC_OK) {
            bins down = {TR_DOWN}; bins up = {TR_UP};
        }
    endgroup

    // ------------------------------------------------------------ cg_bus (LIM-05, CEN-12)
    covergroup cg_bus;
        option.per_instance = 1;
        option.name = "cg_bus";
        cp_stall : coverpoint stall_on { bins off = {0}; bins on = {1}; }
        cp_wait  : coverpoint wmode {
            bins irq = {W_IRQ}; bins polling = {W_POLLING};
            bins irq_contend = {W_IRQ_CONTEND}; bins contend = {W_CONTEND};
            ignore_bins outro = {W_OTHER};
        }
        x_stall_wait : cross cp_stall, cp_wait;
        // ciclos com CPU e DMA pedindo a DMEM ao mesmo tempo, durante o job
        cp_contention : coverpoint contention {
            bins zero = {0}; bins some = {[1:15]}; bins many = {[16:$]};
        }
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        if (!uvm_config_db #(mm_agent_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_coverage sem mm_agent_cfg no config_db")
        tsize = cfg.array_size;
        cg_dims    = new(tsize);
        cg_data    = new();
        cg_mode    = new();
        cg_addr    = new();
        cg_outcome = new();
        cg_seq     = new();
        cg_bus     = new();
    endfunction

    function mm_dim_cat_e dim_cat(int unsigned x);
        if (x == 1)        return D_ONE;
        if (x > 32)        return D_BIG;
        if (x < tsize)     return D_LT_T;
        if (x == tsize)    return D_EQ_T;
        if (x % tsize == 0) return D_MULT_T;
        return D_NON_MULT;
    endfunction

    static function mm_pos_e pos_of(bit [31:0] addr);
        bit [31:0] off = addr - DMEM_BASE_A;
        if (off < 32'h5555) return P_LOW;
        if (off < 32'hAAAA) return P_MID;
        return P_HIGH;
    endfunction

    static function bit cross4k(bit [31:0] base, longint unsigned bytes);
        if (bytes == 0) return 0;
        return (base >> 12) != ((longint'(base) + bytes - 1) >> 12);
    endfunction

    // Defeito de configuracao visto na caixa, na prioridade do dma_ctrl
    // (mesma regra do mm_ref_model::classify, separando a causa)
    static function mm_inj_e cause_of(mm_obs_item t);
        bit dim0 = (t.m == 0 || t.n == 0 || t.k == 0);
        bit mis  = (t.addr_a[1:0] != 0 || t.addr_b[1:0] != 0 || t.addr_c[1:0] != 0);
        bit a_bad, b_bad, c_bad;
        if (dim0 && mis) return INJ_DIM0_MISAL;
        if (t.m == 0) return INJ_DIM0_M;
        if (t.n == 0) return INJ_DIM0_N;
        if (t.k == 0) return INJ_DIM0_K;
        if (t.addr_a[1:0] != 0) return INJ_MISAL_A;
        if (t.addr_b[1:0] != 0) return INJ_MISAL_B;
        if (t.addr_c[1:0] != 0) return INJ_MISAL_C;
        a_bad = !mm_region_in_dmem(t.addr_a, mm_ref_model::mat_bytes(t.m, t.k));
        b_bad = !mm_region_in_dmem(t.addr_b, mm_ref_model::mat_bytes(t.k, t.n));
        c_bad = !mm_region_in_dmem(t.addr_c, longint'(t.m) * t.n * 4);
        if ((a_bad || b_bad) && c_bad) return INJ_READ_WRITE;
        if (a_bad) begin
            if (mm_in_dmem(t.addr_a)) return INJ_SLV_A_PARTIAL;
            return (t.addr_a[31:28] == 4'h1) ? INJ_SLV_A : INJ_DEC_A;
        end
        if (b_bad) return (t.addr_b[31:28] == 4'h1) ? INJ_SLV_B : INJ_DEC_B;
        if (c_bad) return (t.addr_c[31:28] == 4'h1) ? INJ_SLV_C : INJ_DEC_C;
        return INJ_NONE;
    endfunction

    function void write(mm_obs_item t);
        bit has_min = 0, has_max = 0, has_pos = 0, has_neg = 0, c_pos = 0, c_neg = 0;
        longint unsigned asz, bsz, csz;
        if (t.timeout) return;

        outcome   = t.obs_outcome();
        cause     = cause_of(t);
        irq_flag  = (t.flags & F_IRQ) != 0;
        sr_flag   = (t.flags & F_SOFT_RESET) != 0;
        busy_flag = (t.flags & F_BUSY_WR) != 0;
        sr_delay  = t.sr_delay;
        stall_on  = t.stall_on;
        contention = t.contention;
        wait_count = t.wait_count;
        if (sr_flag) wmode = W_OTHER;
        else case (t.flags & (F_IRQ | F_CONTEND))
            F_IRQ:               wmode = W_IRQ;
            32'h0:               wmode = W_POLLING;
            (F_IRQ | F_CONTEND): wmode = W_IRQ_CONTEND;
            F_CONTEND:           wmode = W_CONTEND;
            default:             wmode = W_OTHER;
        endcase

        rem_m = (tsize != 0) ? t.m % tsize : 0;
        rem_n = (tsize != 0) ? t.n % tsize : 0;
        rem_k = (tsize != 0) ? t.k % tsize : 0;
        tiles   = ((t.m + tsize - 1) / tsize) * ((t.n + tsize - 1) / tsize);
        kblocks = (t.k + tsize - 1) / tsize;

        // estado residual (cg_seq): o que veio antes deste job
        if (have_prev) begin
            if (t.after_reset)                 prev = PREV_RESET;
            else if (prev_outcome == OC_OK)    prev = PREV_OK;
            else if (prev_outcome == OC_ABORT) prev = PREV_ABORT;
            else                               prev = PREV_ERR;
        end
        if (prev_ok_valid)
            tiles_tr = (tiles < prev_tiles) ? TR_DOWN : (tiles > prev_tiles) ? TR_UP : TR_SAME;

        cg_outcome.sample();
        cg_seq.sample();
        cg_bus.sample();
        if (outcome != OC_ABORT) cg_mode.sample();

        if (outcome == OC_OK) begin
            cat_m = dim_cat(t.m);
            cat_n = dim_cat(t.n);
            cat_k = dim_cat(t.k);

            foreach (t.a[i, j]) begin
                if (t.a[i][j] == -128) has_min = 1;
                if (t.a[i][j] == 127)  has_max = 1;
                if (t.a[i][j] > 0)     has_pos = 1;
                if (t.a[i][j] < 0)     has_neg = 1;
            end
            foreach (t.b[i, j]) begin
                if (t.b[i][j] == -128) has_min = 1;
                if (t.b[i][j] == 127)  has_max = 1;
                if (t.b[i][j] > 0)     has_pos = 1;
                if (t.b[i][j] < 0)     has_neg = 1;
            end
            if (!has_pos && !has_neg)       data_kind = K_ZEROS;
            else if (has_min && has_max)    data_kind = K_BOTH_EXT;
            else if (has_min)               data_kind = K_HAS_MIN;
            else if (has_max)               data_kind = K_HAS_MAX;
            else if (has_pos && has_neg)    data_kind = K_MIXED_SIGN;
            else if (has_pos)               data_kind = K_POS_ONLY;
            else                            data_kind = K_NEG_ONLY;

            c_mag = 0;
            foreach (t.c[i, j]) begin
                longint v = t.c[i][j];
                if (v < 0) begin v = -v; c_neg = 1; end
                else if (v > 0) c_pos = 1;
                if (v > c_mag) c_mag = v;
            end
            if (!c_pos && !c_neg)   c_sign = S_ALL_ZERO;
            else if (c_pos && c_neg) c_sign = S_MIXED;
            else if (c_neg)         c_sign = S_NEG;
            else                    c_sign = S_POS;

            // enderecos (regioes do driver: A e B com linhas de stride, C + guarda)
            asz = longint'(t.m) * mm_stride8(t.k);
            bsz = longint'(t.k) * mm_stride8(t.n);
            csz = longint'(t.m) * t.n * 4 + 4;
            pos_a = pos_of(t.addr_a);
            pos_b = pos_of(t.addr_b);
            pos_c = pos_of(t.addr_c);
            adj_ab = (t.addr_a + asz == t.addr_b) || (t.addr_b + bsz == t.addr_a);
            adj_bc = (t.addr_b + bsz == t.addr_c) || (t.addr_c + csz == t.addr_b);
            adj_ca = (t.addr_c + csz == t.addr_a) || (t.addr_a + asz == t.addr_c);
            x4k_a  = cross4k(t.addr_a, asz);
            x4k_b  = cross4k(t.addr_b, bsz);
            x4k_c  = cross4k(t.addr_c, csz - 4);
            c_at_end = (longint'(t.addr_c) + csz == longint'(DMEM_END_A));

            cg_dims.sample();
            cg_data.sample();
            cg_addr.sample();
            n_ok_samples++;
        end

        have_prev    = 1;
        prev_outcome = outcome;
        prev_ok_valid = (outcome == OC_OK);
        prev_tiles   = tiles;
        n_samples++;
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("COV", $sformatf({"cobertura (%0d jobs amostrados, %0d OK): cg_dims=%0.2f%% cg_data=%0.2f%% cg_mode=%0.2f%% ",
                                    "cg_addr=%0.2f%% cg_outcome=%0.2f%% cg_seq=%0.2f%% cg_bus=%0.2f%%"},
                                   n_samples, n_ok_samples, cg_dims.get_inst_coverage(), cg_data.get_inst_coverage(),
                                   cg_mode.get_inst_coverage(), cg_addr.get_inst_coverage(),
                                   cg_outcome.get_inst_coverage(), cg_seq.get_inst_coverage(),
                                   cg_bus.get_inst_coverage()), UVM_NONE)
    endfunction

endclass
