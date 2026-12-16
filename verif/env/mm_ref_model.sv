// Reference model (plano, secoes 7.7 e 11). Recebe o item do monitor e publica
// o esperado, calculado so com a configuracao lida da caixa (M, N, K, ADDR_*,
// FLAGS) e com A e B lidas da DMEM; nunca com C nem com as saidas do DUT.
//
// 1. Desfecho (classify), na prioridade do dma_ctrl.v (CHECK e RUN):
//      dimensao 0                                   -> ERR_DIM   (1)
//      ADDR_A/B/C[1:0] != 0                         -> ERR_ALIGN (2)
//      alguma palavra de A ou de B fora da DMEM     -> ERR_READ  (3)
//      alguma palavra de C fora da DMEM             -> ERR_WRITE (4)
//      senao                                        -> OK
//    Fora da DMEM: prefixo 0x1 com addr[27:16] != 0 da SLVERR (axi_mem_ctrl) e
//    prefixo diferente de 0x1/0x4 da DECERR (xbar); 0x4 nunca e gerado (D2).
//    Com F_SOFT_RESET o aborto tambem e aceito (o instante e do DUT).
// 2. Esperado por desfecho (plano 11.2): STATUS, STATUS_W1C, C, CYC_COMPUTE.
// 3. Teto de CYCLES (plano 11.3, LIM-06).
// 4. Regioes da DMEM que o job pode escrever (LIM-04).
//
// Aritmetica de C: int8 x int8 -> int32 com sinal e wrap em complemento de 2, a
// mesma do acumulador (rtl/accel/pe.v) e do model/golden.py.
class mm_ref_model extends uvm_component;
    `uvm_component_utils(mm_ref_model)

    uvm_analysis_imp #(mm_obs_item, mm_ref_model)  analysis_export;
    uvm_analysis_port #(mm_obs_item)               ap;
    mm_agent_cfg                                   cfg;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        analysis_export = new("analysis_export", this);
        ap = new("ap", this);
        if (!uvm_config_db #(mm_agent_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_ref_model sem mm_agent_cfg no config_db")
    endfunction

    // Bytes lidos de uma matriz int8 de 'rows' linhas e 'cols' colunas: o motor
    // de leitura le so as linhas validas e, em cada uma, as palavras que cobrem
    // as 'cols' colunas (dma_load.v: nbytes = colunas validas do bloco)
    static function longint unsigned mat_bytes(int unsigned rows, int unsigned cols);
        if (rows == 0 || cols == 0) return 0;
        return longint'(rows - 1) * mm_stride8(cols) + mm_stride8(cols);
    endfunction

    // Desfecho pela configuracao da caixa
    static function mm_outcome_e classify(mm_obs_item o);
        if (o.m == 0 || o.n == 0 || o.k == 0)                       return OC_ERR_DIM;
        if (o.addr_a[1:0] != 0 || o.addr_b[1:0] != 0 || o.addr_c[1:0] != 0) return OC_ERR_ALIGN;
        if (!mm_region_in_dmem(o.addr_a, mat_bytes(o.m, o.k)) ||
            !mm_region_in_dmem(o.addr_b, mat_bytes(o.k, o.n)))       return OC_ERR_READ;
        if (!mm_region_in_dmem(o.addr_c, longint'(o.m) * o.n * 4))   return OC_ERR_WRITE;
        return OC_OK;
    endfunction

    static function bit [3:0] err_code(mm_outcome_e oc);
        case (oc)
            OC_ERR_DIM:   return 4'd1;
            OC_ERR_ALIGN: return 4'd2;
            OC_ERR_READ:  return 4'd3;
            OC_ERR_WRITE: return 4'd4;
            default:      return 4'd0;
        endcase
    endfunction

    // STATUS antes e depois do W1C para um desfecho (plano 11.2)
    static function void status_of(mm_outcome_e oc, output bit [31:0] sts, output bit [31:0] w1c);
        case (oc)
            OC_OK:    begin sts = 32'h02; w1c = 32'h00; end
            OC_ABORT: begin sts = 32'h00; w1c = 32'h00; end
            default:  begin
                sts = {24'h0, err_code(oc), 4'h6};    // ERR_CODE, ERROR, DONE
                w1c = {24'h0, err_code(oc), 4'h0};    // so sobra o ERR_CODE
            end
        endcase
    endfunction

    // Pedaco da regiao [base, base + bytes) que esta dentro da DMEM
    static function void add_region(ref mm_region_t q[$], input bit [31:0] base,
                                    input longint unsigned bytes, input string name);
        longint unsigned lo = base, hi = longint'(base) + bytes;
        mm_region_t r;
        if (bytes == 0) return;
        if (lo < DMEM_BASE_A) lo = DMEM_BASE_A;
        if (hi > DMEM_END_A)  hi = DMEM_END_A;
        if (lo >= hi) return;
        r.lo = lo; r.hi = hi; r.name = name;
        q.push_back(r);
    endfunction

    function void write(mm_obs_item obs);
        mm_obs_item  exp;
        int unsigned t = cfg.array_size;

        $cast(exp, obs.clone());
        exp.set_name("exp");

        exp.exp_outcome  = classify(obs);
        exp.exp_abort_ok = (obs.flags & F_SOFT_RESET) != 0;
        exp.exp_c_valid  = (exp.exp_outcome == OC_OK);
        status_of(exp.exp_outcome, exp.status, exp.status_w1c);

        // C = A x B em int (32 bits com sinal): a soma da a volta como o acumulador
        exp.c = new[exp.exp_c_valid ? obs.m : 0];
        foreach (exp.c[i]) begin
            exp.c[i] = new[obs.n];
            foreach (exp.c[i][j]) begin
                int acc = 0;
                for (int kk = 0; kk < obs.k; kk++)
                    acc += int'(obs.a[i][kk]) * int'(obs.b[kk][j]);
                exp.c[i][j] = acc;
            end
        end

        exp.state       = ST_IDLE;
        exp.guard       = GUARD_WORD;
        exp.info        = {3'b0, (cfg.pingpong != 0), 4'd2, 8'd32, 8'd8, 8'(t)};
        // CYC_COMPUTE do job completo; ERR_DIM/ERR_ALIGN nao computam nada (0);
        // ERR_READ/ERR_WRITE/ABORT: o scoreboard aceita <= este valor
        exp.cyc_compute = (exp.exp_outcome inside {OC_ERR_DIM, OC_ERR_ALIGN}) ? 0
                          : cfg.cyc_compute(obs.m, obs.n, obs.k);
        exp.exp_cycles_max = cfg.cycles_bound(obs.m, obs.n, obs.k);
        exp.irq_seen    = obs.flags[0];               // F_IRQ (sem aborto)
        exp.timeout     = 0;
`ifdef MM_ENV_CHECK_ORDER
        // autoteste (plano 13.3): esperado com o numero do job seguinte, como um par
        // fora de ordem; tem de dar SB_ORDER e nenhum SB_C em serie (LIM-10)
        exp.job_id = obs.job_id + 1;
`endif

        // Regioes da DMEM que o job pode escrever (LIM-04)
        exp.exp_allow.delete();
        add_region(exp.exp_allow, MB_BASE + MB_STATE, MB_END + 4 - MB_STATE, "caixa (saida)");
        if ((obs.flags & F_CONTEND) && !(obs.flags & F_SOFT_RESET))
            add_region(exp.exp_allow, MB_BASE + MB_SCRATCH, 4 * MB_SCRATCH_WORDS, "rascunho");
        // ERR_DIM e ERR_ALIGN nao geram trafego (MAS 9.1); nos outros desfechos o
        // DMA pode escrever C (inteira no OK, em parte no erro e no aborto)
        if (!(exp.exp_outcome inside {OC_ERR_DIM, OC_ERR_ALIGN}))
            add_region(exp.exp_allow, obs.addr_c, longint'(obs.m) * obs.n * 4, "C");

        ap.write(exp);
    endfunction

endclass
