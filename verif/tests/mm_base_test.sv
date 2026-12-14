// Teste-base (plano, secao 10): monta a configuracao e o env, roda main_seq() e
// o MB_EXIT, e imprime o veredito no report_phase (secao 14.3).
//
// Plusargs (plano 14.2):
//   +FW_HEX=<arq>            firmware
//   +NUM_JOBS=<n>            jobs dos testes aleatorios
//   +SEED=<n>                so para o log (a semente de fato e o -svseed)
//   +JOB_TIMEOUT=<ciclos>    limite fixo por job (padrao: automatico, cfg.job_timeout)
//   +GLOBAL_TIMEOUT_NS=<ns>  limite global da simulacao (padrao 50 ms)
//   +STALL                   backpressure no M1 e na S0 (top.v com MM_STALL)
//   +CYC_BOUND_SCALE=<pct>   escala do teto de CYCLES (so autoteste: 0 forca SB_CYCLES)
//
// Checagens do veredito alem do scoreboard (check_phase):
//   RTL_ASSERT  falhas das assercoes H1-H6 do dma_assert (LIM-01)
//   AXI_PROTO   violacoes dos axi_checker do top_tb (LIM-05)
//   TEST_JOBS   jobs entregues - descartados por reset != jobs comparados
//   TEST_RESET  resets no meio do job (driver) != descartes do monitor
//   TEST_HALT   o pino halt nao subiu depois do MB_EXIT (LIM-16)
class mm_base_test extends uvm_test;
    `uvm_component_utils(mm_base_test)

    mm_env        env;
    mm_env_cfg    env_cfg;
    mm_agent_cfg  agent_cfg;
    int unsigned  seed = 0;           // so para o log (a semente de fato e o -svseed)
    int unsigned  num_jobs = 20;      // +NUM_JOBS, para os testes aleatorios
    longint unsigned global_timeout_ns = 50_000_000;   // 50 ms
    bit           verdict_done = 0;
    bit           halt_seen = 0;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        int tmp;
        longint ltmp;
        string s;
        super.build_phase(phase);

        agent_cfg = mm_agent_cfg::type_id::create("agent_cfg");
        if (!uvm_config_db #(virtual mm_if)::get(this, "", "vif", agent_cfg.vif))
            `uvm_fatal("NOVIF", "top_tb nao publicou a virtual interface (uvm_test_top.vif)")
        if (uvm_config_db #(int)::get(this, "", "array_size", tmp)) agent_cfg.array_size = tmp;
        if (uvm_config_db #(int)::get(this, "", "pingpong", tmp))   agent_cfg.pingpong   = tmp;
        if ($value$plusargs("FW_HEX=%s", s))            agent_cfg.fw_hex = s;
        if ($value$plusargs("JOB_TIMEOUT=%d", tmp))     agent_cfg.job_timeout_cycles = tmp;
        if ($value$plusargs("CYC_BOUND_SCALE=%d", tmp)) agent_cfg.cyc_bound_scale = tmp;
        if ($value$plusargs("NUM_JOBS=%d", tmp))        num_jobs = tmp;
        if ($value$plusargs("SEED=%d", tmp))            seed = tmp;
        if ($value$plusargs("GLOBAL_TIMEOUT_NS=%d", ltmp)) global_timeout_ns = ltmp;
        agent_cfg.stall = $test$plusargs("STALL");

        env_cfg = mm_env_cfg::type_id::create("env_cfg");
        env_cfg.agent_cfg  = agent_cfg;
        env_cfg.cov_enable = $test$plusargs("COV");
        uvm_config_db #(mm_env_cfg)::set(this, "env", "cfg", env_cfg);
        env = mm_env::type_id::create("env", this);

        // limite global: +GLOBAL_TIMEOUT_NS (o Makefile calcula por configuracao)
        uvm_top.set_timeout(global_timeout_ns * 1ns, 1);
        `uvm_info("TEST", {"configuracao: ", agent_cfg.convert2string(),
                           $sformatf(" timeout_global=%0d ns", global_timeout_ns),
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
        // LIM-16: depois do MB_EXIT o firmware executa ebreak; o pino halt tem de subir
        for (int i = 0; i < 200 && !halt_seen; i++) begin
            agent_cfg.vif.wait_clks(1);
            if (agent_cfg.vif.halt === 1'b1) halt_seen = 1;
        end
        if (!halt_seen)
            `uvm_error("TEST_HALT", "o pino halt nao subiu em 200 ciclos depois do MB_EXIT")
        phase.phase_done.set_drain_time(this, 1000ns);
        phase.drop_objection(this);
    endtask

    function void check_phase(uvm_phase phase);
        int unsigned n_disc = env.agent.mon.n_reset_discard;
        int unsigned n_mid  = (env.agent.drv != null) ? env.agent.drv.n_reset_mid : 0;
        // cada job entregue pelo driver tem de ter sido comparado, menos os
        // interrompidos por reset (CEN-09), que o monitor descarta
        if (env.scoreboard.n_jobs + n_disc != mm_base_seq::n_sent)
            `uvm_error("TEST_JOBS", $sformatf("%0d jobs entregues ao DUT, %0d comparados no scoreboard e %0d descartados por reset",
                                              mm_base_seq::n_sent, env.scoreboard.n_jobs, n_disc))
        if (n_disc != n_mid)
            `uvm_error("TEST_RESET", $sformatf("%0d resets no meio do job (driver) e %0d jobs descartados (monitor)",
                                               n_mid, n_disc))
        // LIM-01: assercoes do RTL entram no veredito
        if (agent_cfg.vif.rtl_assert_fail != 0)
            `uvm_error("RTL_ASSERT", $sformatf("%0d falhas das assercoes do dma_assert (H1-H6); veja os $error no log",
                                               agent_cfg.vif.rtl_assert_fail))
        // LIM-05: protocolo AXI
        if (agent_cfg.vif.axi_violations != 0)
            `uvm_error("AXI_PROTO", $sformatf("%0d violacoes de protocolo AXI nos axi_checker do top_tb",
                                              agent_cfg.vif.axi_violations))
    endfunction

    function void print_verdict();
        uvm_report_server rs = uvm_report_server::get_server();
        int n_err   = rs.get_severity_count(UVM_ERROR);
        int n_fatal = rs.get_severity_count(UVM_FATAL);
        bit pass    = (n_err == 0) && (n_fatal == 0) && (env != null) && (env.scoreboard.n_jobs > 0);
        if (verdict_done) return;
        verdict_done = 1;
        $display("==== TEST %s ====  %s  seed=%0d  UVM_ERROR=%0d  UVM_FATAL=%0d  jobs=%0d  stall=%0d",
                 pass ? "PASS" : "FAIL", get_type_name(), seed, n_err, n_fatal,
                 (env != null) ? env.scoreboard.n_jobs : 0, agent_cfg != null ? agent_cfg.stall : 0);
    endfunction

    function void report_phase(uvm_phase phase);
        print_verdict();
    endfunction

    // uvm_fatal encerra sem passar pelo report_phase: o veredito sai aqui
    function void pre_abort();
        print_verdict();
    endfunction

endclass
