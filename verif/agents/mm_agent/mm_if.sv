// Interface do ambiente com o DUT (plano, secao 7.1).
// Sinais: clk (do top_tb), rst_n (dirigido pelo driver) e irq (saida do DUT).
// O backdoor fica restrito as memorias: IMEM (carga do firmware) e DMEM
// (A, B, C e a caixa de correio). Nenhuma tarefa toca nos registradores do DMA.
`include "top_tb_paths.svh"

interface mm_if (input logic clk);

    localparam int unsigned DMEM_WORDS = 16384;
    localparam bit [31:0]   DMEM_BASE  = 32'h1000_0000;

    logic rst_n = 1'b0;
    logic irq;

    clocking drv_cb @(posedge clk);
        output rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        input irq;
    endclocking

    // Firmware na IMEM
    task automatic imem_load(string file);
        $readmemh(file, `MM_IMEM);
    endtask

    // Zera a DMEM inteira
    task automatic dmem_clear();
        for (int i = 0; i < DMEM_WORDS; i++)
            `MM_DMEM[i] = 32'h0;
    endtask

    // Uma palavra da DMEM, pelo endereco do barramento (0x1000_0000 ...)
    task automatic dmem_write(bit [31:0] addr, bit [31:0] data);
        `MM_DMEM[(addr - DMEM_BASE) >> 2] = data;
    endtask

    function automatic bit [31:0] dmem_read(bit [31:0] addr);
        return `MM_DMEM[(addr - DMEM_BASE) >> 2];
    endfunction

    task automatic wait_clks(int n);
        repeat (n) @(posedge clk);
    endtask

endinterface
