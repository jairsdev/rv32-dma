// Scoreboard (plano, secao 11): observado (monitor) x esperado (ref model).
//
// Mensagens (uvm_error), cada uma com o autoteste que a prova no plano 13.3:
//   SB_ORDER        par fora de ordem (o par nao e comparado: LIM-10)
//   SB_TIMEOUT      job sem MB_END
//   SB_OUTCOME      desfecho observado fora do aceito (classify / ABORT)
//   SB_C            C diferente de A x B (job OK)
//   SB_C_UNWRITTEN  elemento de C com o valor de preenchimento (LIM-02)
//   SB_X            X/Z em A, B, C, na caixa ou na DMEM (LIM-03)
//   SB_MEM          escrita na DMEM fora das regioes permitidas (LIM-04)
//   SB_GUARD        palavra-guarda depois de C alterada
//   SB_STS          STATUS, STATUS_W1C ou MB_STATE
//   SB_INFO         INFO
//   SB_CYC          CYC_COMPUTE
//   SB_CYCLES       CYCLES fora de [CYC_COMPUTE, teto] (LIM-06)
//   SB_WAIT         MB_WAIT_COUNT = 0 no polling, no F_CONTEND ou no aborto
//   SB_SCRATCH      F_CONTEND: soma do rascunho != MB_WAIT_COUNT
//   SB_BUSY         F_BUSY_WR: BUSY = 0 ou as escritas com BUSY = 1 nao foram ignoradas
//   SB_HALT         pino halt = 1 no fim de um job (LIM-16)
//   SB_IRQ          irq visto sem F_IRQ, ou nao visto com F_IRQ (fora do aborto)
class mm_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(mm_scoreboard)

    uvm_tlm_analysis_fifo #(mm_obs_item)  obs_fifo;
    uvm_tlm_analysis_fifo #(mm_obs_item)  exp_fifo;

    int unsigned n_jobs = 0, n_ok = 0, n_fail = 0, n_elem = 0, n_elem_err = 0;
    int unsigned n_outcome[mm_outcome_e];     // jobs por desfecho observado
    real         max_bound_use = 0.0;         // maior CYCLES / teto num job OK (margem do teto, plano 11.5)
    string       max_bound_job = "";
    localparam int unsigned MAX_MSG = 10;     // mensagens de C e de memoria por job

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        obs_fifo = new("obs_fifo", this);
        exp_fifo = new("exp_fifo", this);
    endfunction

    task run_phase(uvm_phase phase);
        mm_obs_item o, x;
        forever begin
            obs_fifo.get(o);
            exp_fifo.get(x);
            compare(o, x);
        end
    endtask

    function bit allowed(mm_obs_item x, bit [31:0] addr, output string where);
        foreach (x.exp_allow[i])
            if (addr >= x.exp_allow[i].lo && addr < x.exp_allow[i].hi) begin
                where = x.exp_allow[i].name;
                return 1;
            end
        where = "";
        return 0;
    endfunction

    function void compare(mm_obs_item o, mm_obs_item x);
        int unsigned  errs = 0, nmsg = 0;
        mm_outcome_e  oc;
        bit           oc_ok;
        bit [31:0]    sts, w1c;
        bit [31:0]    f = o.flags;
        n_jobs++;

        // LIM-10: par trocado nao e comparado (evita uma cascata de SB_C)
        if (o.job_id != x.job_id) begin
            `uvm_error("SB_ORDER", $sformatf("par fora de ordem: observado job %0d, esperado job %0d",
                                             o.job_id, x.job_id))
            n_fail++;
            return;
        end
        if (o.timeout) begin
            `uvm_error("SB_TIMEOUT", $sformatf("job %0d nao terminou (sem MB_END)", o.job_id))
            n_fail++;
            return;
        end

        // desfecho (plano 11.2)
        oc    = o.obs_outcome();
        oc_ok = (oc == x.exp_outcome) || (x.exp_abort_ok && oc == OC_ABORT);
        if (!oc_ok) begin
            `uvm_error("SB_OUTCOME", $sformatf("job %0d: desfecho %s (STATUS=%02h), esperado %s%s",
                                               o.job_id, oc.name(), o.status, x.exp_outcome.name(),
                                               x.exp_abort_ok ? " ou OC_ABORT" : ""))
            errs++;
            oc = x.exp_outcome;                 // o resto confere contra o esperado
        end
        n_outcome[oc]++;
        status_of_oc(oc, sts, w1c);
        if (o.status != sts || o.status_w1c != w1c || o.state != x.state) begin
            `uvm_error("SB_STS", $sformatf("job %0d (%s): STATUS=%02h W1C=%02h MB_STATE=%0d, esperado %02h %02h %0d",
                                           o.job_id, oc.name(), o.status, o.status_w1c, o.state, sts, w1c, x.state))
            errs++;
        end

        // C (so no job OK; no erro e no aborto C fica indefinida, MAS 13.2)
        if (oc == OC_OK) begin
            if (!x.exp_c_valid || o.c.size() != x.c.size() || (o.c.size() > 0 && o.c[0].size() != x.c[0].size())) begin
                `uvm_error("SB_C", $sformatf("job %0d: OK sem C esperado ou com dimensoes diferentes", o.job_id))
                errs++;
            end else begin
                foreach (x.c[i, j]) begin
                    n_elem++;
                    if (o.c[i][j] != x.c[i][j]) begin
                        n_elem_err++;
                        errs++;
                        if (nmsg < MAX_MSG) begin
                            if (o.c[i][j] == int'(C_POISON))
                                `uvm_error("SB_C_UNWRITTEN", $sformatf("job %0d C[%0d][%0d] nao foi escrito (valor de preenchimento %08h), esperado=%0d",
                                                                       o.job_id, i, j, C_POISON, x.c[i][j]))
                            else
                                `uvm_error("SB_C", $sformatf("job %0d C[%0d][%0d]: esperado=%0d (0x%08h) obtido=%0d (0x%08h)",
                                                             o.job_id, i, j, x.c[i][j], x.c[i][j], o.c[i][j], o.c[i][j]))
                        end
                        nmsg++;
                    end
                end
                if (nmsg > MAX_MSG)
                    `uvm_info("SB", $sformatf("job %0d: mais %0d elementos errados sem mensagem", o.job_id, nmsg - MAX_MSG), UVM_LOW)
            end
        end

        // X/Z (LIM-03)
        if (o.x_a || o.x_b || o.x_c || o.x_mb || o.x_any) begin
            `uvm_error("SB_X", $sformatf("job %0d: X/Z em A=%0d B=%0d C=%0d caixa=%0d palavras da DMEM=%0d",
                                         o.job_id, o.x_a, o.x_b, o.x_c, o.x_mb, o.x_any))
            errs++;
        end

        // escritas na DMEM (LIM-04)
        begin
            int unsigned nbad = 0;
            foreach (o.mem_diff[i]) begin
                string where;
                if (!allowed(x, o.mem_diff[i].addr, where)) begin
                    if (nbad < MAX_MSG)
                        `uvm_error("SB_MEM", $sformatf("job %0d (%s): escrita fora das regioes permitidas em %08h: %08h -> %08h",
                                                       o.job_id, oc.name(), o.mem_diff[i].addr,
                                                       o.mem_diff[i].val0, o.mem_diff[i].val1))
                    nbad++;
                end
            end
            if (nbad > 0) begin
                errs++;
                if (nbad > MAX_MSG)
                    `uvm_info("SB", $sformatf("job %0d: mais %0d escritas indevidas sem mensagem", o.job_id, nbad - MAX_MSG), UVM_LOW)
            end
        end
        if (o.guard_valid && !(x.exp_outcome inside {OC_ERR_DIM, OC_ERR_ALIGN}) && o.guard != x.guard) begin
            `uvm_error("SB_GUARD", $sformatf("job %0d: palavra depois de C = %08h, esperado %08h (escrita fora de C)",
                                             o.job_id, o.guard, x.guard))
            errs++;
        end

        // registros do DMA
        if (o.info != x.info) begin
            `uvm_error("SB_INFO", $sformatf("job %0d: INFO=%08h, esperado %08h", o.job_id, o.info, x.info))
            errs++;
        end
        if (oc == OC_OK ? (o.cyc_compute != x.cyc_compute) : (o.cyc_compute > x.cyc_compute)) begin
            `uvm_error("SB_CYC", $sformatf("job %0d (%s): CYC_COMPUTE=%0d, esperado %s%0d", o.job_id, oc.name(),
                                           o.cyc_compute, oc == OC_OK ? "" : "<= ", x.cyc_compute))
            errs++;
        end
        // LIM-06: CYC_COMPUTE <= CYCLES em todo job; CYCLES <= teto no job OK
        if (o.cycles < o.cyc_compute || (oc == OC_OK && o.cycles > x.exp_cycles_max)) begin
            `uvm_error("SB_CYCLES", $sformatf("job %0d (%s): CYCLES=%0d fora de [CYC_COMPUTE=%0d, teto=%0d]",
                                              o.job_id, oc.name(), o.cycles, o.cyc_compute,
                                              oc == OC_OK ? x.exp_cycles_max : 64'hFFFF_FFFF))
            errs++;
        end
        if (oc == OC_OK && x.exp_cycles_max > 0) begin
            real pct_use = 100.0 * o.cycles / x.exp_cycles_max;
            if (pct_use > max_bound_use) begin
                max_bound_use = pct_use;
                max_bound_job = $sformatf("job %0d %0dx%0dx%0d CYCLES=%0d teto=%0d", o.job_id, o.m, o.k, o.n,
                                          o.cycles, x.exp_cycles_max);
            end
        end

        // espera do firmware (D8). Ordem do firmware: SOFT_RESET, CONTEND, IRQ, polling.
        // No wfi o MB_WAIT_COUNT so e registrado: 0 e legitimo (DONE antes do 1o wfi).
        if (((f & F_SOFT_RESET) || (f & F_CONTEND) || !(f & F_IRQ)) && o.wait_count == 0) begin
            `uvm_error("SB_WAIT", $sformatf("job %0d: MB_WAIT_COUNT = 0 com flags=%0h", o.job_id, f))
            errs++;
        end
        if ((f & F_CONTEND) && !(f & F_SOFT_RESET)) begin
            longint unsigned s0 = 0, s1 = 0;
            foreach (o.scratch_before[i]) begin s0 += o.scratch_before[i]; s1 += o.scratch_after[i]; end
            if (s1 - s0 != o.wait_count) begin
                `uvm_error("SB_SCRATCH", $sformatf("job %0d: rascunho somou %0d, MB_WAIT_COUNT=%0d",
                                                   o.job_id, s1 - s0, o.wait_count))
                errs++;
            end
        end

        // F_BUSY_WR (CEN-08): BUSY = 1 e as escritas ignoradas
        if (f & F_BUSY_WR) begin
            if (o.busy_status[0] != 1'b1 || o.rb_addr_a != o.addr_a || o.rb_dim_m != o.m) begin
                `uvm_error("SB_BUSY", $sformatf("job %0d: STATUS com BUSY_WR=%02h, ADDR_A lido=%08h (caixa %08h), DIM_M lido=%0d (caixa %0d)",
                                                o.job_id, o.busy_status, o.rb_addr_a, o.addr_a, o.rb_dim_m, o.m))
                errs++;
            end
        end else if (o.busy_status != 0 || o.rb_addr_a != 0 || o.rb_dim_m != 0) begin
            `uvm_error("SB_BUSY", $sformatf("job %0d: campos do F_BUSY_WR escritos sem a flag (%08h %08h %0d)",
                                            o.job_id, o.busy_status, o.rb_addr_a, o.rb_dim_m))
            errs++;
        end

        // pinos
        if (o.halt_at_end) begin
            `uvm_error("SB_HALT", $sformatf("job %0d: halt = 1 no fim do job", o.job_id))
            errs++;
        end
        if (o.irq_seen != (x.irq_seen && oc != OC_ABORT)) begin
            `uvm_error("SB_IRQ", $sformatf("job %0d (%s): irq_seen=%0d com flags=%0h", o.job_id, oc.name(), o.irq_seen, f))
            errs++;
        end

        if (errs == 0) begin
            n_ok++;
            `uvm_info("SB", $sformatf("job %0d OK (%s) %0dx%0dx%0d (MxKxN) cycles=%0d cyc_compute=%0d",
                                      o.job_id, oc.name(), o.m, o.k, o.n, o.cycles, o.cyc_compute), UVM_MEDIUM)
        end else begin
            n_fail++;
        end
    endfunction

    static function void status_of_oc(mm_outcome_e oc, output bit [31:0] sts, output bit [31:0] w1c);
        mm_ref_model::status_of(oc, sts, w1c);
    endfunction

    function void check_phase(uvm_phase phase);
        if (obs_fifo.used() != 0 || exp_fifo.used() != 0)
            `uvm_error("SB_PENDING", $sformatf("sobraram %0d observados e %0d esperados sem par",
                                               obs_fifo.used(), exp_fifo.used()))
        if (n_jobs == 0)
            `uvm_error("SB_EMPTY", "nenhum job comparado")
    endfunction

    function void report_phase(uvm_phase phase);
        string s = "";
        mm_outcome_e e;
        e = e.first();
        forever begin
            s = {s, $sformatf(" %s=%0d", e.name(), n_outcome.exists(e) ? n_outcome[e] : 0)};
            if (e == e.last()) break;
            e = e.next();
        end
        `uvm_info("SB", $sformatf("SB: jobs comparados=%0d acertos=%0d divergencias=%0d elementos=%0d elementos errados=%0d pendentes=%0d",
                                  n_jobs, n_ok, n_fail, n_elem, n_elem_err,
                                  obs_fifo.used() + exp_fifo.used()), UVM_NONE)
        `uvm_info("SB", {"SB: desfechos:", s}, UVM_NONE)
        `uvm_info("SB", $sformatf("SB: maior uso do teto de CYCLES = %0.1f%% (%s)", max_bound_use,
                                  max_bound_job == "" ? "nenhum job OK" : max_bound_job), UVM_NONE)
    endfunction

endclass
