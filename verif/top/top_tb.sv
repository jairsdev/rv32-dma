`timescale 1ns/1ps

// Topo da simulacao UVM (plano, secao 7.11): clock, DUT, interface e run_test().
// T e PINGPONG vem de -define T=... -define PP=... (sim/Makefile).
// Os caminhos para dentro do DUT ficam em top_tb_paths.svh (usados pelo mm_if).
`include "top_tb_paths.svh"

`ifndef T
  `define T 4
`endif
`ifndef PP
  `define PP 1
`endif

module top_tb;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mm_test_pkg::*;

    logic clk = 1'b0;
    always #5 clk = ~clk;       // 100 MHz

    mm_if vif (clk);

    wire irq, halt;
    assign vif.irq = irq;

    top #(
        .ARRAY_SIZE (`T),
        .PINGPONG   (`PP)
    ) u_dut (
        .clk   (clk),
        .rst_n (vif.rst_n),
        .irq   (irq),
        .halt  (halt)
    );

    initial begin
        uvm_config_db #(virtual mm_if)::set(null, "uvm_test_top", "vif", vif);
        uvm_config_db #(int)::set(null, "uvm_test_top", "array_size", `T);
        uvm_config_db #(int)::set(null, "uvm_test_top", "pingpong", `PP);
        if ($test$plusargs("SHM")) begin
            $shm_open("waves.shm");
            $shm_probe(top_tb, "AS");
        end
        run_test();
    end

endmodule
