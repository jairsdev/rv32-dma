// Transacao observada (monitor) e esperada (ref model) (plano, secao 6.2).
// O monitor preenche tudo a partir do DUT; nada vem do mm_job_item.
class mm_obs_item extends uvm_sequence_item;

    int unsigned  job_id;
    int unsigned  m, n, k;
    bit [31:0]    flags;
    bit [31:0]    addr_a, addr_b, addr_c;
    byte          a[][];          // M x K, lidas da DMEM
    byte          b[][];          // K x N
    int           c[][];          // M x N, int32

    bit [31:0]    status, status_w1c, state, cycles, cyc_compute, info, wait_count;
    bit           irq_seen;
    bit [31:0]    guard;          // palavra em ADDR_C + 4*M*N
    time          start_time, end_time;
    bit           timeout;

    `uvm_object_utils_begin(mm_obs_item)
        `uvm_field_int(job_id,      UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(m,           UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(n,           UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(k,           UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(flags,       UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(addr_a,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(addr_b,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(addr_c,      UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(status,      UVM_ALL_ON)
        `uvm_field_int(status_w1c,  UVM_ALL_ON)
        `uvm_field_int(state,       UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(cycles,      UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(cyc_compute, UVM_ALL_ON | UVM_DEC)
        `uvm_field_int(info,        UVM_ALL_ON)
        `uvm_field_int(wait_count,  UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(irq_seen,    UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(guard,       UVM_ALL_ON | UVM_NOCOMPARE)
        `uvm_field_int(start_time,  UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(end_time,    UVM_ALL_ON | UVM_DEC | UVM_NOCOMPARE)
        `uvm_field_int(timeout,     UVM_ALL_ON | UVM_NOCOMPARE)
    `uvm_object_utils_end

    function new(string name = "mm_obs_item");
        super.new(name);
    endfunction

    virtual function string convert2string();
        int    cmin = 0, cmax = 0;
        string s;
        foreach (c[i, j]) begin
            if (i == 0 && j == 0) begin cmin = c[i][j]; cmax = c[i][j]; end
            if (c[i][j] < cmin) cmin = c[i][j];
            if (c[i][j] > cmax) cmax = c[i][j];
        end
        s = $sformatf("job %0d %0dx%0dx%0d (MxKxN) flags=%0h STATUS=%02h W1C=%02h CYCLES=%0d CYC_COMPUTE=%0d INFO=%08h irq_seen=%0d%s",
                      job_id, m, k, n, flags, status, status_w1c, cycles, cyc_compute, info,
                      irq_seen, timeout ? " TIMEOUT" : "");
        if (c.size() > 0)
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
