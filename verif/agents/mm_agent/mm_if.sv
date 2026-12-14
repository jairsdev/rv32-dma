// Interface do ambiente com o DUT (plano, secao 7.1).
// Sinais: clk (do top_tb), rst_n (dirigido pelo driver), irq e halt (saidas do
// DUT) e tres contadores preenchidos pelo top_tb por referencia hierarquica
// (LIM-01, LIM-05, cg_bus): falhas das assercoes do RTL, violacoes dos
// axi_checker e ciclos de disputa CPU x DMA na DMEM.
// O backdoor fica restrito as memorias: IMEM (carga do firmware) e DMEM
// (A, B, C e a caixa de correio). Nenhuma tarefa toca nos registradores do DMA.
`include "top_tb_paths.svh"

interface mm_if (input logic clk);

    localparam int unsigned DMEM_WORDS = 16384;
    localparam bit [31:0]   DMEM_BASE  = 32'h1000_0000;

    logic        rst_n = 1'b0;
    logic        irq;
    logic        halt;
    int unsigned rtl_assert_fail;     // n_fail do dma_assert (H1-H6)
    int unsigned axi_violations;      // soma das violations dos axi_checker do top_tb
    int unsigned contention_cycles;   // ciclos com CPU e DMA pedindo a DMEM ao mesmo tempo

    clocking drv_cb @(posedge clk);
        output rst_n;
    endclocking

    clocking mon_cb @(posedge clk);
        input irq;
        input halt;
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

    // Escrita em 4 estados: so o autoteste MM_ENV_CHECK_X usa (X na DMEM)
    task automatic dmem_write4(bit [31:0] addr, logic [31:0] data);
        `MM_DMEM[(addr - DMEM_BASE) >> 2] = data;
    endtask

    // Leitura em 2 estados: so para o polling da caixa (X/Z viram 0)
    function automatic bit [31:0] dmem_read(bit [31:0] addr);
        return `MM_DMEM[(addr - DMEM_BASE) >> 2];
    endfunction

    // Leitura em 4 estados (LIM-03): preserva X/Z para o monitor conferir
    function automatic logic [31:0] dmem_read4(bit [31:0] addr);
        return `MM_DMEM[(addr - DMEM_BASE) >> 2];
    endfunction

    // Copia da DMEM inteira, em 4 estados (LIM-04)
    function automatic void dmem_snapshot(ref logic [31:0] s[]);
        s = new[DMEM_WORDS];
        for (int i = 0; i < DMEM_WORDS; i++)
            s[i] = `MM_DMEM[i];
    endfunction

    task automatic wait_clks(int n);
        repeat (n) @(posedge clk);
    endtask

endinterface
