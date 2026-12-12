// Configuracao do agente (plano, secao 7.2)
class mm_agent_cfg extends uvm_object;
    `uvm_object_utils(mm_agent_cfg)

    virtual mm_if            vif;
    uvm_active_passive_enum  is_active  = UVM_ACTIVE;
    int unsigned             array_size = 4;        // T
    int unsigned             pingpong   = 1;
    string                   fw_hex     = "../build/fw/firmware.hex";   // +FW_HEX=
    // Limite por job, em ciclos (+JOB_TIMEOUT=). O plano sugeria 200 000; o
    // 64x64x64 do mm_edge_dims_test passa de 170 000 ciclos com T = 4, entao o
    // padrao tem folga.
    int unsigned             job_timeout_cycles = 1_000_000;
    int unsigned             poll_period        = 16;   // ciclos entre leituras da caixa

    function new(string name = "mm_agent_cfg");
        super.new(name);
    endfunction

    function string convert2string();
        return $sformatf("T=%0d PINGPONG=%0d fw_hex=%s job_timeout=%0d poll=%0d %s",
                         array_size, pingpong, fw_hex, job_timeout_cycles, poll_period,
                         is_active == UVM_ACTIVE ? "ACTIVE" : "PASSIVE");
    endfunction
endclass
