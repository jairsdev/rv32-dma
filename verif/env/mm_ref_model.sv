// Reference model (plano, secoes 7.7 e 11.1). Recebe o item do monitor e publica
// o esperado, calculado so com M, N, K, A e B observados (nunca com C nem com as
// saidas do DUT). Aritmetica int8 x int8 -> int32 com sinal e wrap em
// complemento de 2, a mesma do acumulador (rtl/accel/pe.v) e do model/golden.py.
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

    static function int unsigned cdiv(int unsigned x, int unsigned y);
        return (x + y - 1) / y;
    endfunction

    function void write(mm_obs_item obs);
        mm_obs_item  exp;
        int unsigned t = cfg.array_size;

        $cast(exp, obs.clone());
        exp.set_name("exp");

        // C = A x B em int (32 bits com sinal): a soma da a volta como o acumulador
        exp.c = new[obs.m];
        foreach (exp.c[i]) begin
            exp.c[i] = new[obs.n];
            foreach (exp.c[i][j]) begin
                int acc = 0;
                for (int kk = 0; kk < obs.k; kk++)
                    acc += int'(obs.a[i][kk]) * int'(obs.b[kk][j]);
                exp.c[i][j] = acc;
            end
        end

        exp.status      = 32'h02;                    // DONE
        exp.status_w1c  = 32'h00;                    // o irq caiu
        exp.state       = ST_IDLE;
        exp.guard       = 32'hDEAD_BEEF;
        exp.info        = {3'b0, (cfg.pingpong != 0), 4'd2, 8'd32, 8'd8, 8'(t)};
        exp.cyc_compute = cdiv(obs.m, t) * cdiv(obs.n, t) * cdiv(obs.k, t) * (3 * t - 1);
        exp.irq_seen    = obs.flags[0];               // F_IRQ
        exp.timeout     = 0;

        ap.write(exp);
    endfunction

endclass
