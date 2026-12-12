// Teste-base (plano, secao 10): monta a configuracao e o env, roda main_seq() e
// o MB_EXIT, e imprime o veredito no report_phase (secao 14.3).
class mm_base_test extends uvm_test;
    `uvm_component_utils(mm_base_test)

    mm_env        env;
    mm_env_cfg    env_cfg;
    mm_agent_cfg  agent_cfg;
    int unsigned  seed = 0;           // so para o log (a semente de fato e o -svseed)
    int unsigned  num_jobs = 20;      // +NUM_JOBS, para o mm_rand_test
    bit           verdict_done = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        int tmp;
        string s;
        super.build_phase(phase);

        agent_cfg = mm_agent_cfg::type_id::create("agent_cfg");
        if (!uvm_config_db #(virtual mm_if)::get(this, "", "vif", agent_cfg.vif))
            `uvm_fatal("NOVIF", "top_tb nao publicou a virtual interface (uvm_test_top.vif)")
        if (uvm_config_db #(int)::get(this, "", "array_size", tmp)) agent_cfg.array_size = tmp;
        if (uvm_config_db #(int)::get(this, "", "pingpong", tmp))   agent_cfg.pingpong   = tmp;
        if ($value$plusargs("FW_HEX=%s", s))        agent_cfg.fw_hex = s;
        if ($value$plusargs("JOB_TIMEOUT=%d", tmp)) agent_cfg.job_timeout_cycles = tmp;
        if ($value$plusargs("NUM_JOBS=%d", tmp))    num_jobs = tmp;
        if ($value$plusargs("SEED=%d", tmp))        seed = tmp;

        env_cfg = mm_env_cfg::type_id::create("env_cfg");
        env_cfg.agent_cfg  = agent_cfg;
        env_cfg.cov_enable = $test$plusargs("COV");
        uvm_config_db #(mm_env_cfg)::set(this, "env", "cfg", env_cfg);
        env = mm_env::type_id::create("env", this);

        // limite global: +UVM_TIMEOUT ou 50 ms simulados
        uvm_top.set_timeout(50ms, 1);
        `uvm_info("TEST", {"configuracao: ", agent_cfg.convert2string(),
                           env_cfg.cov_enable ? " COV" : ""}, UVM_LOW)
    endfunction

    function void end_of_elaboration_phase(uvm_phase phase);
        uvm_top.print_topology();
    endfunction

    // O que cada teste roda
    virtual task main_seq();
        `uvm_fatal("TEST", "mm_base_test nao roda nada: use um teste derivado")
    endtask

    task run_phase(uvm_phase phase);
        mm_exit_seq ex;
        phase.raise_objection(this);
        main_seq();
        ex = mm_exit_seq::type_id::create("ex");
        ex.start(env.agent.sqr);
        phase.phase_done.set_drain_time(this, 1000ns);
        phase.drop_objection(this);
    endtask

    function void check_phase(uvm_phase phase);
        // cada job entregue pelo driver tem de ter sido comparado
        if (env.scoreboard.n_jobs != mm_base_seq::n_sent)
            `uvm_error("TEST_JOBS", $sformatf("%0d jobs entregues ao DUT e %0d comparados no scoreboard",
                                              mm_base_seq::n_sent, env.scoreboard.n_jobs))
    endfunction

    function void print_verdict();
        uvm_report_server rs = uvm_report_server::get_server();
        int n_err   = rs.get_severity_count(UVM_ERROR);
        int n_fatal = rs.get_severity_count(UVM_FATAL);
        bit pass    = (n_err == 0) && (n_fatal == 0) && (env != null) && (env.scoreboard.n_jobs > 0);
        if (verdict_done) return;
        verdict_done = 1;
        $display("==== TEST %s ====  %s  seed=%0d  UVM_ERROR=%0d  UVM_FATAL=%0d  jobs=%0d",
                 pass ? "PASS" : "FAIL", get_type_name(), seed, n_err, n_fatal,
                 (env != null) ? env.scoreboard.n_jobs : 0);
    endfunction

    function void report_phase(uvm_phase phase);
        print_verdict();
    endfunction

    // uvm_fatal encerra sem passar pelo report_phase: o veredito sai aqui
    function void pre_abort();
        print_verdict();
    endfunction

endclass
