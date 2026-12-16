// Transacao observada (monitor) e esperada (ref model) (plano, secao 6.2).
// O monitor preenche os campos observados a partir do DUT; nada vem do
// mm_job_item. O ref model preenche, numa copia, os campos "exp_*" e o resultado
// esperado; o scoreboard compara os dois.
class mm_obs_item extends uvm_sequence_item;

    // observado: entrada da caixa e dados lidos da DMEM no inicio do job
    int unsigned  job_id;
    int unsigned  m, n, k;
    bit [31:0]    flags;
    bit [31:0]    addr_a, addr_b, addr_c;
    bit [31:0]    sr_delay;
    byte          a[][];          // M x K, lidas da DMEM
    byte          b[][];          // K x N
    bit           stall_on;       // +STALL ligado nesta simulacao (cg_bus)

    // observado: saida do job
    int           c[][];          // M x N, int32
    bit [31:0]    status, status_w1c, state, cycles, cyc_compute, info, wait_count;
    bit [31:0]    busy_status, rb_addr_a, rb_dim_m;       // F_BUSY_WR
    bit [31:0]    scratch_before[32], scratch_after[32];  // MB_SCRATCH (F_CONTEND)
    bit           irq_seen;
    bit           halt_at_end;    // pino halt no fim do job (tem de ser 0)
    bit           after_reset;    // houve reset (rst_n = 0) desde o job publicado anterior (cg_seq)
    bit [31:0]    guard;          // palavra em ADDR_C + 4*M*N
    bit           guard_valid;    // a palavra-guarda esta na DMEM
    int unsigned  contention;     // ciclos de disputa CPU x DMA na DMEM durante o job
    int unsigned  x_a, x_b, x_c, x_mb, x_any;   // palavras/elementos com X ou Z (LIM-03)
    mm_mem_diff_t mem_diff[$];    // palavras da DMEM que mudaram durante o job (LIM-04)
    time          start_time, end_time;
    bit           timeout;

    // esperado (so no item do ref model)
    mm_outcome_e  exp_outcome;    // desfecho pela configuracao da caixa
    bit           exp_abort_ok;   // F_SOFT_RESET: ABORT tambem e aceito
    bit           exp_c_valid;    // C esperado calculado (entradas validas)
    longint unsigned exp_cycles_max;   // teto de CYCLES (LIM-06)
    mm_region_t   exp_allow[$];   // regioes da DMEM que o job pode escrever (LIM-04)

    `uvm_object_utils_begin(mm_obs_item)
        `uvm_field_int(job_id,      UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(m,           UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(n,           UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(k,           UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(flags,       UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(addr_a,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(addr_b,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(addr_c,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(sr_delay,    UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(stall_on,    UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(status,      UVM_ALL_ON)
        `uvm_field_int(status_w1c,  UVM_ALL_ON)
        `uvm_field_int(state,       UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(cycles,      UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(cyc_compute, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(info,        UVM_ALL_ON)
        `uvm_field_int(wait_count,  UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(busy_status, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(rb_addr_a,   UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(rb_dim_m,    UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_sarray_int(scratch_before, UVM_ALL_ON | UVM_NOCOMPARE | UVM_NOPRINT)
        `uvm_field_sarray_int(scratch_after,  UVM_ALL_ON | UVM_NOCOMPARE | UVM_NOPRINT)
        `uvm_field_int(irq_seen,    UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(halt_at_end, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(after_reset, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(guard,       UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(guard_valid, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(contention,  UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(x_a,         UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(x_b,         UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(x_c,         UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(x_mb,        UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(x_any,       UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(start_time,  UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(end_time,    UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(timeout,     UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_enum(mm_outcome_e, exp_outcome, UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(exp_abort_ok,   UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(exp_c_valid,    UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(exp_cycles_max, UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
    `uvm_object_utils_end

    function new(string name = "mm_obs_item");
        super.new(name);
    endfunction

    // Desfecho observado, pelo STATUS lido antes do W1C
    function mm_outcome_e obs_outcome();
        if (status == 32'h0)  return OC_ABORT;
        if (status[2] == 1'b0) return OC_OK;
        case (status[7:4])
            4'd1:    return OC_ERR_DIM;
            4'd2:    return OC_ERR_ALIGN;
            4'd3:    return OC_ERR_READ;
            default: return OC_ERR_WRITE;
        endcase
    endfunction

    virtual function string convert2string();
        int    cmin = 0, cmax = 0;
        string s;
        foreach (c[i, j]) begin
            if (i == 0 && j == 0) begin cmin = c[i][j]; cmax = c[i][j]; end
            if (c[i][j] < cmin) cmin = c[i][j];
            if (c[i][j] > cmax) cmax = c[i][j];
        end
        s = $sformatf("job %0d %0dx%0dx%0d (MxKxN) flags=%0h A=%08h B=%08h C=%08h STATUS=%02h W1C=%02h CYCLES=%0d CYC_COMPUTE=%0d INFO=%08h WAIT=%0d irq_seen=%0d disputa=%0d mudancas=%0d%s",
                      job_id, m, k, n, flags, addr_a, addr_b, addr_c, status, status_w1c, cycles,
                      cyc_compute, info, wait_count, irq_seen, contention, mem_diff.size(),
                      timeout ? " TIMEOUT" : "");
        if (c.size() > 0 && c[0].size() > 0)
            s = {s, $sformatf("\n  C[0][0]=%0d C[M-1][N-1]=%0d min=%0d max=%0d guarda=%08h",
                              c[0][0], c[m-1][n-1], cmin, cmax, guard)};
        return s;
    endfunction

    virtual function void do_copy(uvm_object rhs);
        mm_obs_item r;
        super.do_copy(rhs);
        if (!$cast(r, rhs)) `uvm_fatal("COPY", "tipo errado em mm_obs_item::do_copy")
        a = new[r.a.size()];
        foreach (r.a[i]) a[i] = r.a[i];
        b = new[r.b.size()];
        foreach (r.b[i]) b[i] = r.b[i];
        c = new[r.c.size()];
        foreach (r.c[i]) c[i] = r.c[i];
        mem_diff  = r.mem_diff;
        exp_allow = r.exp_allow;
    endfunction

    // C elemento a elemento + os campos sem UVM_NOCOMPARE (status, W1C, INFO, CYC_COMPUTE)
    virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
        mm_obs_item r;
        if (!$cast(r, rhs)) return 0;
        if (!super.do_compare(rhs, comparer)) return 0;
        if (c.size() != r.c.size()) return 0;
        foreach (c[i]) if (c[i] != r.c[i]) return 0;
        return 1;
    endfunction

    virtual function void do_print(uvm_printer printer);
        super.do_print(printer);
        if (c.size() > 0) printer.print_string("C", $sformatf("%0d x %0d int32", c.size(), c[0].size()));
    endfunction

endclass
