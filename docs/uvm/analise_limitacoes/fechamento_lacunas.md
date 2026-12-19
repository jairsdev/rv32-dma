# Fechamento das lacunas da verificação UVM

| Item | Valor |
|---|---|
| Data | 14/12/2026 |
| Origem | [Relatório de limitações](relatorio_limitacoes_verificacao.md) (LIM-01 a LIM-29, CEN-01 a CEN-13, seções 4, 7, 8 e 9) |
| Descrição do comportamento | [Plano de verificação v0.2](../plano_verificacao_uvm.md): este documento só aponta para as seções do plano, não as substitui |
| Ambiente de execução | WSL `cademics-novo`, Xcelium 24.09 e IMC 24.09 (U19) |
| Evidência final | `make -C sim full NEW_SEEDS=5` → `sim/logs/full.log` (gerado na execução, não versionado) |

---

## 1. Critério de fechamento

Um item só está **fechado** quando atende a todos os critérios que se aplicam a ele:

| Critério | Evidência exigida |
|---|---|
| **I** Implementado | Arquivo e trecho da mudança (plano §19) |
| **E** Exercitado | Teste da regressão em PASS nas 6 configurações (`sim/logs/regress.log`) |
| **M** Medido | Bin, cross ou métrica de código coberto, visível no IMC (`make -C sim cov CFG=union`) |
| **A** Autotestado | Linha OK em `sim/logs/envcheck/envcheck.log`, para toda checagem nova |
| **D** Documentado | Seção do plano v0.2 + linha no §19 do plano |

Portões finais: plano §16 (1–8). Os portões 1–6 são conferidos automaticamente pelo `make -C sim full`.

---

## 2. Experimentos de base (E0–E4)

| ID | Experimento | Resultado | Usado em |
|---|---|---|---|
| E0 | Linha de base: regressão v0.1 (T = 4, PP = 1) e cópia da árvore em `build/e0_snapshot/` | 17/17 PASS, 180/180 bins. A cópia é a referência do portão 8 (comparação de arquivos, seção 9) | Não regressão; portão 8 |
| E1 | Formato do `$error` procedural no Xcelium 24.09 | Sai como `xmsim: *E,ERRSEV` no log; o código de saída do `xrun` e a contagem `UVM_ERROR` não mudam. Por isso a varredura do log no Makefile (U17) | `RTL_PAT` do `sim/Makefile` |
| E2 | Cobertura de código na documentação instalada | `-covfile` com `select_coverage`/`deselect_coverage`; `merge -initial_model union_all` para unir bases com parâmetros diferentes; o `report_metrics` só gera HTML/JSON, então o texto vem do `report` legado (U26). Prévia com 2 testes: bloco 92,8 %, expressão 85,5 %, estados 98,2 %, transições 90,5 % | `cov_code.ccf`, `imc_*.tcl` |
| E3 | Duração por configuração e calibração do teto de `CYCLES` | Ver seção 6 | `Kr`, `K0`, `job_timeout`, `GLOBAL_TIMEOUT_NS` |
| E4 | TBs do sistema no Xcelium (sem iverilog no WSL) | `make tb_top SIM=xcelium`: 6/6 PASS; `make tb_fw SIM=xcelium`: 12/12 PASS. Repetido no fluxo final depois do `ifdef MM_STALL` (seção 8) | Não regressão do RTL |

---

## 3. Matriz de fechamento: lacunas (relatório §3)

Seções citadas são do [plano v0.2](../plano_verificacao_uvm.md). Os casos do `envcheck` estão no plano §13.3.

| ID | Lacuna | Decisão | Critérios | I (plano §19) | E | M | A | D | Estado |
|---|---|---|---|---|---|---|---|---|---|
| LIM-01 | Assertions do RTL fora do veredito | U17 | I E A D | `top_tb.sv` (`n_fail`), `mm_base_test.sv` (`RTL_ASSERT`), `Makefile` (`RTL_PAT`) | Toda a regressão: coluna `RTL_CHECK` = 0 | — | `assert` | §11.4, §14.3 | Fechado |
| LIM-02 | C zerada antes do job | U20 | I E A D | `mm_defs.sv` (`C_POISON`), `mm_driver.sv`, `mm_scoreboard.sv` (`SB_C_UNWRITTEN`) | Toda a regressão | — | `short_m`, `shift_c` | §11.4, §11.5 | Fechado |
| LIM-03 | DMEM lida em 2 estados | — | I E A D | `mm_if.sv` (`dmem_read4`), `mm_monitor.sv`, `SB_X` | Toda a regressão | — | `x` | §7.1, §7.5, §11.4 | Fechado |
| LIM-04 | Escrita fora de C só na palavra seguinte | — | I E A D | Snapshot da DMEM (`mm_monitor.sv`), regiões permitidas (`mm_ref_model.sv`), `SB_MEM` | Toda a regressão | — | `write_out`, `shift_c` | §7.5, §11.2, §11.4 | Fechado |
| LIM-05 | Sem checagem AXI nem backpressure | U10 | I E A D | `top_tb.sv` (6 `axi_checker`), `top.v` (`MM_STALL`), `AXI_PROTO` | Runs `+STALL` em todas as configurações; `AXI_PROTO` = 0 | `cg_bus.x_stall_wait` | `axi` | §7.11, §7.12 | Fechado |
| LIM-06 | `CYCLES`/`MB_WAIT_COUNT` sem esperado | U14 | I E A D | `mm_agent_cfg.sv` (teto), `mm_scoreboard.sv` (`SB_CYCLES`, `SB_WAIT`, `SB_SCRATCH`) | Toda a regressão | — | `cycles`, `scratch` | §11.3, §11.5 | Fechado |
| LIM-07 | Ref model só com sucesso | — | I E M D | `mm_ref_model.sv` (`classify`), `SB_OUTCOME` | `mm_err_test`, `mm_soft_reset_test`, `mm_busy_wr_test`, `mm_rand_full_test` | `cg_outcome.cp_outcome`, `x_outcome_wait` | (`w1c_err`, `busy_rb`) | §11.2 | Fechado |
| LIM-08 | Um só tipo de falha injetada | U13 (sem falha nova no RTL) | D | Limitação aceita; detecção de erro de endereço e de escrita fora de C provada por firmware com defeito | — | — | `write_out`, `shift_c`, `short_m` | §13.3, U13 | Fechado (aceito) |
| LIM-09 | Checagens do §13.2 sem registro | U18 | E D | `envcheck.list`, `envcheck.sh`, `make envcheck` | `sim/logs/envcheck/envcheck.log` versionado | — | 15/15 OK | §13.3 | Fechado |
| LIM-10 | `SB_ORDER` não interrompe | — | I E A D | `return` depois de `SB_ORDER` (`mm_scoreboard.sv`) | Toda a regressão | — | `order` (sem `SB_C`) | §11.4 | Fechado |
| LIM-11 | Polling a cada 16 ciclos | — | D + medição | Monitor imprime a menor duração de job | Ver seção 6 | — | — | §7.5 | Fechado |
| LIM-12 | Endereços fixos | — | I E M D | `mm_job_item.sv` (`c_addr_valid`) | `mm_addr_test`, `mm_dim_mn_test`, aleatórios | `cg_addr` | — | §6.1, §12.5 | Fechado |
| LIM-13 | Códigos de erro fora do UVM | U7 | I E M D | `mm_driver.sv` (`inj`), `mm_ref_model.sv` | `mm_err_test`, `mm_rand_full_test` | `cg_outcome.cp_cause`, `cp_outcome` | — | §9, §11.2 | Fechado |
| LIM-14 | `SOFT_RESET` e `F_BUSY_WR` sem uso | U7, U24 | I E M D | `mm_seq_lib.sv`, `mm_monitor.sv` (`MB_BUSY_STATUS`, `MB_RB_*`), `SB_BUSY` | `mm_soft_reset_test`, `mm_busy_wr_test` | `cg_outcome.x_sr`, `cp_busy_wait` | `busy_rb` | §9, §11.4 | Fechado |
| LIM-15 | Reset só antes do 1º job | U7, U23 | I E M D | `mm_driver.sv` (reset no meio do job), `mm_monitor.sv` (descarte) | `mm_reset_test`, `mm_rand_full_test` | `cg_seq.cp_ok_after.PREV_RESET` | — | §7.4, §7.5, §10 | Fechado |
| LIM-16 | `halt` não observado | — | I E A D | `mm_if.sv`, `top_tb.sv`, `SB_HALT`, `TEST_HALT` | Toda a regressão | — | `halt` | §11.4 | Fechado |
| LIM-17 | Dimensões > 64 | U11 (fora: requisito 1–64) | D | Exclusão registrada (CEN-13) | — | — | — | §1.3, U11 | Fechado (fora do escopo) |
| LIM-18 | Aleatório até 32 | U11 | I E M D | `c_dims_range [1:64]` | `mm_rand_test`, `mm_rand_full_test` | `cp_m/n/k.big`, `cp_tiles_max` | — | §6.1 | Fechado |
| LIM-19 | Só seeds fixas | U16 | I E D | `NEW_SEEDS` no `Makefile` | Seeds novas no `regress.log` | — | — | §10, §14.2 | Fechado |
| LIM-20 | Eixos sem covergroup | — | I M D | `cg_addr`, `cg_outcome`, `cg_seq`, `cg_bus`, bins `max`, `x_rem_edge`; bancos pela FSM do `dma_bank_ctrl` | — | 100 % ou lacuna aceita | — | §12 | Fechado |
| LIM-21 | Sem cross M×N e restos | — | I E M D | `x_m_n`, `x_rem_edge` | `mm_dim_mn_test` | `cg_dims.x_m_n`, `x_rem_edge` | — | §12.1 | Fechado |
| LIM-22 | `x_flags_irq`/`cp_irq_seen` redundantes | U28 | I M D | Removidos; `cp_wfi_count` | — | `cg_mode.cp_wfi_count` | — | §12.3 | Fechado |
| LIM-23 | Bins largos, `at_least` 1 | — | I M D | `max` em `cp_tiles`, `cp_kblocks`, `cp_c_mag`; `at_least = 2` nos restos | `mm_data_test` (`MIN_ALL`) | `cp_c_mag.max` | — | §12.1, §12.2 | Fechado |
| LIM-24 | Cobertura de código nunca medida | U12, U27, U29 | I M D | `cov_code.ccf`, `imc_*.tcl`, `cov_check.py`, `cov_accepted.txt` | — | Seção 7 | — | §12.8, §12.9 | Fechado |
| LIM-25 | Só T = 4, PP = 1 | U9 | I E M D | `Makefile` (`CFG`, `regress_all`) | 6 configurações | Por configuração (seção 8) | — | §14.2 | Fechado |
| LIM-26 | Plano desatualizado | — | D | Plano v0.2, histórico, §19 | — | — | — | Histórico, §19 | Fechado |
| LIM-27 | VREQ-17 inexercitável | — | D | VREQ-17 reescrita | `mm_data_test` | `cp_c_mag.max` | — | §3 | Fechado |
| LIM-28 | §13.2 contradiz o código | — | D | Texto corrigido | — | — | `dmem_a` (PASS) | §13.2 | Fechado |
| LIM-29 | Questão ao professor sem resposta | U15 (aceita) | D | Resposta registrada | — | — | — | §18.2 | Fechado |

## 4. Matriz de fechamento: cenários (relatório §5)

| ID | Cenário | Teste | Cobertura | Estado |
|---|---|---|---|---|
| CEN-01 | Dimensão 0 → `ERR_CODE = 1` | `mm_err_test` (`DIM0_M/N/K`, `DIM0_MISAL`) | `cp_cause`, `cp_outcome.OC_ERR_DIM` | Fechado |
| CEN-02 | Desalinhado → 2 | `mm_err_test` (`MISAL_A/B/C`) | `cp_outcome.OC_ERR_ALIGN` | Fechado |
| CEN-03 | SLVERR na leitura → 3 | `mm_err_test` (`SLV_A`, `SLV_B`, `SLV_A_PARTIAL`) | `cp_cause` | Fechado |
| CEN-04 | DECERR → 3/4 | `mm_err_test` (`DEC_A/B/C`, `SLV_C`, `READ_WRITE`) | `cp_outcome.OC_ERR_WRITE` | Fechado |
| CEN-05 | DMA em `0x4xxx_xxxx` | — | — | **Fora do escopo** (U8): constraint impede, `envlint` confere |
| CEN-06 | Erro seguido de job válido | `mm_err_test` | `cg_seq.cp_ok_after.PREV_ERR` | Fechado |
| CEN-07 | `SOFT_RESET` em vários pontos | `mm_soft_reset_test` | `x_sr` (`done,zero` em T = 8 aceito, U29) | Fechado |
| CEN-08 | Escritas com `BUSY = 1` | `mm_busy_wr_test` | `cp_busy_wait` | Fechado |
| CEN-09 | Reset no meio do job | `mm_reset_test` | `cp_ok_after.PREV_RESET` | Fechado |
| CEN-10 | Endereços e adjacência | `mm_addr_test` | `cg_addr` | Fechado |
| CEN-11 | PP = 0 e T ≠ 4 | `regress_all` (6 configurações) | Por configuração; FSM do `dma_bank_ctrl` | Fechado |
| CEN-12 | Latência e ready variáveis | Runs `+STALL` | `cg_bus.x_stall_wait` | Fechado |
| CEN-13 | Dimensões > 64 | — | — | **Fora do escopo** (U11) |

## 5. Divergências, mudanças pedidas e questões (relatório §4, §7, §8, §9)

**§4, divergências entre plano e código (todas resolvidas no plano v0.2):**

| Divergência | Resolução |
|---|---|
| §6.1 `data_mode`: 7 × 8 modos | Plano §6.1 lista os 9 modos (com `NEGATIVE` e `MIN_ALL`) |
| §7.2 `job_timeout_cycles` | Timeout automático por job (U25), plano §7.2 e §11.5 |
| §10 testes | Plano §10 com os 15 testes e as contagens medidas |
| §10 `mm_data_test` 15 × 18 jobs | 21 jobs na v0.2 (com `MIN_ALL`), plano §10 |
| §12.1 `big` | Plano §12.1: `[33:64]` |
| §12.3 `cg_mode` | Reescrito (LIM-22), plano §12.3 |
| §12.4 comando do IMC | Plano §12.4 e §14.2 (`imc_merge.tcl`, `imc_union.tcl`, `imc_reports.tcl`) |
| §13.2 teste do driver | Corrigido (LIM-28) |
| Histórico | v0.2 |

**§7, mudanças no plano:** histórico (v0.2), §1.3 (escopo novo), §3 (VREQ-17, VREQ-32 a 47), §5.3/§11 (checagens novas), §6.1, §7.2, §10, §12, §13, §16 e §18.2: todas feitas; o plano §19.4 registra.

**§8, mudanças no ambiente:** cada linha corresponde a uma linha do plano §19.2/§19.3 (`mm_base_test`, `mm_if`, `mm_driver`, `mm_job_item`/sequences, `mm_monitor`, `mm_ref_model`, `mm_scoreboard`, `mm_coverage`, top de teste, `sim/`). A linha "RTL (`INJECT_BUG`) ou firmware" foi atendida por firmware com defeito (U13).

**§9, questões:**

| Questão | Decisão |
|---|---|
| Q1 erros, `SOFT_RESET`, `BUSY_WR`; CEN-05 | Entram no UVM (U7); CEN-05 fora (U8) |
| Q2 dimensões | 1–64 (U11) |
| Q3 configurações | As 6 (U9) |
| Q4 resposta do professor | Aceita (U15) |
| Q5 latência e ready | `axi_rand_stall` sob `MM_STALL`, `+STALL` (U10) |
| Q6 `third_party` | Fora da conta (U12) |
| Q7 meta de código | Bloco ≥ 95, expressão ≥ 90, estados 100, transições ≥ 90; toggle só reportado (U12); lacunas aceitas exatas (U29) |

---

## 6. Calibração e medições (E3, LIM-06, LIM-11)

Medido nos logs da regressão final (`sim/logs/<CFG>/*.log`): linhas `SB: maior uso do teto de CYCLES` (scoreboard) e `[MON] ... menor job` (monitor).

| Configuração | Maior uso do teto, sem `+STALL` | Maior uso do teto, com `+STALL` | Menor job (ciclos), sem / com `+STALL` |
|---|---|---|---|
| T2_PP0 | 50,6 % (57×26×1) | **70,5 %** (24×46×26: `CYCLES` = 160 705, teto = 228 004) | 416 / 448 |
| T2_PP1 | 36,3 % | 54,7 % | 416 / 448 |
| T4_PP0 | 42,7 % | 61,7 % | 416 / 448 |
| T4_PP1 | 30,1 % | 48,7 % | 416 / 448 |
| T8_PP0 | 23,5 % | 36,4 % | 416 / 448 |
| T8_PP1 | 17,1 % | 29,3 % | 416 / 448 |

(Dimensões no formato do log do scoreboard.)

- **Teto de `CYCLES`** (`Kr = 14,0`, `K0 = 400`, plano §11.3 e §11.5): nenhum job OK passou do teto. O pior caso usa 70,5 %, então a margem efetiva é de 1,42×, menor que os 2× da calibração inicial, feita antes de existirem os jobs aleatórios até 64 com `+STALL` em T = 2. Registrado no plano §11.5; as constantes não foram alteradas.
- **Teto como detector:** o caso `cycles` do `envcheck` (`+CYC_BOUND_SCALE=0`) prova que a checagem dispara.
- **LIM-11:** o menor job tem 416 ciclos (26 períodos de polling) em todas as configurações; nenhum job cabe entre duas leituras da caixa (plano §7.5).
- **Duração:** `regress_all` levou 427 s com as 6 configurações em paralelo (234 execuções); o fluxo completo levou 629 s. Duas execuções completas seguidas (14/12/2026, 13:07 e 13:19) deram os mesmos números de cobertura e o mesmo pior caso do teto.
- **Timeouts:** nenhum `MON_TIMEOUT`, `DRV_TIMEOUT` nem estouro de `GLOBAL_TIMEOUT_NS` na regressão.

---

## 7. Cobertura de código: análise dos itens descobertos (LIM-24)

União das 6 configurações (`sim/logs/cov/union/`, `make -C sim cov CFG=union`):

| Métrica | Resultado | Meta (U12) | Portão |
|---|---|---|---|
| Bloco | 95,79 % (1205/1258) | ≥ 95 % | Atingida |
| Expressão | 87,50 % (175/200) | ≥ 90 % | Não atingida, lacunas aceitas (U29): os 25 termos de `cov_accepted.txt` |
| Estados de FSM | 100 % (55/55) | 100 % | Atingida |
| Transições de FSM | 98,65 % (73/74) | ≥ 90 % | Atingida |
| Toggle | 89,67 % (17 114/19 086) | só reportado | — |

Classes do relatório §6.2: **inalcançável no top** (com justificativa), **alcançável** (vira estímulo) e **código morto ou redundante** (revisão do RTL, sem alteração, D7). Na v0.2 viraram estímulo os bins e blocos alcançáveis encontrados durante a implementação (`F_SOFT_RESET` 1×1×1 com atraso curto, 64³ com atraso 800, `F_BUSY_WR` com dimensões ≥ max(T, 4), endereços no fim da DMEM e cruzando 4 KiB, erros de leitura e escrita). Na regressão final **não sobrou nenhum item alcançável descoberto**.

### 7.1 Blocos (53 descobertos)

| Grupo | Instância: linhas | Blocos | Classe | Justificativa |
|---|---|---|---|---|
| Instruções que o firmware não usa | `u_cpu` 72–73 (`lbu`, `lhu`); `u_controller` 148 (`jalr`); `u_alu_controller` 21–23, 33–35 (`BLT`, `BGE`, `BLTU`, `SLTU`, `XOR`, `SRL/SRA`) e o `default` implícito do `case (funct3)`; `u_alu` 32, 35, 37, 38, 40, 43–45 (`SUB`, `XOR`, `SRL`, `SRA`, `SLTU`, `BLT`, `BGE`, `BLTU`) | 18 | Inalcançável no top | O firmware do sistema é fixo (`sw/firmware.s`, não muda na v0.2). Essas instruções são verificadas pelos TBs da CPU (`tb/unit_cpu`, programas 01–12) |
| Escrita parcial na DMEM | `u_mem.u_ram` 55–58 (`else` implícito de cada byte) | 4 | Inalcançável no top | A CPU só usa `sw` e o DMA só escreve palavras inteiras: todo `ram_wr` tem os 4 bytes |
| Carga por `INIT_FILE` | `u_imem` 29, `u_mem.u_ram` 49 (`$readmemh`) | 2 | Inalcançável no top | `INIT_FILE` vazio no `top.v`; o ambiente carrega por backdoor (U1) |
| `$error` de protocolo e assertions | `u_adapter` 154, 156; `u_mem.u_ram` 74; `u_c_fifo` 55, 57; `u_assert` 59, 62, 66, 68, 72, 74, 78, 82, 84 (H1–H6) | 14 | Inalcançável sem defeito | É o próprio corpo da falha: só executa com defeito no RTL. A H5 (78) só existe com PP = 0 e também não falhou. O `envcheck` (`assert`) prova que uma falha chegaria ao veredito |
| `default` de FSM com todos os estados codificados | `u_adapter` 111, `u_xbar` 389, `u_axi_if` 88 e 150, `u_ctrl` 175, `u_compute` 86, `u_store` 166, `u_wr_engine` 214, `u_accel` 156 | 9 | Código defensivo, inalcançável | Os registradores de estado só recebem estados válidos; estados 100 % confirmam que nenhum estado inválido apareceu |
| Burst de leitura com vários beats na S1 | `u_axi_if` 173 | 1 | Inalcançável no top | A CPU faz acessos de 1 beat e o DMA não endereça `0x4xxx_xxxx` (U8) |
| W1C parcial | `u_regs` 241, 242 (`else` implícito) | 2 | Inalcançável com o firmware fixo | O firmware sempre escreve `DONE \| ERROR` (`0x6`) no W1C (`sw/firmware.s:197`). |
| `SOFT_RESET` no `CT_CHECK` | `u_ctrl` 135 (e a transição `CT_CHECK → CT_IDLE`) | 1 | Inalcançável no top | O `CT_CHECK` dura 1 ciclo depois do `START`. A CPU multiciclo leva vários ciclos entre dois `sw` nos registradores do DMA (adapter + xbar), então o `SOFT_RESET` nunca chega nesse ciclo; com `MB_SR_DELAY = 0` o aborto acontece no `CT_RUN` (medido em T = 8, `CYCLES = 74`) |
| Laço sem iteração no `generate` | `u_accel.gen_skew_a[1]` 199, `gen_skew_b[1]` 219 (`pipe[p] <= pipe[p-1]`, `p` de 1 a `gi − 1`) | 2 | Inalcançável (estrutural) | Na linha 1 do skew (`gi = 1`) o laço tem zero iterações; nas linhas ≥ 2 o mesmo código é coberto |

Total: 18 + 4 + 2 + 14 + 9 + 1 + 2 + 1 + 2 = **53**.

### 7.2 Expressão (25 termos) e FSM (1 transição)

- **Expressão:** os 25 termos estão um a um em `sim/cov_accepted.txt` e no plano §12.9: 12 do `dma_assert`, 5 de `$error` de protocolo, 4 de burst na S1, 3 de instruções não usadas e 1 guarda redundante. São as mesmas causas dos blocos acima.
- **Código redundante para revisão do RTL (D7, sem alteração):** `u_dma.u_compute` linha 63, `cp_bank_full && !acc_busy`. O acelerador só começa um tile pelo `tile_start` desse FSM, então `acc_busy = 1` em `C_WAIT_FULL` é impossível e o termo `!acc_busy` nunca é falso.
- **FSM:** a única transição descoberta é `dma_ctrl CT_CHECK → CT_IDLE` (`SOFT_RESET` no `CT_CHECK`), explicada na tabela acima.

---

## 8. Resultados por configuração (`make -C sim full`)

| Configuração | Execuções | Cobertura funcional | Bloco | Expressão | Estados | Transições |
|---|---|---|---|---|---|---|
| T2_PP0 | 39 PASS, 0 FAIL | 100 % (280/280) | 92,60 % | 85,35 % | 98,18 % | 94,59 % |
| T2_PP1 | 39 PASS, 0 FAIL | 100 % (280/280) | 93,36 % | 86,50 % | 100 % | 98,65 % |
| T4_PP0 | 39 PASS, 0 FAIL | 100 % (322/322) | 93,28 % | 85,86 % | 98,18 % | 95,95 % |
| T4_PP1 | 39 PASS, 0 FAIL | 100 % (322/322) | 93,87 % | 86,50 % | 100 % | 97,30 % |
| T8_PP0 | 39 PASS, 0 FAIL | 99,70 % (333/334), lacuna aceita `x_sr done,zero` | 95,12 % | 86,36 % | 98,18 % | 94,59 % |
| T8_PP1 | 39 PASS, 0 FAIL | 99,70 % (333/334), lacuna aceita `x_sr done,zero` | 95,63 % | 87,00 % | 100 % | 97,30 % |
| **União** | **234 PASS, 0 FAIL** | — (portão por configuração) | **95,79 %** | **87,50 %** (aceita) | **100 %** | **98,65 %** |

As métricas de código por configuração são informativas (a meta vale na união, U12).

| Portão (plano §16) | Resultado |
|---|---|
| 1. `regress_all` | 234 PASS, 0 FAIL; 0 `RTL CHECK FAIL`; 0 `AXI_PROTO`; seeds novas no `regress.log` |
| 2. Funcional por configuração | 6/6 atingida ou com lacuna aceita |
| 3. Código na união | Bloco, estados e transições atingidos; expressão aceita (U29); itens classificados (seção 7) |
| 4. `envcheck` | 15 OK, 0 NOK |
| 5. `envlint` e avisos | `envlint` OK. Avisos `*W` novos em relação ao E0 (que não tinha nenhum): `COVDCL`, `COVFDP`, `COVFHT`, `COVMDD`, `COVUTA` e `CGPIDF`, todos do `xmelab` ao ligar a cobertura de código (U12). Lista em `full.log`. **Aceitos e documentados** (seção 10, P1) |
| 6. Não regressão | `inject_bug` OK (TEST FAIL com 4 `SB_C`); `tb_top` 6/6, `tb_fw` 12/12 no Xcelium |
| 7. Matriz | Seções 3 e 4 sem linha aberta |
| 8. Plano × código | Seção 9 |

**Veredito do fluxo:** `FLUXO COMPLETO: PASS` (`sim/logs/full.log`, 14/12/2026 13:29; seeds novas 1745410051, 1882968359, 472761354, 127371772, 327130062).

---

## 9. Portão 8: arquivos alterados × registro do plano (§19)

Comparação de hash da árvore atual com `build/e0_snapshot/` (fora `build/`, logs, bibliotecas e bases de cobertura):

- **Alterados (24):** `rtl/top/top.v`; `verif/agents/mm_agent/{mm_agent_cfg, mm_agent_pkg, mm_driver, mm_if, mm_job_item, mm_monitor, mm_obs_item, mm_seq_lib}.sv`; `verif/env/{mm_coverage, mm_ref_model, mm_scoreboard}.sv`; `verif/tests/{mm_base_test, mm_tests}.sv`; `verif/top/top_tb.sv`; `verif/README.md`; `sim/{Makefile, fwcheck.py, imc_merge.tcl, regress.list, verif.f}`; `README.md`; `docs/uvm/plano_verificacao_uvm.md`; `docs/uvm/analise_limitacoes/relatorio_limitacoes_verificacao.md`.
- **Novos (12):** `verif/agents/mm_agent/mm_defs.sv`; `sim/{cov_accepted.txt, cov_check.py, cov_code.ccf, cov_view.sh, envcheck.list, envcheck.sh, full.sh, full_flow.ps1, imc_reports.tcl, imc_union.tcl}`; `docs/uvm/analise_limitacoes/fechamento_lacunas.md`.
- **Removidos:** nenhum.
- Cada um tem linha no plano §19; os arquivos que o §19 marca "sem mudança" têm hash igual ao do E0. O firmware (`sw/`), o restante do RTL e os TBs (`tb/`) estão idênticos ao E0.

---

## 10. Decisões da equipe

| # | Ponto | Decisão |
|---|---|---|
| P1 | Avisos `*W` da cobertura de código (portão 5) | Aparecem só por ligar `-coverage all` (U12); não indicam problema no RTL nem no ambiente. O portão 5 pede "nenhum aviso novo". **Decisão: aceitar e documentar.** Suprimir com `-nowarn` esconderia também um aviso real que aparecesse depois nesses mesmos códigos; a lista dos 6 fica aqui e no plano (§16.1, portão 5) |
| P2 | Margem do teto de `CYCLES` | Margem efetiva medida de 1,42× (seção 6), menor que os 2× da regra de calibração. **Decisão: manter `Kr` e `K0` e documentar a margem medida.** Nenhum job OK chegou perto do teto (pior caso 70,5 %), o caso `cycles` do `envcheck` prova que a checagem dispara, e recalibrar agora mudaria o veredito de toda a regressão já fechada. Se uma mudança futura no RTL passar de 80 % do teto, recalibrar com o novo pior caso × 2 |
