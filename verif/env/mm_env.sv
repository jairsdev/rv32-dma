// Env (plano, secao 7.10): agente, reference model, scoreboard e cobertura,
// ligados so por TLM no connect_phase
class mm_env extends uvm_env;
    `uvm_component_utils(mm_env)

    mm_env_cfg     cfg;
    mm_agent       agent;
    mm_ref_model   ref_model;
    mm_scoreboard  scoreboard;
    mm_coverage    coverage;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(mm_env_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_env sem mm_env_cfg no config_db")
        uvm_config_db #(mm_agent_cfg)::set(this, "*", "cfg", cfg.agent_cfg);
        agent      = mm_agent::type_id::create("agent", this);
        ref_model  = mm_ref_model::type_id::create("ref_model", this);
        scoreboard = mm_scoreboard::type_id::create("scoreboard", this);
        if (cfg.cov_enable)
            coverage = mm_coverage::type_id::create("coverage", this);
    endfunction

    function void connect_phase(uvm_phase phase);
        agent.ap.connect(ref_model.analysis_export);
        agent.ap.connect(scoreboard.obs_fifo.analysis_export);
        ref_model.ap.connect(scoreboard.exp_fifo.analysis_export);
        if (cfg.cov_enable)
            agent.ap.connect(coverage.analysis_export);
    endfunction

endclass
