// Cobertura funcional (plano, secao 12). Amostra so o item do monitor; itens
// com timeout ficam de fora. T = cfg.array_size (tsize).
typedef enum {D_ONE, D_LT_T, D_EQ_T, D_MULT_T, D_NON_MULT, D_BIG, D_NONE} mm_dim_cat_e;
typedef enum {K_ZEROS, K_BOTH_EXT, K_HAS_MIN, K_HAS_MAX, K_MIXED_SIGN, K_POS_ONLY, K_NEG_ONLY} mm_data_kind_e;
typedef enum {S_ALL_ZERO, S_NEG, S_POS, S_MIXED} mm_c_sign_e;
typedef enum {W_IRQ, W_POLLING, W_IRQ_CONTEND, W_CONTEND, W_OTHER} mm_wait_mode_e;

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
    bit             irq_seen;
    int unsigned    n_samples = 0;

    // ------------------------------------------------------------ cg_dims
    covergroup cg_dims (int unsigned tt);
        option.per_instance = 1;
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
        cp_rem_m : coverpoint rem_m { bins rem[] = {[0:tt-1]}; }
        cp_rem_n : coverpoint rem_n { bins rem[] = {[0:tt-1]}; }
        cp_rem_k : coverpoint rem_k { bins rem[] = {[0:tt-1]}; }
        cp_tiles : coverpoint tiles {
            bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]};
        }
        cp_kblocks : coverpoint kblocks {
            bins one = {1}; bins few = {[2:3]}; bins many = {[4:$]};
        }
        x_m_k           : cross cp_m, cp_k;
        x_n_k           : cross cp_n, cp_k;
        x_tiles_kblocks : cross cp_tiles, cp_kblocks;
    endgroup

    // ------------------------------------------------------------ cg_data
    covergroup cg_data;
        option.per_instance = 1;
        cp_data_kind : coverpoint data_kind {
            bins zeros = {K_ZEROS}; bins both_ext = {K_BOTH_EXT}; bins has_min = {K_HAS_MIN};
            bins has_max = {K_HAS_MAX}; bins mixed_sign = {K_MIXED_SIGN};
            bins pos_only = {K_POS_ONLY}; bins neg_only = {K_NEG_ONLY};
        }
        cp_c_mag : coverpoint c_mag {
            bins le_8b = {[0:255]}; bins le_16b = {[256:65535]}; bins gt_16b = {[65536:$]};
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
    covergroup cg_mode;
        option.per_instance = 1;
        cp_flags : coverpoint wmode {
            bins irq = {W_IRQ}; bins polling = {W_POLLING};
            bins irq_contend = {W_IRQ_CONTEND}; bins contend = {W_CONTEND};
            ignore_bins outro = {W_OTHER};
        }
        cp_irq_seen : coverpoint irq_seen { bins nao = {0}; bins sim = {1}; }
        cp_tiles : coverpoint tiles {
            bins one = {1}; bins few = {[2:4]}; bins many = {[5:$]};
        }
        x_flags_tiles : cross cp_flags, cp_tiles;
        // sem F_IRQ o firmware nao liga IRQ_EN: irq_seen = 1 e impossivel; com
        // F_IRQ o irq sempre sobe
        x_flags_irq : cross cp_flags, cp_irq_seen {
            ignore_bins sem_irq_en = binsof(cp_flags) intersect {W_POLLING, W_CONTEND} &&
                                     binsof(cp_irq_seen) intersect {1};
            ignore_bins com_irq_en = binsof(cp_flags) intersect {W_IRQ, W_IRQ_CONTEND} &&
                                     binsof(cp_irq_seen) intersect {0};
        }
    endgroup

    function new(string name, uvm_component parent);
        super.new(name, parent);
        if (!uvm_config_db #(mm_agent_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_coverage sem mm_agent_cfg no config_db")
        tsize = cfg.array_size;
        cg_dims = new(tsize);
        cg_data = new();
        cg_mode = new();
    endfunction

    function mm_dim_cat_e dim_cat(int unsigned x);
        if (x == 1)        return D_ONE;
        if (x > 32)        return D_BIG;
        if (x < tsize)     return D_LT_T;
        if (x == tsize)    return D_EQ_T;
        if (x % tsize == 0) return D_MULT_T;
        return D_NON_MULT;
    endfunction

    function void write(mm_obs_item t);
        bit has_min = 0, has_max = 0, has_pos = 0, has_neg = 0, c_pos = 0, c_neg = 0;
        if (t.timeout) return;

        cat_m = dim_cat(t.m);
        cat_n = dim_cat(t.n);
        cat_k = dim_cat(t.k);
        rem_m = t.m % tsize;
        rem_n = t.n % tsize;
        rem_k = t.k % tsize;
        tiles   = ((t.m + tsize - 1) / tsize) * ((t.n + tsize - 1) / tsize);
        kblocks = (t.k + tsize - 1) / tsize;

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

        case (t.flags & (F_IRQ | F_CONTEND))
            F_IRQ:              wmode = W_IRQ;
            32'h0:              wmode = W_POLLING;
            (F_IRQ | F_CONTEND): wmode = W_IRQ_CONTEND;
            F_CONTEND:          wmode = W_CONTEND;
            default:            wmode = W_OTHER;
        endcase
        irq_seen = t.irq_seen;

        cg_dims.sample();
        cg_data.sample();
        cg_mode.sample();
        n_samples++;
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("COV", $sformatf("cobertura (%0d jobs amostrados): cg_dims=%0.2f%% cg_data=%0.2f%% cg_mode=%0.2f%%",
                                   n_samples, cg_dims.get_inst_coverage(), cg_data.get_inst_coverage(),
                                   cg_mode.get_inst_coverage()), UVM_NONE)
    endfunction

endclass
