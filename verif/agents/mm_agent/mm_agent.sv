// Agente (plano, secao 7.6): monitor sempre; sequencer e driver se UVM_ACTIVE
class mm_agent extends uvm_agent;
    `uvm_component_utils(mm_agent)

    mm_agent_cfg                      cfg;
    mm_sequencer                      sqr;
    mm_driver                         drv;
    mm_monitor                        mon;
    uvm_analysis_port #(mm_obs_item)  ap;

    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db #(mm_agent_cfg)::get(this, "", "cfg", cfg))
            `uvm_fatal("NOCFG", "mm_agent sem mm_agent_cfg no config_db")
        if (cfg.vif == null)
            `uvm_fatal("NOVIF", "mm_agent_cfg sem virtual interface")
        // os filhos (e as sequences, pelo sequencer) acham o cfg pelo config_db
        uvm_config_db #(mm_agent_cfg)::set(this, "*", "cfg", cfg);
        mon = mm_monitor::type_id::create("mon", this);
        if (cfg.is_active == UVM_ACTIVE) begin
            sqr = mm_sequencer::type_id::create("sqr", this);
            drv = mm_driver::type_id::create("drv", this);
        end
    endfunction

    function void connect_phase(uvm_phase phase);
        ap = mon.ap;
        if (cfg.is_active == UVM_ACTIVE)
            drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction

endclass
