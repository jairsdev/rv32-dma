// Configuracao do agente (plano, secao 7.2)
class mm_agent_cfg extends uvm_object;
    `uvm_object_utils(mm_agent_cfg)

    virtual mm_if            vif;
    uvm_active_passive_enum  is_active  = UVM_ACTIVE;
    int unsigned             array_size = 4;        // T
    int unsigned             pingpong   = 1;
    string                   fw_hex     = "../build/fw/firmware.hex";   // +FW_HEX=
    bit                      stall      = 0;        // +STALL: backpressure no M1 e na S0 (top.v, MM_STALL)

    // Limite por job, em ciclos. 0 (padrao) = automatico: job_timeout(m, n, k)
    // abaixo, proporcional ao teto de CYCLES do job. +JOB_TIMEOUT=<ciclos> fixa
    // um valor para todos os jobs.
    int unsigned             job_timeout_cycles = 0;
    int unsigned             poll_period        = 16;   // ciclos entre leituras da caixa

    // Teto de CYCLES de um job sem erro (plano, secao 11.3; LIM-06):
    //   teto = CYC_COMPUTE + (cyc_kr_x10 / 10) * (w_rd + w_wr) + cyc_k0
    //   w_rd = ceil(M/T) * ceil(N/T) * ceil(K/T) * 2 * T * ceil(T/4)   (palavras de A e B)
    //   w_wr = M * N                                                  (palavras de C)
    // Constantes calibradas no experimento E3 (fechamento_lacunas.md): pior
    // (CYCLES - CYC_COMPUTE) / (w_rd + w_wr) medido nas 6 configuracoes, com e
    // sem +STALL, vezes 2 de margem.
    int unsigned             cyc_kr_x10      = 140;
    int unsigned             cyc_k0          = 400;
    int unsigned             cyc_bound_scale = 100;   // +CYC_BOUND_SCALE (%), so para o autoteste

    function new(string name = "mm_agent_cfg");
        super.new(name);
    endfunction

    // CYC_COMPUTE de um job sem erro: ceil(M/T) * ceil(N/T) * ceil(K/T) * (3T - 1)
    function int unsigned cyc_compute(int unsigned m, int unsigned n, int unsigned k);
        return mm_cdiv(m, array_size) * mm_cdiv(n, array_size) * mm_cdiv(k, array_size) * (3 * array_size - 1);
    endfunction

    // Palavras de A e B lidas pelo DMA (cada tile recarrega o bloco T x T de A e de B)
    function longint unsigned words_rd(int unsigned m, int unsigned n, int unsigned k);
        return longint'(mm_cdiv(m, array_size)) * mm_cdiv(n, array_size) * mm_cdiv(k, array_size)
               * 2 * array_size * mm_cdiv(array_size, 4);
    endfunction

    function longint unsigned cycles_bound(int unsigned m, int unsigned n, int unsigned k);
        longint unsigned b = cyc_compute(m, n, k)
                             + (longint'(cyc_kr_x10) * (words_rd(m, n, k) + longint'(m) * n)) / 10
                             + cyc_k0;
        return b * cyc_bound_scale / 100;
    endfunction

    // Timeout de um job: 4 vezes o teto de CYCLES (o firmware e o polling ficam
    // fora do CYCLES) mais 100 000 ciclos, ou o valor fixo de +JOB_TIMEOUT
    function int unsigned job_timeout(int unsigned m, int unsigned n, int unsigned k);
        longint unsigned b;
        if (job_timeout_cycles != 0) return job_timeout_cycles;
        b = 4 * (cyc_compute(m, n, k) + (longint'(cyc_kr_x10) * (words_rd(m, n, k) + longint'(m) * n)) / 10
                 + cyc_k0) + 100_000;
        return (b > 32'hFFFF_FFFF) ? 32'hFFFF_FFFF : int'(b);
    endfunction

    function string convert2string();
        return $sformatf("T=%0d PINGPONG=%0d fw_hex=%s job_timeout=%s poll=%0d stall=%0d cyc_kr=%0d.%0d cyc_k0=%0d %s",
                         array_size, pingpong, fw_hex,
                         job_timeout_cycles ? $sformatf("%0d", job_timeout_cycles) : "auto",
                         poll_period, stall, cyc_kr_x10 / 10, cyc_kr_x10 % 10, cyc_k0,
                         is_active == UVM_ACTIVE ? "ACTIVE" : "PASSIVE");
    endfunction
endclass
