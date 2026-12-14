// Testes (plano, secao 10). Cada um so escolhe as sequences; o resto vem do mm_base_test.

// Caminho completo com o caso 3 (6x5x7): sequence -> driver -> DUT -> monitor -> scoreboard
class mm_smoke_test extends mm_base_test;
    `uvm_component_utils(mm_smoke_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction

    class smoke_seq extends mm_base_seq;
        function new(string name = "smoke_seq"); super.new(name); endfunction
        task body();
            send_job(6, 7, 5, F_IRQ, RANDOM);
        endtask
    endclass

    task main_seq();
        smoke_seq s = new("smoke");
        s.start(env.agent.sqr);
    endtask
endclass

// Casos do golden model (README 8) e 16x16x16
class mm_cases_test extends mm_base_test;
    `uvm_component_utils(mm_cases_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_case_seq s = mm_case_seq::type_id::create("cases");
        s.start(env.agent.sqr);
    endtask
endclass

// Dimensoes de borda e tiling, inclusive 64
class mm_edge_dims_test extends mm_base_test;
    `uvm_component_utils(mm_edge_dims_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_edge_dims_seq s = mm_edge_dims_seq::type_id::create("edge");
        s.start(env.agent.sqr);
    endtask
endclass

// Todos os pares de categoria de dimensao (M x K e N x K), inclusive > 32
class mm_dim_cross_test extends mm_base_test;
    `uvm_component_utils(mm_dim_cross_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_dim_cross_seq s = mm_dim_cross_seq::type_id::create("dim_cross");
        s.start(env.agent.sqr);
    endtask
endclass

// Valores: extremos, zeros, uns, identidade, sinais alternados, pequenos, so negativos
class mm_data_test extends mm_base_test;
    `uvm_component_utils(mm_data_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_data_seq s = mm_data_seq::type_id::create("data");
        s.start(env.agent.sqr);
    endtask
endclass

// Modos de espera do firmware: wfi, polling e disputa da DMEM
class mm_wait_modes_test extends mm_base_test;
    `uvm_component_utils(mm_wait_modes_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_wait_mode_seq s = mm_wait_mode_seq::type_id::create("wait_modes");
        s.start(env.agent.sqr);
    endtask
endclass

// Aleatorio reprodutivel pela semente (-svseed), NUM_JOBS jobs, dimensoes ate 64
// e enderecos aleatorios (LIM-12, LIM-18)
class mm_rand_test extends mm_base_test;
    `uvm_component_utils(mm_rand_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_rand_seq s = mm_rand_seq::type_id::create("rand");
        s.num_jobs = num_jobs;
        `uvm_info("TEST", $sformatf("mm_rand_test: %0d jobs, seed %0d", num_jobs, seed), UVM_LOW)
        s.start(env.agent.sqr);
    endtask
endclass

// Pares de categoria M x N com K variado (LIM-21)
class mm_dim_mn_test extends mm_base_test;
    `uvm_component_utils(mm_dim_mn_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_dim_mn_seq s = mm_dim_mn_seq::type_id::create("dim_mn");
        s.start(env.agent.sqr);
    endtask
endclass

// Mapa de enderecos (LIM-12, CEN-10): limites da DMEM, contiguidade, 4 KiB, aleatorio
class mm_addr_test extends mm_base_test;
    `uvm_component_utils(mm_addr_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_addr_seq s = mm_addr_seq::type_id::create("addr");
        s.start(env.agent.sqr);
    endtask
endclass

// Erros ERR_CODE 1-4 e prioridades, cada um seguido de um job valido (CEN-01..04, 06)
class mm_err_test extends mm_base_test;
    `uvm_component_utils(mm_err_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_err_seq s = mm_err_seq::type_id::create("err");
        s.start(env.agent.sqr);
    endtask
endclass

// SOFT_RESET em varios instantes (CEN-07)
class mm_soft_reset_test extends mm_base_test;
    `uvm_component_utils(mm_soft_reset_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_soft_reset_seq s = mm_soft_reset_seq::type_id::create("soft_reset");
        s.start(env.agent.sqr);
    endtask
endclass

// Escritas em ADDR_A, DIM_M e START com BUSY = 1 (CEN-08)
class mm_busy_wr_test extends mm_base_test;
    `uvm_component_utils(mm_busy_wr_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_busy_wr_seq s = mm_busy_wr_seq::type_id::create("busy_wr");
        s.start(env.agent.sqr);
    endtask
endclass

// Reset no meio do job e entre jobs (CEN-09, LIM-15)
class mm_reset_test extends mm_base_test;
    `uvm_component_utils(mm_reset_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_reset_seq s = mm_reset_seq::type_id::create("reset");
        s.start(env.agent.sqr);
    endtask
endclass

// Aleatorio com todos os desfechos (OK, erros, aborto, BUSY_WR, resets), NUM_JOBS jobs
class mm_rand_full_test extends mm_base_test;
    `uvm_component_utils(mm_rand_full_test)
    function new(string name, uvm_component parent); super.new(name, parent); endfunction
    task main_seq();
        mm_rand_full_seq s = mm_rand_full_seq::type_id::create("rand_full");
        s.num_jobs = num_jobs;
        `uvm_info("TEST", $sformatf("mm_rand_full_test: %0d jobs, seed %0d", num_jobs, seed), UVM_LOW)
        s.start(env.agent.sqr);
    endtask
endclass
