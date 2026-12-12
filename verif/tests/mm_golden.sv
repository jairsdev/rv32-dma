// Jobs com os vetores do model/golden.py (README 8). Cada linha do sim/golden.list
// e um diretorio gerado pelo golden.py (dmem.hex + c_expected.hex) com M K N.
// A sequence escreve A e B do dmem.hex; o mm_golden_checker confere o C do DUT
// contra o c_expected.hex. O scoreboard continua conferindo contra o mm_ref_model,
// entao o teste mostra que DUT, ref model SV e golden.py dao o mesmo C.

// C esperado de um job, na ordem em que os jobs foram entregues
class mm_golden_exp extends uvm_object;
    `uvm_object_utils(mm_golden_exp)
    string        name_vec;
    int unsigned  m, n, k;
    int           c[];          // M*N, row-major
    function new(string name = "mm_golden_exp"); super.new(name); endfunction
endclass

class mm_golden_seq extends mm_base_seq;
    `uvm_object_utils(mm_golden_seq)

    string               dir  = "../build/vec/golden";
    string               list = "golden.list";
    static mm_golden_exp exp_q[$];      // lido pelo mm_golden_checker

    function new(string name = "mm_golden_seq"); super.new(name); endfunction

    task body();
        int fd;
        string line, vec;
        int unsigned m, k, n;
        fd = $fopen(list, "r");
        if (fd == 0) `uvm_fatal("GOLDEN", {"nao abriu a lista ", list})
        while ($fgets(line, fd)) begin
            if (line.len() < 2 || line[0] == "#") continue;
            if ($sscanf(line, "%s %d %d %d", vec, m, k, n) != 4) continue;
            send_golden(vec, m, n, k);
        end
        $fclose(fd);
    endtask

    task send_golden(string vec, int unsigned m, int unsigned n, int unsigned k);
        bit [31:0]    img [0:16383];          // DMEM inteira, em palavras
        bit [31:0]    cw  [0:4095];           // C esperado (ate 64 x 64)
        mm_job_item   it;
        mm_golden_exp e;
        int unsigned  sa = (k + 3) / 4 * 4, sb = (n + 3) / 4 * 4;
        foreach (img[i]) img[i] = 0;
        $readmemh({dir, "/", vec, "/dmem.hex"}, img);
        $readmemh({dir, "/", vec, "/c_expected.hex"}, cw, 0, m * n - 1);

        it = mm_job_item::type_id::create("job");
        start_item(it);
        it.t = cfg.array_size;
        it.c_dims_range.constraint_mode(0);
        it.c_dims_dist.constraint_mode(0);
        if (!it.randomize() with { m == local::m; n == local::n; k == local::k;
                                   flags == F_IRQ; data_mode == RANDOM; })
            `uvm_fatal("GOLDEN", $sformatf("randomize falhou para %s", vec))
        // troca A e B pelos do golden.py (mesmo layout: README 3.3)
        foreach (it.a[i, j]) it.a[i][j] = byte'(byte_at(img, it.addr_a + i * sa + j));
        foreach (it.b[i, j]) it.b[i][j] = byte'(byte_at(img, it.addr_b + i * sb + j));

        e = mm_golden_exp::type_id::create("exp");
        e.name_vec = vec;
        e.m = m; e.n = n; e.k = k;
        e.c = new[m * n];
        foreach (e.c[i]) e.c[i] = int'(cw[i]);
        exp_q.push_back(e);
        `uvm_info("GOLDEN", $sformatf("job do golden.py: %s %0dx%0dx%0d (MxKxN)", vec, m, k, n), UVM_LOW)
        finish_item(it);
        n_sent++;
    endtask

    static function bit [7:0] byte_at(const ref bit [31:0] img [0:16383], input bit [31:0] addr);
        bit [31:0] w = img[(addr - 32'h1000_0000) >> 2];
        return w[8 * addr[1:0] +: 8];
    endfunction
endclass

// Confere o C observado na DMEM contra o C do golden.py
class mm_golden_checker extends uvm_subscriber #(mm_obs_item);
    `uvm_component_utils(mm_golden_checker)
    int unsigned n_jobs = 0, n_elem = 0, n_err = 0;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void write(mm_obs_item t);
        mm_golden_exp e;
        int unsigned errs = 0;
        if (mm_golden_seq::exp_q.size() == 0) begin
            `uvm_error("GOLDEN_ORDER", $sformatf("job %0d observado sem vetor do golden.py", t.job_id))
            return;
        end
        e = mm_golden_seq::exp_q.pop_front();
        n_jobs++;
        if (t.m != e.m || t.n != e.n || t.k != e.k) begin
            `uvm_error("GOLDEN_DIM", $sformatf("%s: dimensoes %0dx%0dx%0d, esperado %0dx%0dx%0d",
                                               e.name_vec, t.m, t.k, t.n, e.m, e.k, e.n))
            return;
        end
        foreach (e.c[idx]) begin
            int unsigned i = idx / e.n, j = idx % e.n;
            n_elem++;
            if (t.c[i][j] !== e.c[idx]) begin
                errs++;
                if (errs <= 10)
                    `uvm_error("GOLDEN_C", $sformatf("%s C[%0d][%0d]: golden.py=%0d DUT=%0d",
                                                     e.name_vec, i, j, e.c[idx], t.c[i][j]))
            end
        end
        n_err += errs;
        if (errs == 0)
            `uvm_info("GOLDEN", $sformatf("%s: C do DUT igual ao do golden.py (%0d elementos)",
                                          e.name_vec, e.c.size()), UVM_LOW)
    endfunction

    function void check_phase(uvm_phase phase);
        if (mm_golden_seq::exp_q.size() != 0)
            `uvm_error("GOLDEN_PENDING", $sformatf("%0d vetores do golden.py sem job observado",
                                                   mm_golden_seq::exp_q.size()))
    endfunction

    function void report_phase(uvm_phase phase);
        `uvm_info("GOLDEN", $sformatf("golden.py: jobs=%0d elementos=%0d divergencias=%0d",
                                      n_jobs, n_elem, n_err), UVM_NONE)
    endfunction
endclass

// Teste: todos os vetores do sim/golden.list
class mm_golden_test extends mm_base_test;
    `uvm_component_utils(mm_golden_test)
    mm_golden_checker gchk;

    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        gchk = mm_golden_checker::type_id::create("gchk", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        env.agent.ap.connect(gchk.analysis_export);
    endfunction

    task main_seq();
        mm_golden_seq s = mm_golden_seq::type_id::create("golden");
        string str;
        if ($value$plusargs("GOLDEN_DIR=%s", str))  s.dir  = str;
        if ($value$plusargs("GOLDEN_LIST=%s", str)) s.list = str;
        s.start(env.agent.sqr);
    endtask
endclass
