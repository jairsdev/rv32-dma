// Caminhos hierarquicos das memorias do DUT (plano de verificacao, secao 2).
// Sao os unicos caminhos para dentro do top.v que o ambiente usa, e so
// aparecem aqui, no top_tb.sv e no mm_if.sv (VREQ-14).
`ifndef TOP_TB_PATHS_SVH
`define TOP_TB_PATHS_SVH

`define MM_DMEM  top_tb.u_dut.u_mem.u_ram.mem   // reg [31:0] mem [0:16383], indice = addr[15:2]
`define MM_IMEM  top_tb.u_dut.u_imem.mem        // reg [31:0] mem [0:16383], firmware

`endif
