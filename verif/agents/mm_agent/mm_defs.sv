// Tipos e constantes comuns do ambiente (plano, secoes 5.2, 6 e 11)

// Mapa da DMEM visto pelo barramento
localparam bit [31:0] DMEM_BASE_A = 32'h1000_0000;
localparam bit [31:0] DMEM_END_A  = 32'h1001_0000;   // primeiro endereco fora dos 64 KiB
localparam bit [31:0] DATA_BASE_A = 32'h1000_0100;   // primeiro endereco depois da caixa
localparam int        DMEM_WORDS_N = 16384;

// Preenchimento de C antes do job (LIM-02). Como int32 com sinal vale
// -976894523: |C| <= 64*128*128 = 2^20 com K <= 64, entao nunca e um resultado
// valido e um elemento nao escrito pelo DUT sempre diverge do esperado.
localparam bit [31:0] C_POISON   = 32'hC5C5_C5C5;
// Palavra logo depois de C (palavra-guarda)
localparam bit [31:0] GUARD_WORD = 32'hDEAD_BEEF;

// Defeito de configuracao colocado na caixa (CEN-01 a CEN-04)
typedef enum {
    INJ_NONE,
    INJ_DIM0_M, INJ_DIM0_N, INJ_DIM0_K,          // ERR_DIM   (1)
    INJ_MISAL_A, INJ_MISAL_B, INJ_MISAL_C,       // ERR_ALIGN (2)
    INJ_SLV_A, INJ_SLV_B,                        // ERR_READ  (3), SLVERR da DMEM
    INJ_DEC_A, INJ_DEC_B,                        // ERR_READ  (3), DECERR do xbar
    INJ_SLV_A_PARTIAL,                           // ERR_READ  (3), A comeca na DMEM e sai dela
    INJ_SLV_C, INJ_DEC_C,                        // ERR_WRITE (4)
    INJ_DIM0_MISAL,                              // prioridade: dimensao 0 e desalinhado -> ERR_DIM
    INJ_READ_WRITE                               // prioridade: A e C invalidos -> ERR_READ
} mm_inj_e;

// Desfecho de um job
typedef enum {OC_OK, OC_ERR_DIM, OC_ERR_ALIGN, OC_ERR_READ, OC_ERR_WRITE, OC_ABORT} mm_outcome_e;

// Uma palavra da DMEM que mudou durante o job (monitor -> scoreboard)
typedef struct {
    bit [31:0]   addr;
    logic [31:0] val0;     // antes do job
    logic [31:0] val1;     // depois do job
} mm_mem_diff_t;

// Regiao [lo, hi) da DMEM onde o job pode escrever (ref model -> scoreboard, LIM-04)
typedef struct {
    bit [31:0] lo;
    bit [31:0] hi;
    string     name;
} mm_region_t;

// Endereco dentro dos 64 KiB da DMEM
function automatic bit mm_in_dmem(bit [31:0] addr);
    return addr >= DMEM_BASE_A && addr < DMEM_END_A;
endfunction

// Regiao [base, base + bytes) inteira dentro da DMEM (bytes = 0: vazia, vale 1)
function automatic bit mm_region_in_dmem(bit [31:0] base, longint unsigned bytes);
    if (bytes == 0) return 1;
    return base >= DMEM_BASE_A && (longint'(base) + bytes) <= longint'(DMEM_END_A);
endfunction

// Endereco que o xbar entrega a S0 (prefixo 0x1); o axi_mem_ctrl responde
// SLVERR se addr[27:16] != 0 (MAS 12.2)
function automatic bit mm_is_slverr(bit [31:0] addr);
    return addr[31:28] == 4'h1 && addr[27:16] != 0;
endfunction

// Stride em bytes de uma linha int8 com C colunas (README 3.3)
function automatic int unsigned mm_stride8(int unsigned cols);
    return (cols + 3) / 4 * 4;
endfunction

// Teto ceil(x / y)
function automatic int unsigned mm_cdiv(int unsigned x, int unsigned y);
    return (x + y - 1) / y;
endfunction
