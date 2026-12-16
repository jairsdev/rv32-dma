// Pacote do agente (camada de baixo: mm_agent_pkg -> mm_env_pkg -> mm_test_pkg)
package mm_agent_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mailbox_pkg::*;

    `include "mm_defs.sv"
    `include "mm_agent_cfg.sv"
    `include "mm_job_item.sv"
    `include "mm_obs_item.sv"
    `include "mm_sequencer.sv"
    `include "mm_driver.sv"
    `include "mm_monitor.sv"
    `include "mm_agent.sv"
    `include "mm_seq_lib.sv"
endpackage
