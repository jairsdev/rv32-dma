// Pacote dos testes (importa o do env)
package mm_test_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mailbox_pkg::*;
    import mm_agent_pkg::*;
    import mm_env_pkg::*;

    `include "mm_base_test.sv"
    `include "mm_tests.sv"
    `include "mm_golden.sv"
endpackage
