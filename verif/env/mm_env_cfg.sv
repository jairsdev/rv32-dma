// Configuracao do env (plano, secao 7.10)
class mm_env_cfg extends uvm_object;
    `uvm_object_utils(mm_env_cfg)

    mm_agent_cfg  agent_cfg;
    bit           cov_enable = 0;     // +COV

    function new(string name = "mm_env_cfg");
        super.new(name);
    endfunction
endclass
