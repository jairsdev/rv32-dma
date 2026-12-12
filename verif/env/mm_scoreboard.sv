// Scoreboard (plano, secao 11): observado (monitor) x esperado (ref model)
class mm_scoreboard extends uvm_scoreboard;
    `uvm_component_utils(mm_scoreboard)

    uvm_tlm_analysis_fifo #(mm_obs_item)  obs_fifo;
    uvm_tlm_analysis_fifo #(mm_obs_item)  exp_fifo;

    int unsigned n_jobs = 0, n_ok = 0, n_fail = 0, n_elem = 0, n_elem_err = 0;
    localparam int unsigned MAX_MSG = 10;     // mensagens de C por job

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

    function void compare(mm_obs_item o, mm_obs_item x);
        int unsigned errs = 0, nmsg = 0;
        n_jobs++;

        if (o.job_id != x.job_id) begin
            `uvm_error("SB_ORDER", $sformatf("par fora de ordem: observado job %0d, esperado job %0d",
                                             o.job_id, x.job_id))
            errs++;
        end
        if (o.timeout) begin
            `uvm_error("SB_TIMEOUT", $sformatf("job %0d nao terminou (sem MB_END)", o.job_id))
            n_fail++;
            return;
        end
        if (o.m != x.m || o.n != x.n || o.k != x.k ||
            o.c.size() != x.c.size() || (o.c.size() > 0 && o.c[0].size() != x.c[0].size())) begin
            `uvm_error("SB_DIM", $sformatf("job %0d: dimensoes diferentes no par", o.job_id))
            n_fail++;
            return;
        end

        foreach (x.c[i, j]) begin
            n_elem++;
            if (o.c[i][j] != x.c[i][j]) begin
                n_elem_err++;
                errs++;
                if (nmsg < MAX_MSG)
                    `uvm_error("SB_C", $sformatf("job %0d C[%0d][%0d]: esperado=%0d (0x%08h) obtido=%0d (0x%08h)",
                                                 o.job_id, i, j, x.c[i][j], x.c[i][j], o.c[i][j], o.c[i][j]))
                nmsg++;
            end
        end
        if (nmsg > MAX_MSG)
            `uvm_info("SB", $sformatf("job %0d: mais %0d elementos errados sem mensagem", o.job_id, nmsg - MAX_MSG), UVM_LOW)

        if (o.status != x.status || o.status_w1c != x.status_w1c || o.state != x.state) begin
            `uvm_error("SB_STS", $sformatf("job %0d: STATUS=%02h W1C=%02h MB_STATE=%0d, esperado %02h %02h %0d",
                                           o.job_id, o.status, o.status_w1c, o.state, x.status, x.status_w1c, x.state))
            errs++;
        end
        if (o.info != x.info) begin
            `uvm_error("SB_INFO", $sformatf("job %0d: INFO=%08h, esperado %08h", o.job_id, o.info, x.info))
            errs++;
        end
        if (o.cyc_compute != x.cyc_compute) begin
            `uvm_error("SB_CYC", $sformatf("job %0d: CYC_COMPUTE=%0d, esperado %0d", o.job_id, o.cyc_compute, x.cyc_compute))
            errs++;
        end
        if (o.guard != x.guard) begin
            `uvm_error("SB_GUARD", $sformatf("job %0d: palavra depois de C = %08h, esperado %08h (escrita fora de C)",
                                             o.job_id, o.guard, x.guard))
            errs++;
        end
        if (o.irq_seen != x.irq_seen) begin
            `uvm_error("SB_IRQ", $sformatf("job %0d: irq_seen=%0d com flags=%0h", o.job_id, o.irq_seen, o.flags))
            errs++;
        end

        if (errs == 0) begin
            n_ok++;
            `uvm_info("SB", $sformatf("job %0d OK %0dx%0dx%0d (MxKxN) cycles=%0d cyc_compute=%0d",
                                      o.job_id, o.m, o.k, o.n, o.cycles, o.cyc_compute), UVM_MEDIUM)
        end else begin
            n_fail++;
        end
    endfunction

    function void check_phase(uvm_phase phase);
        if (obs_fifo.used() != 0 || exp_fifo.used() != 0)
            `uvm_error("SB_PENDING", $sformatf("sobraram %0d observados e %0d esperados sem par",
                                               obs_fifo.used(), exp_fifo.used()))
        if (n_jobs == 0)
            `uvm_error("SB_EMPTY", "nenhum job comparado")
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("SB", $sformatf("SB: jobs comparados=%0d acertos=%0d divergencias=%0d elementos=%0d elementos errados=%0d pendentes=%0d",
                                  n_jobs, n_ok, n_fail, n_elem, n_elem_err,
                                  obs_fifo.used() + exp_fifo.used()), UVM_NONE)
    endfunction

endclass
