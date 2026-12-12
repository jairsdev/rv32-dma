// Pacote do env (importa o do agente)
package mm_env_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mailbox_pkg::*;
    import mm_agent_pkg::*;

    `include "mm_env_cfg.sv"
    `include "mm_ref_model.sv"
    `include "mm_scoreboard.sv"
    `include "mm_coverage.sv"
    `include "mm_env.sv"
endpackage
