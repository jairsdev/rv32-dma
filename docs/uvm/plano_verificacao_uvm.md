# Plano de Verificação UVM: top-level RV32I + DMA + Systolic Array

Ambiente UVM 1.2 com checagem automática e cobertura funcional para o top-level do Projeto Final, executado no Cadence Xcelium + SimVision.

| Documento-base | O que pede |
|---|---|
| [Enunciado](../spec/enunciado.pdf) §3, §7, §8.d (Entrega 4.iii) e §10.a.iii | Ambiente UVM integrado, dimensões e valores variados, comparação automática com o modelo de referência, waveform de uma operação completa |
| [SD242: Trabalho Final de Verificação UVM](Trabalho_Final_Verificacao_UVM.pdf) | Requisitos obrigatórios (§3), arquitetura de referência (§5), estímulo (§6), checagem e cobertura (§7), organização (§8), entregáveis e demonstração (§9–§10) |

### Histórico

| Versão | Data | Alteração |
|---|---|---|
| 0.1 | 29/11/2026 | Primeira versão do plano: arquitetura, transações, componentes, testes, cobertura, execução e roteiro da demonstração |
| 0.2 | 14/12/2026 | Fechamento das lacunas do [relatório de limitações](analise_limitacoes/relatorio_limitacoes_verificacao.md) (LIM-01 a LIM-29, CEN-01 a CEN-13): erros, aborto, `BUSY_WR` e reset no escopo; checagens novas no scoreboard e no veredito; endereços aleatórios; 6 configurações; backpressure AXI; cobertura de código; autotestes do ambiente (`make envcheck`); fluxo completo (`make full`). Todas as alterações estão no §19; a matriz de fechamento está em [`fechamento_lacunas.md`](analise_limitacoes/fechamento_lacunas.md) |

### Como ler este documento

- **§1–§3** dizem o que é verificado, o que precisa existir antes e de onde vem cada requisito (IDs `VREQ-xx`).
- **§4–§8** descrevem o ambiente: arquitetura, estímulo, transações, componentes e o fluxo de um job.
- **§9–§13** descrevem o que é exercitado e como se decide o veredito: sequences, testes, scoreboard, cobertura e injeção de falha.
- **§14–§17** tratam de execução, demonstração, entregáveis e ordem de construção.
- **§19** é o registro de alterações da v0.2: uma linha por arquivo criado ou alterado, com o motivo, o item de origem e a evidência.
- Os diagramas são gerados por [`scripts/gen_drawio.py`](../../scripts/gen_drawio.py), como os demais (`python3 scripts/gen_drawio.py`).

---

## 1. Objetivo e escopo

### 1.1 Objetivo

Provar, sem inspeção de waveform, que a matriz C escrita na DMEM pelo sistema completo é idêntica à de uma implementação de referência, para diferentes dimensões e diferentes valores de dados. O teste também mede, com cobertura funcional, o quanto os testes exercitaram o sistema.

### 1.2 DUT

`rtl/top/top.v`, com:
- CPU RV32I multiciclo;
- IMEM local de 64 KiB;
- `cpu_axi_adapter` e `axi_xbar` 2×2;
- `axi_mem_ctrl` com a DMEM de 64 KiB;
- DMA;
- acelerador systolic array T×T.

Pinos funcionais: só `clk`, `rst_n` e `irq` (README §1 e §4.4).

### 1.3 Escopo

| Dentro | Fora |
|---|---|
| Jobs normais C = A × B com M, N, K de 1 a 64, inclusive no aleatório (D5) | DMA programado para endereçar `0x4xxx_xxxx` (CEN-05): programação inválida, impedida pela constraint de endereço (D2, U8) |
| Valores aleatórios e dirigidos (extremos, zeros, identidade, só negativos, todos −128...) | Falhas novas injetadas no RTL além do `INJECT_BUG` (LIM-08, D7, U13) |
| Endereços de A, B e C aleatórios dentro da DMEM, adjacentes, cruzando 4 KiB e no fim da DMEM (LIM-12) | `make lint` da raiz: depende do iverilog, que não existe no WSL da Cadence (D13) |
| Modos de espera do firmware: `wfi` (irq), polling e `F_CONTEND` | Dimensões maiores que 64 (CEN-13): o requisito é 1–64 (D5); a `c_dims_hw` limita o estímulo |
| | Estado dos bancos ping-pong como cobertura funcional (white-box): fica na cobertura de FSM do `dma_bank_ctrl` (§12.8) |
| Códigos de erro `ERR_CODE` 1–4 e suas prioridades, seguidos de job válido (CEN-01..04, 06; D1) | |
| `F_SOFT_RESET` (aborto) e escritas com `BUSY = 1` (`F_BUSY_WR`) (CEN-07, 08; D1) | |
| Reset (`rst_n`) no meio do job e entre jobs (CEN-09; D1) | |
| Backpressure aleatória no barramento (`+STALL`) e protocolo AXI checado nas portas do xbar (LIM-05, CEN-12; D4) | |
| 6 configurações: T ∈ {2, 4, 8} × `PINGPONG` ∈ {0, 1} (CEN-11; D3) | |
| Cobertura de código do DUT, além da funcional (LIM-24; D6) | |
| Vários jobs por simulação | |

**Configurações da regressão:** as 6 combinações de `ARRAY_SIZE` e `PINGPONG` (D3). Os dois parâmetros entram por `-define T=` e `-define PP=` (`make ... T= PP=`) e chegam ao agente pelo `config_db`. Cada configuração tem biblioteca, logs e cobertura próprios (§14.2).

**Itens desejáveis adotados:** reference model separado do scoreboard, ligado por TLM (SD242 §4); checagem do protocolo AXI no barramento (`axi_checker`, §7.11).

---

## 2. Pré-requisitos

Estes itens não fazem parte do ambiente UVM, mas precisam existir antes da implementação.

| # | Item | Onde está hoje | Ação |
|---|---|---|---|
| P1 | CPU RV32I multiciclo com portas I/D valid/ready, `wfi`, `irq`, `halt` | branch `origin/processor-rv32i` | Merge na `main` |
| P2 | Firmware com caixa de correio (`sw/firmware.s`, `mailbox.inc`, `mailbox_pkg.sv`, `rvasm.py`) e alvo `make fw` | branch `origin/entrega4-firmware` | Merge na `main` |
| P3 | `axi_xbar.v`, `cpu_axi_adapter.v` e `top.v` | — | MAS §17 passos 9 e 10 |

**Caminhos hierárquicos esperados** (confirmar quando o `top.v` existir; aparecem **só** no `top_tb.sv` e no `mm_if`):

| Memória | Caminho | Formato |
|---|---|---|
| DMEM | `top_tb.u_dut.u_mem.u_ram.mem` | `reg [31:0] mem [0:16383]`, índice = `addr[15:2]` (`sram_controller_onchip.v`) |
| IMEM | `top_tb.u_dut.u_imem.mem` | `imem.v` da branch `processor-rv32i`, 64 KiB, `$readmemh` |

---

## 3. Requisitos rastreáveis

Cada requisito aponta para o componente que o atende e para o teste ou checagem que o comprova.

| ID | Requisito | Origem | Atendido por | Comprovado por |
|---|---|---|---|---|
| VREQ-01 | Transação derivada de `uvm_sequence_item` com `convert2string` e comparação | SD242 §3 | `mm_job_item`, `mm_obs_item` (§6) | Log do `mm_smoke_test` (`convert2string`), `do_compare` no scoreboard |
| VREQ-02 | Biblioteca de sequences dirigidas e aleatórias com `start_item`/`randomize`/`finish_item` | SD242 §3 | `mm_seq_lib.sv` (§9) | Todos os testes |
| VREQ-03 | `uvm_sequencer` parametrizado, criado pelo agente e ligado ao driver | SD242 §3 | `mm_sequencer`, `mm_agent` | Topologia impressa |
| VREQ-04 | Driver com `get_next_item`/`item_done` e virtual interface do `uvm_config_db` | SD242 §3 | `mm_driver` (§7.4) | Todos os testes |
| VREQ-05 | Monitor passivo detecta o término, recolhe C e publica em `uvm_analysis_port`, sem consultar driver ou sequence | SD242 §3, §6 | `mm_monitor` (§7.5) | Revisão de código + todos os testes |
| VREQ-06 | Agente com objeto de configuração (vif, `is_active`, `ARRAY_SIZE`, timeout) | SD242 §3 | `mm_agent`, `mm_agent_cfg` | Topologia impressa |
| VREQ-07 | Comunicação só por TLM, ligada no `connect_phase` | SD242 §3 | `mm_agent`, `mm_env` (§7.10) | Revisão de código (nenhum handle troca dados) |
| VREQ-08 | Scoreboard compara C elemento a elemento, `uvm_error` com linha, coluna, esperado e obtido, total de operações e pendentes | SD242 §3, §7.1 | `mm_scoreboard` (§11) | `mm_smoke_test` com `INJECT_BUG` (§13) |
| VREQ-09 | Covergroups amostrados das transações do monitor, com pelo menos um cross | SD242 §3, §7.2 | `mm_coverage` (§12) | Relatório de cobertura da regressão |
| VREQ-10 | `uvm_env`, teste-base e testes por `+UVM_TESTNAME`; criação sempre por factory | SD242 §3 | `mm_env`, `mm_base_test`, testes (§10) | Regressão |
| VREQ-11 | Compilar e rodar pela linha de comando, com seed e cobertura selecionáveis e veredito explícito | SD242 §3 | `sim/Makefile`, `report_phase` do `mm_base_test` (§14) | Log de regressão |
| VREQ-12 | Registradores do DMA configurados só pelo firmware; sem `force` e sem backdoor neles | SD242 §6 | Firmware da caixa (§5) | Revisão de código: nenhum `force` em `verif/` |
| VREQ-13 | Backdoor só para carregar e ler as memórias | SD242 §6 | Tarefas do `mm_if` (§7.1) | Revisão de código |
| VREQ-14 | Referências hierárquicas só no `top_tb` e na interface | SD242 §6 | `top_tb.sv`, `mm_if.sv` | `grep` de `u_dut` em `verif/agents`, `env` e `tests` vazio |
| VREQ-15 | Monitor obtém os dados do DUT, não do item do driver | SD242 §6 | `mm_monitor` lê a caixa e A/B/C da DMEM | Teste do driver com A corrompido (§13.2) |
| VREQ-16 | Toda espera tem timeout (`uvm_error`/`uvm_fatal`, nunca simulação travada) | SD242 §6 | Driver, monitor, `mm_base_test` (§7) | Teste com firmware que não responde (§13.2) |
| VREQ-17 | Esperado respeita a largura do acumulador (int32, complemento de 2). Com M, N, K ≤ 64 o maior \|C\| é 64·128·128 = 2²⁰, longe do limite do int32: o que se prova é a **ausência de saturação e de truncamento** até 2²⁰; o wrap não é alcançável e fica garantido pelo tipo `int` do ref model (LIM-27) | SD242 §7.1, README §2.1 | `mm_ref_model` (§11) | `mm_data_test` (`MIN_ALL` com K = 64 → \|C\| = 2²⁰), bin `cp_c_mag.max` |
| VREQ-18 | Esperado nunca derivado da saída do DUT | SD242 §7.1 | `mm_ref_model` usa só A, B e dimensões | Revisão de código |
| VREQ-19 | `check_phase`/`report_phase` sem operações pendentes; resumo final | SD242 §7.1 | `mm_scoreboard` | Log de todo teste |
| VREQ-20 | Cobertura habilitada pela linha de comando, resultado no log ou no IMC | SD242 §7.2 | `COV=1` (§14) | Log de regressão + IMC |
| VREQ-21 | Diferentes dimensões de matrizes | Enunciado §7, SD242 §3 | `mm_cases_test`, `mm_edge_dims_test`, `mm_rand_test` | `cg_dims` |
| VREQ-22 | Diferentes valores de dados | Enunciado §7 | `mm_data_test`, `mm_rand_test` | `cg_data` |
| VREQ-23 | Comparação automática com o modelo de referência; resultado idêntico ao software | Enunciado §3, §7, §8.d.iii | `mm_ref_model` + `mm_scoreboard` | Toda a regressão |
| VREQ-24 | Waveform de uma operação completa: configuração, DMA, systolic array, escrita de C | Enunciado §7, SD242 §10.5 | `make -C sim wave` (§15) | Demonstração |
| VREQ-25 | Matrizes maiores que a malha (tiling), inclusive dimensões não múltiplas de T | Enunciado §4 | `mm_edge_dims_test`, `mm_rand_test` | `cp_rem_*`, `cp_tiles × cp_kblocks` |
| VREQ-26 | Compilação limpa do zero | SD242 §10.1 | `make -C sim clean compile` | Demonstração |
| VREQ-27 | Teste dirigido em batch: topologia, mensagens do scoreboard, veredito | SD242 §10.2 | `mm_smoke_test` | Demonstração |
| VREQ-28 | Teste aleatório com seed escolhida na hora | SD242 §10.3 | `mm_rand_test SEED=<n>` | Demonstração |
| VREQ-29 | Resultado da cobertura e o que ficou descoberto | SD242 §10.4 | `make -C sim regress` + IMC | Demonstração |
| VREQ-30 | Operação completa no SimVision | SD242 §10.5 | `make -C sim wave` | Demonstração |
| VREQ-31 | Ambiente detectando um erro injetado | SD242 §10.6 | `INJECT_BUG` (§13) | Demonstração |
| VREQ-32 | Falhas das assertions do RTL e violações de protocolo AXI entram no veredito | Relatório LIM-01, LIM-05 | `top_tb` (contadores no `mm_if`), `mm_base_test.check_phase` (`RTL_ASSERT`, `AXI_PROTO`), varredura do log no `sim/Makefile` (`RTL CHECK FAIL`) | `envcheck`: linhas `assert` e `axi` |
| VREQ-33 | Elemento de C não escrito pelo DUT nunca passa como correto | LIM-02 | Driver preenche C com `C_POISON`; scoreboard `SB_C_UNWRITTEN` | `envcheck`: `short_m`, `shift_c` |
| VREQ-34 | X/Z em A, B, C, na caixa ou em qualquer palavra alterada da DMEM é erro | LIM-03 | Monitor (leitura em 4 estados), scoreboard `SB_X` | `envcheck`: `x` |
| VREQ-35 | Nenhuma escrita na DMEM fora das regiões que o job pode escrever | LIM-04 | Monitor (cópia da DMEM no início e no fim), ref model (`exp_allow`), scoreboard `SB_MEM`/`SB_GUARD` | `envcheck`: `write_out`, `shift_c`, `write_c` |
| VREQ-36 | `CYCLES`, `MB_WAIT_COUNT` e rascunho do `F_CONTEND` conferidos | LIM-06, D8 | Scoreboard `SB_CYCLES`, `SB_WAIT`, `SB_SCRATCH` (§11.3) | `envcheck`: `cycles`, `scratch` |
| VREQ-37 | Erros `ERR_CODE` 1–4, prioridades e job válido depois do erro | CEN-01..04, 06; D1 | `mm_err_test`, ref model `classify` (§11.2), `SB_OUTCOME`/`SB_STS` | `cg_outcome` (`cp_cause`, `x_outcome_wait`), `envcheck`: `w1c_err` |
| VREQ-38 | `SOFT_RESET` (aborto) em vários instantes, e job válido depois | CEN-07; D1 | `mm_soft_reset_test`, `mm_rand_full_test` | `cg_outcome.x_sr`, `cg_seq.cp_ok_after` |
| VREQ-39 | Escritas com `BUSY = 1` ignoradas pelo DMA | CEN-08; D1 | `mm_busy_wr_test`, scoreboard `SB_BUSY` | `cg_outcome.cp_busy_wait`, `envcheck`: `busy_rb` |
| VREQ-40 | Reset no meio do job e entre jobs, com o sistema voltando a funcionar | CEN-09, LIM-15; D1 | `mm_reset_test`, driver (`reset_mid`, `RESET`), monitor (descarte), `TEST_JOBS`/`TEST_RESET` | `cg_seq.cp_ok_after.PREV_RESET` |
| VREQ-41 | Endereços de A, B e C variados dentro da DMEM | LIM-12, CEN-10 | `c_addr_valid`, `mm_addr_test`, `mm_rand_test` | `cg_addr` |
| VREQ-42 | Regressão nas 6 configurações T × `PINGPONG` | CEN-11, LIM-25; D3 | `make regress_all` (§14.2) | `logs/regress.log` |
| VREQ-43 | Backpressure aleatória no barramento | CEN-12, LIM-05; D4 | `axi_rand_stall` no `top.v` (`MM_STALL`, `+STALL`) | `cg_bus.x_stall_wait` |
| VREQ-44 | Cobertura de código do DUT com metas | LIM-24; D6 | `cov_code.ccf`, `imc_*.tcl`, `cov_check.py` (§12.8) | `logs/cov/union/code_summary.txt` |
| VREQ-45 | Toda checagem nova provada por um autoteste do ambiente | LIM-09; D12 | `make envcheck` (§13.3) | `logs/envcheck/envcheck.log` |
| VREQ-46 | O pino `halt` só sobe depois do `MB_EXIT` | LIM-16 | Monitor (`SB_HALT`), `mm_base_test` (`TEST_HALT`) | `envcheck`: `halt` |
| VREQ-47 | Fluxo completo, do zero até a cobertura, com um comando | Pedido da equipe (fechamento das lacunas) | `make -C sim full` (§14.5) | `logs/full.log` |

---

## 4. Arquitetura do ambiente

![Arquitetura do ambiente UVM](../img/uvm_arquitetura.svg)

Fonte editável: [`../img/uvm_arquitetura.drawio`](../img/uvm_arquitetura.drawio).

A organização segue a figura de referência do SD242 §5:
- o `env` fica em cima, com o agente (sequencer, driver e monitor), o reference model, o scoreboard e a cobertura;
- o `top_tb` fica embaixo, com a interface e o DUT;
- em ciano, as conexões TLM.

Driver e monitor só alcançam o DUT pelo virtual interface.

### 4.1 Correspondência com a figura de referência

| Figura do SD242 §5 | Nosso componente |
|---|---|
| sequences iniciadas pelo teste | `mm_*_seq` (§9), iniciadas por `mm_base_test` e derivados |
| sequencer | `mm_sequencer` = `uvm_sequencer #(mm_job_item)` |
| driver | `mm_driver`: reset, carga da IMEM e da DMEM por backdoor, `MB_DOORBELL` |
| monitor | `mm_monitor`: início por `MB_STATE = RUN`, término por `MB_END`, irq; lê caixa, A, B e C |
| reference model (opcional) | `mm_ref_model`, **adotado** (desenho contínuo) |
| scoreboard | `mm_scoreboard`: 2 `uvm_tlm_analysis_fifo`, compara C[i][j] |
| cobertura | `mm_coverage` = `uvm_subscriber #(mm_obs_item)` |
| interface (virtual interface) | `mm_if`: `clk`, `rst_n`, `irq` e tarefas de backdoor |
| top_tb (módulos) | `verif/top/top_tb.sv` |
| DUT: CPU RV32I · memória · DMA · systolic array | `top.v`: CPU multiciclo · IMEM e DMEM (`axi_mem_ctrl`) · DMA com `axi_xbar` e `cpu_axi_adapter` · acelerador T×T |
| *(não aparece na figura)* | Moldura `uvm_test_top`: teste escolhido por `+UVM_TESTNAME`, que monta a configuração e o `env` |

### 4.2 Decisões do grupo e justificativas

O SD242 pede que estas escolhas sejam justificadas na apresentação.

| # | Decisão | Alternativas | Justificativa |
|---|---|---|---|
| U1 | **Alternativa A: memórias carregadas por backdoor** | B: driver como memória (reativo, sem backdoor) | As memórias já ficam dentro do `top.v` (README §1). O driver fica simples, e o top não precisa expor uma porta de memória só para o teste. Os registradores continuam sendo programados só pelo firmware |
| U2 | **Firmware genérico com caixa de correio** em `0x1000_0000` | Um `.hex` por teste | Um único binário serve a qualquer job aleatório, sem recompilar. Várias operações por simulação. O formato da caixa tem uma fonte única (`sw/mailbox.inc`), que gera o `mailbox_pkg.sv` usado pelo UVM |
| U3 | **Nível de abstração: um item = um job completo** (dims, dados, modo de espera) | Um item por acesso de barramento ou por registrador | O estímulo deste DUT é o conteúdo da memória, e a resposta é a matriz C. O que se verifica é a operação C = A × B, não o protocolo |
| U4 | **Reset só no 1º job**; os seguintes por backdoor com a CPU ociosa | Reset e recarga a cada job | Exercita várias operações seguidas no mesmo sistema (estado residual do DMA, dos bancos ping-pong e do acelerador), que é o uso real. A escrita só acontece com `MB_STATE = IDLE`: o firmware está parado lendo `MB_DOORBELL`, e nem a CPU nem o DMA tocam em A, B ou C nesse momento |
| U5 | **Término: `MB_END == job`, lido por backdoor, com o irq registrado** | Só o pino irq; escrita em `MB_END` vista na Porta D | `MB_END` é a última escrita do firmware em cada job: quando aparece, C e a saída da caixa estão completos. O irq sozinho não serve no modo polling e cai logo depois do W1C. Ler a Porta D seria white-box |
| U6 | **Reference model SV separado, por TLM** | Função no scoreboard; arquivo do `golden.py`; DPI-C | Item desejável do SD242 §4. Calcula C a partir das A e B **observadas** e permite randomizar dentro do UVM, sem rodar o Python antes de cada seed |

**Decisões da v0.2** (fechamento das lacunas). U7–U19 são as decisões D1–D13 tomadas pela equipe sobre o [relatório de limitações](analise_limitacoes/relatorio_limitacoes_verificacao.md); U20 em diante surgiram durante a implementação.

| # | Decisão | Alternativas | Justificativa |
|---|---|---|---|
| U7 (D1) | **Erros `ERR_CODE` 1–4, `SOFT_RESET`, `F_BUSY_WR` e reset no meio do job entram no UVM** | Deixar só nos TBs unitários (v0.1) | São alcançáveis só pela caixa de correio e por `rst_n`, sem violar o SD242 §6, e exercitam o sistema integrado (limpeza dos bancos, dreno, irq) |
| U8 (D2) | **CEN-05 (DMA endereçando `0x4xxx_xxxx`) fora do escopo** | Definir e checar um comportamento | É programação inválida. A `c_addr_valid` nunca gera esse prefixo e o `make envlint` confere que nenhuma constraint o usa |
| U9 (D3) | **Regressão nas 6 configurações T ∈ {2, 4, 8} × PP ∈ {0, 1}** | Só T = 4, PP = 1 | Código dependente de parâmetro (`PINGPONG = 0`, T = 2 sem `lt_t`, T = 8 com 2 palavras por linha) só é exercitado na configuração correspondente |
| U10 (D4) | **`axi_checker` nos barramentos do top (no `top_tb`), contando no veredito, e `axi_rand_stall` no `top.v` sob `` `ifdef MM_STALL ``, ligado por `+STALL`, nas portas S0 (DMEM) e M1 (DMA)** | Monitor de barramento UVM; stall em todas as portas | Reaproveita os módulos já validados em `tb/common`. Sem o define, o `top.v` é o original; sem `+STALL`, o stall é transparente |
| U11 (D5) | **Dimensões de 1 a 64, inclusive no aleatório** | Aleatório até 32 (v0.1) | É o requisito; o aleatório passa a ir até 64 (LIM-18). Dimensões maiores que 64 ficam fora (CEN-13) |
| U12 (D6) | **Cobertura de código do DUT, sem `rtl/third_party`; metas na união das 6 configurações: bloco ≥ 95 %, expressão ≥ 90 %, estados de FSM 100 %, transições ≥ 90 %; toggle só reportado; sem exclusão formal (item não coberto é listado e explicado)** | Sem cobertura de código; exclusões por refinamento no IMC | Mede o que a cobertura funcional não vê. A lista explicada (`fechamento_lacunas.md`) substitui as exclusões |
| U13 (D7) | **Nenhuma falha nova no RTL**; fica só o `INJECT_BUG` | Várias falhas com `ifdef` no RTL | O RTL funcional não muda. A capacidade de detectar erro de endereço e escrita fora de C é provada com firmwares com defeito (§13.3) |
| U14 (D8) | **`CYC_COMPUTE ≤ CYCLES ≤ teto`, `MB_WAIT_COUNT ≥ 1` no polling, no `F_CONTEND` e no aborto, e Δ(soma do rascunho) = `MB_WAIT_COUNT` no `F_CONTEND`** | Só registrar os valores | Valores derivados do DUT passam a ser conferidos com limites que não dependem da saída do DUT (§11.3) |
| U15 (D9) | **U4 aceita pelo professor**: backdoor na DMEM com a CPU ociosa | — | Resposta registrada no §18.2 (LIM-29) |
| U16 (D10) | **10 seeds fixas + `NEW_SEEDS` (padrão 5) seeds novas por rodada**, gravadas no `regress.log` | Só seeds fixas | Cada rodada explora estímulo novo sem perder a reprodutibilidade |
| U17 (D11) | **Assertions do RTL no veredito sem tocar no RTL**: o `top_tb` lê o `n_fail` do `dma_assert`; os `$error` de `dma_c_fifo`, `sram_controller_onchip` e `cpu_axi_adapter` são pegos pela varredura do log no Makefile | Mudar os `$error` do RTL para contadores | O RTL fica intacto. A varredura usa o formato medido no experimento E1 (`xmsim: *E,ERRSEV`) |
| U18 (D12) | **Autoteste só do ambiente** (`MM_ENV_CHECK_*` + firmwares com defeito), fora da regressão, em `make envcheck` | Autoteste dentro da regressão | A regressão continua só com casos que devem passar; o `envcheck` prova, uma vez por mudança, que cada checagem dispara |
| U19 (D13) | **Execução no WSL `cademics-novo`, só com software da Cadence** (Xcelium e IMC 24.09; Python em `/opt/cadence-edu-python`) | iverilog local | É o ambiente disponível. Os TBs da raiz rodam com `SIM=xcelium` |
| U20 | **C preenchida com `C_POISON = 0xC5C5_C5C5` antes do job** | C zerada (v0.1) | Com C zerada, um elemento não escrito passa quando o esperado é 0. O valor, lido como int32, tem \|·\| ≈ 9,8·10⁸, inalcançável com K ≤ 64 (\|C\| ≤ 2²⁰) |
| U21 | **Autoteste `MM_ENV_CHECK_ORDER` no ref model**, não no monitor | Alterar o `job_id` no monitor | O monitor publica o mesmo objeto para o ref model e o scoreboard: alterado lá, os dois lados mudariam juntos e a ordem nunca ficaria trocada |
| U22 | **`cg_mode` amostra também os jobs com erro** (só os abortados ficam de fora) | Só jobs OK | No `wfi`, `MB_WAIT_COUNT = 0` só acontece quando o DONE chega antes do 1º `wfi`, o que só ocorre em job com erro de configuração (resultado dos TBs da raiz, E4) |
| U23 | **Reset pedido no meio do job que chega depois do fim do job vira reset entre jobs** | Forçar o reset dentro do job | O driver confere `MB_END` a cada ciclo do atraso. Se o job já terminou, o monitor já publicou o item; descartá-lo descasaria os contadores `TEST_JOBS`/`TEST_RESET` |
| U24 | **`F_BUSY_WR` só com M, N, K ≥ max(T, 4) e sem defeito na caixa** (`c_busy_wr`; `mm_busy_wr_seq` usa `tb = max(T, 4)`) | Qualquer job; só M, N, K ≥ T | O firmware lê o `STATUS` logo depois do `START` e reescreve `ADDR_A`/`DIM_M`. Num job curto o DMA pode já ter terminado: as escritas com `BUSY = 0` são aceitas pelo `dma_regs` (correto) e seria outro cenário. Medido em T = 2: o job 2×2×2 fica só 49 ciclos com `ctrl_busy = 1`, e a escrita de `ADDR_A` chegou 50 ns depois de o `BUSY` cair (sonda no Xcelium, 14/12/2026). Com dimensões ≥ 4 o job dura bem mais que a sequência de escritas do firmware em todas as configurações |
| U28 | **`cg_mode.cp_wfi_count`: bin `[2:$]` vira `ignore_bins`** com justificativa no código | Manter o bin e deixá-lo descoberto | Escolha da equipe em 14/12/2026. Mais de um `wfi` por job é impossível: o irq só sobe no DONE/ERROR, o firmware só executa o `wfi` depois de ler o `STATUS` sem DONE e, com o irq em 1, o `wfi` não para. Fica no máximo 1 (0 quando o DONE vem antes do 1º `wfi`) |
| U29 | **Portões de cobertura com lista de exceções aceitas** (`sim/cov_accepted.txt`) | Exclusões no IMC; baixar a meta; portão sem exceção | Escolha da equipe em 14/12/2026. O `cov_check.py` só aprova uma métrica abaixo da meta se **cada** item descoberto estiver na lista, com justificativa, e nenhum estiver pior que o registrado (saída `META NAO ATINGIDA - LACUNAS ACEITAS`). Só a expressão e a cobertura funcional aceitam exceções. Na união, a expressão ficou em 87,5 % (175/200), aceita com os 25 termos listados (§12.9); o `dma_assert` continua na conta. Na funcional, `x_sr done,zero` em T = 8 (o job mínimo de 83 ciclos não termina antes de um `SOFT_RESET` com atraso 0) fica registrado, sem `ignore_bins` |
| U25 | **Timeout por job automático**: 4 × teto de `CYCLES` + 100 000 ciclos (`cfg.job_timeout`); `+JOB_TIMEOUT` fixa um valor | 1 000 000 ciclos fixos | Proporcional ao job: detecta travamento cedo em jobs pequenos sem cortar os de 64×64×64 com T = 2 e `+STALL` |
| U26 | **Relatórios de texto do IMC com o comando `report` (legado)** | Só `report_metrics` | O `report_metrics` gera só HTML/JSON. O texto do `report -summary -cumulative on` é o que o `cov_check.py` lê; o IMC avisa `*W,REPDEP`. O HTML do `report_metrics` também é gerado, para navegação |
| U27 | **Cobertura de expressão no escopo padrão do Xcelium**: só `&&`/`||` em condições (o Xcelium avisa `*W,COVDCL`) | Escopo ampliado (todas as atribuições e operadores) | Escolha da equipe em 14/12/2026. É o escopo em que a meta de 90 % foi definida |

---

## 5. Como o estímulo chega ao DUT

### 5.1 Caixa de correio

O protocolo completo está no `sw/README.md` da branch `entrega4-firmware`. O que o ambiente usa:

| Offset | Campo | Quem escreve | Uso no ambiente |
|---|---|---|---|
| `0x00` | `MB_DOORBELL` | driver, **por último** | Número do job (1, 2, 3...); `0xFFFF_FFFF` = `MB_EXIT` |
| `0x04` | `MB_FLAGS` | driver | `F_IRQ` (bit 0), `F_CONTEND` (bit 1), `F_SOFT_RESET` (bit 2) e `F_BUSY_WR` (bit 3) (U7) |
| `0x08`–`0x10` | `MB_ADDR_A/B/C` | driver | Endereços-base. Com `inj`, recebem o endereço com defeito (desalinhado, SLVERR ou DECERR) |
| `0x14`–`0x1C` | `MB_DIM_M/N/K` | driver | Dimensões. Com `inj = DIM0_*`, recebem 0 |
| `0x20` | `MB_SR_DELAY` | driver | `F_SOFT_RESET`: voltas de espera do firmware antes do aborto |
| `0x40` | `MB_STATE` | firmware | 1 ocioso · 2 rodando · 3 parado. O monitor usa `RUN` como início do job, e o driver usa `IDLE` como permissão para escrever o próximo |
| `0x44` | `MB_STATUS` | firmware | `STATUS` antes do W1C. Define o desfecho observado (§11.2) |
| `0x48`, `0x4C` | `MB_CYCLES`, `MB_CYC_COMPUTE` | firmware | Conferidos (`SB_CYC`, `SB_CYCLES`, §11.3) |
| `0x50` | `MB_INFO` | firmware | Configuração do hardware (T, `PINGPONG`, versão) |
| `0x54` | `MB_STATUS_W1C` | firmware | `STATUS` depois do W1C: `0x00` no OK e no aborto; só o `ERR_CODE` no erro |
| `0x58` | `MB_WAIT_COUNT` | firmware | `wfi` executados, leituras de `STATUS` ou voltas (`SB_WAIT`, `SB_SCRATCH`) |
| `0x5C` | `MB_BUSY_STATUS` | firmware | `F_BUSY_WR`: `STATUS` lido antes das escritas (tem de ter `BUSY = 1`) |
| `0x60`, `0x64` | `MB_RB_ADDR_A`, `MB_RB_DIM_M` | firmware | `F_BUSY_WR`: `ADDR_A` e `DIM_M` lidos de volta (têm de ser os da caixa) |
| `0x7C` | `MB_END` | firmware, **por último** | Término do job |
| `0x80`–`0xFC` | `MB_SCRATCH` | firmware | Rascunho do `F_CONTEND`: a soma cresce `MB_WAIT_COUNT` por job (`SB_SCRATCH`) |

### 5.2 Mapa da DMEM usado pelo ambiente

| Endereço | Conteúdo | Tamanho máximo |
|---|---|---|
| `0x1000_0000` | Caixa de correio | 256 B |
| `[0x1000_0100, 0x1001_0000)` | A, B e C + guarda, em qualquer posição e ordem (`c_addr_valid`) | — |
| A | int8 empacotado, `STRIDE_A = ⌈K/4⌉·4` | 4 KiB |
| B | int8 empacotado, `STRIDE_B = ⌈N/4⌉·4` | 4 KiB |
| C | int32, `STRIDE_C = 4N`; preenchida com `C_POISON` antes do job (U20) | 16 KiB |
| `ADDR_C + 4·M·N` | **Palavra-guarda** `0xDEAD_BEEF`, escrita pelo driver | 4 B |

**Endereços** (LIM-12, `mm_job_item.c_addr_valid`): alinhados a 4, entre o fim da caixa e o fim da DMEM, sem sobreposição entre A, B e C + guarda, com adjacência permitida e limite superior explícito em cada endereço (sem ele, a soma endereço + tamanho estourava 32 bits; §19). Nada em `0x4xxx_xxxx` (U8). Os testes dirigidos da v0.1 continuam com o mapa fixo (`c_addr_fixed`: A em `0x1000_1000`, B em `0x1000_4000`, C em `0x1000_8000`), para manter os logs reprodutíveis; o aleatório e os testes novos usam o mapa aleatório.

**Endereços com defeito** (`inj`, só nos testes de erro): o item guarda os endereços válidos e o driver escreve na caixa a versão com defeito (desalinhada, SLVERR em `0x1xxx_xxxx` com `addr[27:16] ≠ 0`, DECERR com prefixo diferente de `0x1` e `0x4`). A e B só são escritos na DMEM se a região estiver nela.

Com M, N, K ≤ 64, o pior caso é A = 4 KiB, B = 4 KiB e C = 16 KiB. A, B e C usam o layout do README §3.3, o mesmo do `golden.py`.

### 5.3 Regras de acesso ao DUT (SD242 §6) e como são garantidas

| Regra | Garantia |
|---|---|
| Registradores do DMA configurados só pelo firmware | O ambiente nunca acessa `0x4000_xxxx`. O `mm_if` não tem tarefa para isso |
| Backdoor só nas memórias de instruções e de dados | O `mm_if` só tem `imem_load`, `dmem_write`, `dmem_read` e `dmem_clear` |
| Referências hierárquicas só no `top_tb` e na interface | Os caminhos do §2 são `` `define `` do `top_tb.sv`, usados só dentro do `mm_if` |
| Monitor obtém os dados do DUT, não do driver | O monitor lê a caixa, A, B e C da DMEM; o `mm_obs_item` não tem campo vindo do `mm_job_item` |
| Toda espera tem timeout | Driver: `uvm_fatal`; monitor: `uvm_error` + item com `timeout = 1`; teste: `phase_ready_to_end` com limite global |

---

## 6. Transações

### 6.1 `mm_job_item`: estímulo (`uvm_sequence_item`)

| Campo | Tipo | rand | Descrição |
|---|---|---|---|
| `kind` | `enum {JOB, EXIT, RESET}` | não | `EXIT` encerra o firmware; `RESET` é um reset entre jobs, com o sistema ocioso (CEN-09) |
| `m`, `n`, `k` | `int unsigned` | sim | Dimensões |
| `flags` | `bit [31:0]` | sim | `F_IRQ`, `0` (polling), `F_IRQ \| F_CONTEND`, `F_CONTEND`; `F_SOFT_RESET` e `F_BUSY_WR` nos testes que os pedem |
| `data_mode` | `enum {RANDOM, EXTREMES, ZEROS, ONES, IDENTITY, ALT_SIGN, SMALL, NEGATIVE, MIN_ALL}` | sim | Como A e B são preenchidas |
| `a[][]`, `b[][]` | `byte` (int8) dinâmicos | via `post_randomize` | Matrizes M×K e K×N |
| `addr_a/b/c` | `bit [31:0]` | sim | Endereços válidos (§5.2). Os testes dirigidos da v0.1 ligam `c_addr_fixed` |
| `inj` | `mm_inj_e` | sim | Defeito escrito na caixa: `INJ_NONE`, `DIM0_M/N/K`, `MISAL_A/B/C`, `SLV_A/B/C`, `DEC_A/B/C`, `SLV_A_PARTIAL` (A começa na DMEM e sai dela), `DIM0_MISAL` (prioridade DIM > ALIGN), `READ_WRITE` (prioridade READ > WRITE) |
| `sr_delay` | `int unsigned` | sim | `MB_SR_DELAY` (`F_SOFT_RESET`), até 4000 voltas |
| `reset_mid`, `reset_delay`, `reset_len` | `bit`, `int unsigned` | sim | Reset no meio do job: atraso de 20–20 000 ciclos depois de `MB_STATE = RUN`, duração de 20–200 ciclos |
| `asz`, `bsz`, `csz` | `int unsigned` | sim | Tamanho em bytes de A, B e C + guarda (para as constraints de endereço) |
| `mb_m/n/k`, `mb_addr_a/b/c` | `bit [31:0]` | via `post_randomize` | O que vai para a caixa: igual aos campos reais, a não ser pelo defeito de `inj` |

**Constraints:**
- `c_dims_hw` (sempre ligada) e `c_dims_range`: `m`, `n`, `k` em `[1:64]` (U11; os dirigidos desligam `c_dims_range` e `c_dims_dist`).
- `c_dims_dist`, com T vindo do cfg do agente: `dist { 1 := 2, [2:T-1] := 2, T := 3, T+1 := 3, [T+2:64] :/ 10 }` para cada dimensão (sem `[2:T-1]` quando T = 2). Favorece tiles parciais, tile exato e um tile a mais.
- `c_flags`: `flags dist { F_IRQ := 6, 0 := 2, F_IRQ|F_CONTEND := 1, F_CONTEND := 1 }`.
- `c_data_mode`: `RANDOM := 6` e os demais modos com peso 1.
- `c_inj_default` (`inj == INJ_NONE`) e `c_reset_default` (`reset_mid == 0`): desligadas só nos testes de erro, aborto e reset.
- `c_ctrl_fields`: `sr_delay = 0` sem `F_SOFT_RESET`; `reset_delay`/`reset_len` = 0 sem `reset_mid`.
- `c_busy_wr`: com `F_BUSY_WR`, `inj == INJ_NONE` e M, N, K ≥ T (U24).
- `c_sizes`: `asz = m·⌈k/4⌉·4`, `bsz = k·⌈n/4⌉·4`, `csz = 4·m·n + 4`.
- `c_addr_fixed` e `c_addr_valid`: §5.2.
- `c_order`: `solve m, n, k before data_mode`; dimensões antes dos tamanhos; tamanhos antes dos endereços; `inj` antes de `addr_a`.

**`post_randomize`** dimensiona e preenche `a` e `b` conforme o `data_mode`:

| `data_mode` | Conteúdo de A e B |
|---|---|
| `RANDOM` | `$urandom` em −128…127 |
| `EXTREMES` | Só −128 e 127 |
| `ZEROS` | Tudo 0 |
| `ONES` | Tudo 1 (C = K em todo elemento) |
| `IDENTITY` | A aleatória e B = identidade (C = A em int32) |
| `ALT_SIGN` | Sinal alternado por posição |
| `SMALL` | Valores em −2…2 |
| `NEGATIVE` | Só negativos, −127…−1 |
| `MIN_ALL` | Tudo −128: com K = 64, \|C\| = 64·2¹⁴ = 2²⁰, o maior possível (LIM-23, VREQ-17) |

A semente vem do `-svseed`, então o conteúdo é reprodutível. Por último, o `post_randomize` chama `apply_inj()`, que monta os campos `mb_*` da caixa.

**Métodos:** `convert2string` (dims, flags, modo e as primeiras linhas de A e B), `do_copy`, `do_compare` (dims, flags e A/B elemento a elemento), `do_print`. Field macros só nos campos escalares.

### 6.2 `mm_obs_item`: observado (`uvm_sequence_item`)

Montado **só** com o que o monitor lê do DUT. O mesmo tipo leva o esperado do reference model ao scoreboard.

| Campo | Origem (monitor) | Uso |
|---|---|---|
| `job_id` | `MB_DOORBELL` no início do job | Pareia obs × exp no scoreboard |
| `m`, `n`, `k`, `flags`, `addr_a/b/c`, `sr_delay` | Entrada da caixa (com o defeito, se houver) | Ref model, cobertura |
| `a[][]`, `b[][]` (int8) | DMEM, por `ADDR_A/B` e strides; fora da DMEM o elemento não é lido (fica 0) | Ref model, cobertura |
| `c[][]` (int32) | DMEM, por `ADDR_C` | Comparação |
| `status`, `status_w1c`, `state`, `cycles`, `cyc_compute`, `info`, `wait_count` | Saída da caixa | Desfecho, checagens, cobertura |
| `busy_status`, `rb_addr_a`, `rb_dim_m` | Saída da caixa (`F_BUSY_WR`) | `SB_BUSY` |
| `scratch_before[32]`, `scratch_after[32]` | `MB_SCRATCH` no início e no fim | `SB_SCRATCH` |
| `irq_seen` | Pino `irq` entre `RUN` e `MB_END` | `SB_IRQ`, cobertura |
| `halt_at_end` | Pino `halt` no fim do job | `SB_HALT` (LIM-16) |
| `after_reset` | Houve `rst_n = 0` desde o job publicado anterior | `cg_seq` |
| `guard`, `guard_valid` | Palavra em `ADDR_C + 4·M·N`, se estiver na DMEM | `SB_GUARD` |
| `contention` | Ciclos de disputa CPU × DMA na DMEM durante o job (contador do `top_tb`) | `cg_bus` |
| `stall_on` | `+STALL` ligado | `cg_bus` |
| `x_a`, `x_b`, `x_c`, `x_mb`, `x_any` | Elementos ou palavras com X/Z em A, B, C, na saída da caixa e na DMEM inteira | `SB_X` (LIM-03) |
| `mem_diff[$]` | Toda palavra da DMEM que mudou entre o início e o fim do job (endereço, antes, depois), sem filtro | `SB_MEM` (LIM-04) |
| `start_time`, `end_time`, `timeout` | Monitor | Log, menor duração de job (LIM-11), término |
| `exp_outcome`, `exp_abort_ok`, `exp_c_valid`, `exp_cycles_max`, `exp_allow[$]` | **Só no item do ref model** | Desfecho esperado, se o aborto é aceito, se C é comparada, teto de `CYCLES` e regiões que o job pode escrever |

**Métodos:** `obs_outcome()` (desfecho pelo `STATUS`: `0x00` = `OC_ABORT`; sem `ERROR` = `OC_OK`; senão, pelo `ERR_CODE`), `convert2string` (dims, endereços, `STATUS`, `W1C`, `CYCLES`, `WAIT`, irq, disputa, número de mudanças na DMEM e um resumo de C), `do_copy` (inclui `mem_diff` e `exp_allow`), `do_compare` (C elemento a elemento + `status`, `status_w1c`, `info`, `cyc_compute`), `do_print`.

O scoreboard usa uma comparação própria (§11) para conseguir reportar linha e coluna. O `do_compare` serve para o `compare()` genérico e para os testes do próprio ambiente.

---

## 7. Componentes

### 7.1 `mm_if` (interface)

| Item | Descrição |
|---|---|
| Sinais | `clk` (gerado no `top_tb`), `rst_n` (dirigido pelo driver), `irq` e `halt` (saídas do DUT) |
| Contadores (dirigidos pelo `top_tb`) | `rtl_assert_fail` (`n_fail` do `dma_assert`, LIM-01), `axi_violations` (soma das violações dos `axi_checker`, LIM-05), `contention_cycles` (ciclos com CPU e DMA pedindo a DMEM ao mesmo tempo, `cg_bus`) |
| `task imem_load(string file)` | `$readmemh` no array da IMEM |
| `task dmem_clear()` | Zera os 16K de palavras da DMEM |
| `task dmem_write(bit [31:0] addr, bit [31:0] data)` | Escreve uma palavra, com índice `(addr − 0x1000_0000) >> 2` |
| `task dmem_write4(bit [31:0] addr, logic [31:0] data)` | Escrita em 4 estados; só o autoteste `MM_ENV_CHECK_X` usa |
| `function bit [31:0] dmem_read(bit [31:0] addr)` | Lê uma palavra em 2 estados; só para o polling da caixa |
| `function logic [31:0] dmem_read4(bit [31:0] addr)` | Lê uma palavra em 4 estados, preservando X/Z (LIM-03) |
| `function void dmem_snapshot(ref logic [31:0] s[])` | Cópia da DMEM inteira em 4 estados (LIM-04) |
| `task wait_clks(int n)` | `repeat (n) @(posedge clk)` |
| Clocking blocks | `drv_cb` (saída `rst_n`) e `mon_cb` (entradas `irq` e `halt`) |

### 7.2 `mm_agent_cfg` (`uvm_object`)

| Campo | Padrão | Descrição |
|---|---|---|
| `vif` | — | `virtual mm_if`, do `uvm_config_db` |
| `is_active` | `UVM_ACTIVE` | Com `UVM_PASSIVE`, o agente só cria o monitor |
| `array_size` | 4 | T; usado nas constraints e no esperado de `INFO`/`CYC_COMPUTE` |
| `pingpong` | 1 | Usado no esperado de `INFO` |
| `fw_hex` | `build/fw/firmware.hex` | `+FW_HEX=` |
| `stall` | 0 | `+STALL`: backpressure no M1 e na S0 (registrado em cada item, para o `cg_bus`) |
| `job_timeout_cycles` | 0 (automático) | `+JOB_TIMEOUT=` fixa o limite por job. Com 0, `job_timeout(m, n, k)` = 4 × teto de `CYCLES` + 100 000 ciclos (U25). Usado no driver e no monitor |
| `poll_period` | 16 | Ciclos entre leituras de backdoor da caixa |
| `cyc_kr_x10`, `cyc_k0` | 140, 400 | Constantes do teto de `CYCLES` (§11.3): `Kr = cyc_kr_x10 / 10` ciclos por palavra, `K0` ciclos fixos |
| `cyc_bound_scale` | 100 | `+CYC_BOUND_SCALE=<pct>`: escala do teto; só o autoteste usa (0 força `SB_CYCLES`) |

Funções: `cyc_compute(m, n, k)`, `words_rd(m, n, k)`, `cycles_bound(m, n, k)` e `job_timeout(m, n, k)` (§11.3).

### 7.3 `mm_sequencer`

`typedef uvm_sequencer #(mm_job_item) mm_sequencer;`. O agente o cria no `build_phase`, por factory.

### 7.4 `mm_driver` (`uvm_driver #(mm_job_item)`)

```
forever:
  get_next_item(req)
  se 1º item:  rst_n = 0; imem_load(fw_hex); dmem_clear(); espera 10 ciclos
  senão:       espera MB_STATE == IDLE  (timeout → uvm_fatal DRV_TIMEOUT)
  se req.kind == EXIT:  MB_DOORBELL = MB_EXIT; espera MB_END == MB_EXIT; item_done; continua
  se req.kind == RESET: do_reset(reset_len); n_reset_idle++; item_done; continua
  escreve A e B nos endereços reais, com o layout do README §3.3 (padding com 0; só as palavras dentro da DMEM)
  preenche C com C_POISON e escreve a palavra-guarda em ADDR_C + 4·M·N (só dentro da DMEM)
  escreve MB_FLAGS, MB_ADDR_A/B/C, MB_DIM_M/N/K (os valores mb_*, com o defeito de inj) e MB_SR_DELAY
  job_id++ ; escreve MB_DOORBELL = job_id            ← sempre por último
  se 1º item: rst_n = 1
  se reset_mid:
      espera MB_STATE == RUN; conta reset_delay ciclos olhando MB_END a cada ciclo
      se o job já terminou: espera 2·poll_period; do_reset; n_reset_idle++   (U23)
      senão:                do_reset; n_reset_mid++                          (o monitor descarta o job)
      item_done; continua
  espera MB_END == job_id  (timeout job_timeout(m, n, k) → uvm_fatal DRV_TIMEOUT)
  espera 2·poll_period (o monitor lê C antes do próximo job)
  item_done

do_reset(len): rst_n = 0; com o sistema em reset, zera MB_DOORBELL e MB_END e põe
               MB_STATE = ST_RESET por backdoor; solta rst_n depois de len ciclos;
               espera MB_STATE == IDLE (20 000 ciclos)
```

O driver **não** publica nada e **não** fala com o monitor. A espera pelo `MB_END` serve só para não escrever o próximo job sobre o atual. Os contadores `n_reset_mid` e `n_reset_idle` só são lidos pelo `mm_base_test` no `check_phase` (§10).

### 7.5 `mm_monitor` (`uvm_monitor`, passivo)

```
em paralelo, sempre: a cada borda, rst_n = 0 → rst_seen = 1 (e, se irq = 1, uvm_error SB_RST)
forever:
  espera rst_n = 1, MB_STATE == RUN e MB_DOORBELL ∉ {último job visto, MB_EXIT, 0}   (laço por poll_period)
  snap0 = cópia da DMEM inteira (o START vem centenas de ciclos depois do RUN: nada foi escrito ainda)
  t0 = $time ; job = MB_DOORBELL
  lê MB_FLAGS, MB_ADDR_*, MB_DIM_*, MB_SR_DELAY; lê A e B da DMEM em 4 estados (conta X/Z)
  em paralelo: irq = 1 em alguma borda → irq_seen = 1
  espera MB_END == job  (timeout job_timeout(m, n, k) → uvm_error MON_TIMEOUT, timeout = 1)
  se rst_n caiu durante o job: descarta (n_reset_discard++), não publica
  lê a saída da caixa, halt, C (4 estados) e a palavra-guarda
  snap1 = cópia da DMEM; mem_diff = toda palavra com snap1 !== snap0; x_any = palavras com X/Z
  ap.write(obs)
report_phase: jobs publicados, descartados por reset e menor duração de job (LIM-11)
```

- Na primeira espera não há timeout, porque a duração do teste é limitada pelo teste.
- Ignora o job `MB_EXIT`.
- Também publica o item com `timeout = 1`, para o scoreboard contar a operação como falha.
- **Limite do polling (LIM-11):** o monitor lê a caixa a cada 16 ciclos. Um job mais curto que isso poderia começar e terminar entre duas leituras. O menor job medido na regressão das 6 configurações (do `MB_STATE = RUN` ao `MB_END`, 14/12/2026) é de **416 ciclos** sem `+STALL` e 448 com `+STALL`, igual nas 6 configurações (o tempo do próprio firmware domina os jobs mais curtos), 26 vezes o período: nenhum job passa despercebido. O valor sai no log de todo teste (`[MON] ... menor job`).

### 7.6 `mm_agent` (`uvm_agent`)

- `build_phase`: busca o `mm_agent_cfg` no `config_db`, cria o monitor e, se `UVM_ACTIVE`, o sequencer e o driver.
- `connect_phase`: `driver.seq_item_port.connect(sequencer.seq_item_export)`. Repassa `monitor.ap` como `agent.ap`.

### 7.7 `mm_ref_model` (`uvm_component`)

- **Entrada:** `uvm_analysis_imp #(mm_obs_item)`.
- **Saída:** `uvm_analysis_port #(mm_obs_item) ap`.
- **Em `write(obs)`:** clona o item e preenche o esperado só com a configuração lida da caixa e com A e B lidas da DMEM:
  - `exp_outcome = classify(obs)` (§11.2) e `exp_abort_ok = F_SOFT_RESET`;
  - `status`/`status_w1c` do desfecho (`status_of`, tabela do §11.2);
  - só no desfecho OK: `c[i][j] = Σk int'(a[i][k]) * int'(b[k][j])`, em `int` (32 bits com sinal): soma com wrap em complemento de 2, igual ao `golden.py` e ao acumulador;
  - `state = 1` (IDLE), `guard = 0xDEAD_BEEF`;
  - `info = {3'b0, PINGPONG, 4'd2, 8'd32, 8'd8, 8'(T)}`, que dá `0x1220_0804` para T = 4 e `PINGPONG = 1`;
  - `cyc_compute = ⌈M/T⌉ · ⌈N/T⌉ · ⌈K/T⌉ · (3T − 1)` (tiles × blocos × latência do tile); 0 em `ERR_DIM`/`ERR_ALIGN`;
  - `exp_cycles_max = cfg.cycles_bound(m, n, k)` (§11.3);
  - `irq_seen = flags[0]` (o scoreboard tira o caso do aborto);
  - `exp_allow`: regiões da DMEM que o job pode escrever (§11.2).
- Publica o esperado em `ap`.
- Funções estáticas, usadas também pelo scoreboard e pela cobertura: `mat_bytes`, `classify`, `err_code`, `status_of`, `add_region`.

### 7.8 `mm_scoreboard` (`uvm_scoreboard`)

Descrito em §11.

### 7.9 `mm_coverage` (`uvm_subscriber #(mm_obs_item)`)

Descrito em §12. Só é criado com cobertura habilitada (`cov_enable`, que vem de `+COV`).

### 7.10 `mm_env` e conexões TLM

`mm_env` cria `agent`, `ref_model`, `scoreboard` e `coverage` por `type_id::create`, a partir de um `mm_env_cfg` (`agent_cfg`, `cov_enable`).

| Origem | Destino | Tipo | Onde |
|---|---|---|---|
| `driver.seq_item_port` | `sequencer.seq_item_export` | `mm_job_item` | `mm_agent::connect_phase` |
| `agent.ap` (= `monitor.ap`) | `ref_model.analysis_export` | `mm_obs_item` | `mm_env::connect_phase` |
| `agent.ap` | `scoreboard.obs_fifo.analysis_export` | `mm_obs_item` | `mm_env::connect_phase` |
| `ref_model.ap` | `scoreboard.exp_fifo.analysis_export` | `mm_obs_item` | `mm_env::connect_phase` |
| `agent.ap` | `coverage.analysis_export` | `mm_obs_item` | `mm_env::connect_phase` |

### 7.11 `top_tb` (módulo)

- Gera `clk` (10 ns) e instancia `top #(.ARRAY_SIZE(`T), .PINGPONG(`PP))` e o `mm_if`.
- `uvm_config_db #(virtual mm_if)::set(null, "uvm_test_top", "vif", vif)`.
- `run_test()`.
- Com `+SHM`: `$shm_open` + `$shm_probe("AS")` para o SimVision.
- **Pinos e contadores do `mm_if`** (por referência hierárquica, permitida só aqui, VREQ-14):
  - `vif.halt` = pino `halt` da CPU (LIM-16);
  - `vif.rtl_assert_fail` = `u_dut.u_dma.u_assert.n_fail` (com `DMA_ASSERT`, LIM-01);
  - `vif.axi_violations` = soma das `violations` dos `axi_checker` (LIM-05);
  - `vif.contention_cycles`: conta os ciclos em que o M0 (CPU) e o M1 (DMA) pedem ao mesmo tempo endereços da DMEM (prefixo `0x1`) no xbar (`cg_bus`).
- **`axi_checker`** (`tb/common/axi_checker.v`, macro `MM_AXI_CHK`), U10: M0 (adapter ↔ xbar), M1 do lado do xbar, S0 do lado do xbar e S1 (registradores do DMA). Com `MM_STALL`, mais dois: M1 do lado do DMA e S0 do lado da DMEM, um de cada lado do `axi_rand_stall`. Respostas SLVERR e DECERR são legais para o checker.
- **Autotestes** (só com o define, §13.3): `MM_ENV_CHECK_ASSERT` soma 1 ao contador das assertions e dá um `$error("H1: autoteste ...")` aos 2 µs; `MM_ENV_CHECK_AXI` soma 1 às violações e imprime uma linha `AXI_CHECKER(autoteste) VIOLACAO` aos 2 µs.

### 7.12 `axi_rand_stall` no `top.v` (`MM_STALL`, U10)

- Só existe com `-define MM_STALL`, que o `sim/Makefile` sempre passa na compilação do UVM. Sem o define (TBs da raiz, síntese), o `top.v` é o original, texto idêntico no ramo `` `else ``.
- Duas instâncias de `tb/common/axi_rand_stall.v`: `u_stall_m1`, entre o DMA (master) e a porta M1 do xbar; e `u_stall_s0`, entre a porta S0 do xbar e o `axi_mem_ctrl`.
- `enable` = `$test$plusargs("STALL")`. Sem `+STALL`, os dois são transparentes.
- Semente: `+STALL_SEED=<n>`; sem ela, `+SEED`; sem nenhuma, 1. A S0 usa a semente `^ 0x5A5A_A5A5`, para os dois não pararem juntos.

---

## 8. Sequência de um job

![Sequência de um job no ambiente UVM](../img/uvm_sequencia.svg)

Fonte editável: [`../img/uvm_sequencia.drawio`](../img/uvm_sequencia.drawio). O detalhe dentro do DMA e do acelerador está em [`../img/sequencia.svg`](../img/sequencia.svg).

1. A sequence cria o item (`start_item` / `randomize` / `finish_item`), e o driver o recebe por `get_next_item`.
2. **1º job:** o driver segura `rst_n = 0`, carrega o firmware na IMEM e zera a DMEM.
3. O driver escreve A, B, C zerada, a palavra-guarda e a entrada da caixa. Por último, escreve `MB_DOORBELL = job`. No 1º job, solta o reset nesse ponto.
4. O firmware vê `MB_DOORBELL ≠ MB_END`, marca `MB_STATE = RUN`, programa `ADDR_*`/`DIM_*` e dá `START` (com `IRQ_EN` se `F_IRQ`).
5. O monitor vê `RUN` e lê a configuração, A e B.
6. O DMA e o acelerador fazem os tiles. A CPU espera em `wfi`, em polling ou disputando a DMEM (`F_CONTEND`).
7. `irq` sobe (`F_IRQ`). A CPU acorda, lê `STATUS`, `CYCLES`, `CYC_COMPUTE` e `INFO`, dá o W1C, grava a saída da caixa e, por último, `MB_END = job`.
8. O driver vê `MB_END == job` e dá `item_done`. O monitor vê o mesmo, lê C, a saída e a guarda, e publica.
9. O reference model calcula o esperado e o publica. O scoreboard compara e a cobertura amostra.
10. **Fim do teste:**
    - o teste envia um item `EXIT`, e o firmware responde com `MB_END = MB_EXIT` e para em `ebreak`;
    - o teste derruba a objeção depois de um `drain_time` de 1000 ns;
    - o `check_phase` do scoreboard confere que não sobrou nada.

**Timeouts:**
- por job: `cfg.job_timeout(m, n, k)` no driver e no monitor (U25; `+JOB_TIMEOUT` fixa um valor);
- global: `+GLOBAL_TIMEOUT_NS` → `uvm_top.set_timeout`. O padrão do teste é 50 ms simulados; o `sim/Makefile` passa 500 ms com T = 2, 250 ms com T = 4 e 125 ms com T = 8. Só pega travamento: cada job já tem o próprio limite;
- `halt`: depois do `MB_EXIT`, o teste espera até 200 ciclos pelo pino `halt` (`TEST_HALT`, LIM-16).

---

## 9. Sequences (`verif/agents/mm_agent/mm_seq_lib.sv`)

| Sequence | Tipo | Conteúdo |
|---|---|---|
| `mm_base_seq` | base | `cfg` do agente, contador estático `n_sent` (jobs entregues, sem `EXIT`/`RESET`) e as tarefas, todas com `start_item`/`randomize() with {...}`/`finish_item`: `send_job` (dirigido, mapa fixo), `send_job_ra` (dirigido, endereços aleatórios), `send_job_at` (endereços dados), `send_err_job` (`inj`), `send_sr_job` (`F_SOFT_RESET` + atraso), `send_reset_mid_job`, `send_idle_reset` (item `RESET`) e `send_rand_job` |
| `mm_case_seq` | dirigida | Casos do golden (README §8): 2×2×2, 4×4×4, 6×5×7, 8×8×8 `EXTREMES`, 1×1×1, 3×64×3, mais 16×16×16 |
| `mm_edge_dims_seq` | dirigida | Para cada dimensão, valores {1, T−1, T, T+1, 2T, 2T+1} com as outras fixas em T+1. Mais 1×64×1, 64×1×64 e 64×64×64 |
| `mm_data_seq` | dirigida | 8×8×8 e 6×5×7 em cada um dos 9 `data_mode`; `EXTREMES` com K = 64; `NEGATIVE` com K = 64; `MIN_ALL` 4×64×4 (\|C\| = 2²⁰) |
| `mm_dim_cross_seq` | dirigida | M = N e K em todas as categorias {1, T−1, T, 2T, T+1, 40} (6 × 6 jobs): `x_m_k`, `x_n_k` |
| `mm_dim_mn_seq` | dirigida | Todos os pares de categoria de M e N, com K percorrendo as categorias e endereços aleatórios (6 × 6 jobs): `x_m_n` (LIM-21) |
| `mm_wait_mode_seq` | dirigida | O mesmo job (6×5×7) com `F_IRQ`, polling, `F_IRQ \| F_CONTEND` e `F_CONTEND` |
| `mm_golden_seq` | dirigida | Vetores do `model/golden.py` (`sim/golden.list`), comparados também com o C do Python (`mm_golden_test`) |
| `mm_addr_seq` | dirigida | A logo depois da caixa; A\|B\|C contíguos e em ordem invertida; A e C adjacentes; C terminando no fim da DMEM (8×8×8 e 64×64×64); cada região cruzando 4 KiB; B e C adjacentes no fim; mais 20 jobs com dimensões e endereços aleatórios (LIM-12, CEN-10) |
| `mm_err_seq` | dirigida | Cada `inj` em `wfi` e em polling, cada um seguido de um job válido (CEN-01..04, 06); `SLV_A_PARTIAL` com 40×24×33 e `DEC_C` com `F_CONTEND`, cada um seguido de job válido |
| `mm_soft_reset_seq` | dirigida | `F_SOFT_RESET` com `MB_SR_DELAY` ∈ {0, 3, 40, 200, 800, 4000} em 16×16×16 (`F_IRQ`) e 24×31×9 (polling), cada um seguido de job válido; 1×1×1 com 4000 (DONE antes do aborto); 1×1×1 em polling com {0, 5, 20, 50, 200}, seguidos de 2×2×2 (bins `x_sr done,zero/curto/medio`: em T = 4 o job 1×1×1 leva 52 ciclos de DMA e termina antes do aborto mesmo com atraso 0; em T = 8 leva 83 ciclos e o atraso 0 ainda aborta, U29); 64×64×64 com 800 (`abort,longo` em qualquer T), seguido de 5×6×7; aborto num job com erro de leitura; `F_SOFT_RESET` com `F_BUSY_WR` (CEN-07) |
| `mm_busy_wr_seq` | dirigida | Com `tb = max(T, 4)` (U24): `F_BUSY_WR` com (M, N, K) = (tb, tb, tb) e (2tb+1, tb+1, 40), em cada modo de espera, cada um seguido de um job normal (T+1, 2T+1, T) (CEN-08) |
| `mm_reset_seq` | dirigida | Job OK; reset no meio de 32×32×32 com atraso ∈ {20, 150, 1500, 6000, 15000} ciclos e duração crescente, cada um seguido de job; dois resets ociosos, cada um seguido de job (CEN-09, LIM-15) |
| `mm_rand_seq` | aleatória | `num_jobs` (`+NUM_JOBS`, padrão 20) jobs com todos os campos aleatórios, dimensões até 64 e endereços aleatórios |
| `mm_rand_full_seq` | aleatória | `num_jobs` jobs com sorteio do tipo: 45 % normal, 25 % com `inj`, 12 % `F_SOFT_RESET`, 10 % `F_BUSY_WR`, 5 % reset no meio do job (M, N, K ≥ 16), 3 % reset ocioso |
| `mm_exit_seq` | controle | Um item `kind = EXIT` |

---

## 10. Plano de testes (`verif/tests/`)

`mm_base_test`:
- cria o `mm_env_cfg` e o `mm_agent_cfg` (lê `+FW_HEX`, `+JOB_TIMEOUT`, `+CYC_BOUND_SCALE`, `+NUM_JOBS`, `+SEED`, `+GLOBAL_TIMEOUT_NS`, `+STALL` e `+COV`) e cria o `mm_env`;
- no `end_of_elaboration_phase`, imprime a topologia (`uvm_top.print_topology()`);
- no `run_phase`: levanta a objeção, roda `main_seq()` (virtual), roda o `mm_exit_seq`, espera o pino `halt` por até 200 ciclos (`TEST_HALT`) e derruba a objeção;
- no `check_phase`: `TEST_JOBS` (jobs comparados + descartados por reset ≠ jobs entregues), `TEST_RESET` (resets no meio do job no driver ≠ descartes no monitor), `RTL_ASSERT` (`vif.rtl_assert_fail ≠ 0`) e `AXI_PROTO` (`vif.axi_violations ≠ 0`);
- no `report_phase`, imprime o veredito (§14.3).

Contagem de jobs: medida na regressão T = 4, PP = 1 (a dos testes com reset é a de jobs comparados; os descartados aparecem no log do monitor).

| Teste | Sequences | Objetivo | VREQ | Resultado esperado |
|---|---|---|---|---|
| `mm_smoke_test` | `send_job(6, 7, 5, F_IRQ, RANDOM)` | Caminho completo sequence → driver → DUT → monitor → scoreboard (caso 3) | 01–08, 27 | TEST PASS, 1 job, 42 elementos |
| `mm_cases_test` | `mm_case_seq` | Casos do golden model | 21, 23, 25 | TEST PASS, 7 jobs |
| `mm_edge_dims_test` | `mm_edge_dims_seq` | Dimensões de borda e tiling, inclusive 64 | 21, 25 | TEST PASS, 21 jobs |
| `mm_dim_cross_test` | `mm_dim_cross_seq` | Pares de categoria M × K e N × K | 21, 25 | TEST PASS, 36 jobs |
| `mm_dim_mn_test` | `mm_dim_mn_seq` | Pares de categoria M × N (LIM-21) | 21, 25 | TEST PASS, 36 jobs |
| `mm_data_test` | `mm_data_seq` | Valores extremos, zeros, identidade, sinais, só negativos, \|C\| = 2²⁰ | 17, 22 | TEST PASS, 21 jobs |
| `mm_wait_modes_test` | `mm_wait_mode_seq` | `wfi` × polling × disputa da DMEM; `irq_seen` de acordo com `F_IRQ` | 23, 36 | TEST PASS, 4 jobs |
| `mm_golden_test` | `mm_golden_seq` | C do DUT igual ao do `model/golden.py`, além do ref model | 23 | TEST PASS, 9 jobs |
| `mm_addr_test` | `mm_addr_seq` | Mapa de endereços (LIM-12, CEN-10) | 35, 41 | TEST PASS, 27 jobs |
| `mm_err_test` | `mm_err_seq` | `ERR_CODE` 1–4, prioridades, job válido depois (CEN-01..04, 06) | 37 | TEST PASS, 64 jobs |
| `mm_soft_reset_test` | `mm_soft_reset_seq` | Aborto em vários instantes e DONE antes do aborto (CEN-07) | 38 | TEST PASS, 38 jobs |
| `mm_busy_wr_test` | `mm_busy_wr_seq` | Escritas com `BUSY = 1` ignoradas (CEN-08) | 39 | TEST PASS, 12 jobs |
| `mm_reset_test` | `mm_reset_seq` | Reset no meio do job e entre jobs (CEN-09) | 40 | TEST PASS, 8 jobs comparados e 5 descartados |
| `mm_rand_test` | `mm_rand_seq` | Aleatório reprodutível por seed, dimensões até 64, endereços aleatórios | 21, 22, 28, 41 | TEST PASS, `NUM_JOBS` jobs (30 na regressão) |
| `mm_rand_full_test` | `mm_rand_full_seq` | Aleatório com todos os desfechos | 37–40 | TEST PASS, `NUM_JOBS` jobs (40 na regressão, menos os descartados por reset) |

**Regressão** (`sim/regress.list`, a mesma nas 6 configurações):
- cada dirigido com seed 1; os testes de endereço, erro, aborto, `BUSY_WR`, reset, borda e modos de espera também com seed 2 e `+STALL`;
- `mm_rand_full_test` com 4 seeds (2 com `+STALL`);
- `mm_rand_test` com 10 seeds fixas (5 com `+STALL`) e `NEW_SEEDS` seeds novas (U16), gravadas no `regress.log`;
- todos com `COV=1`;
- as bases de cobertura juntadas no IMC, por configuração e na união (§12.8).

**Teste negativo:** `mm_smoke_test` compilado com `INJECT_BUG` (§13). Tem de terminar em TEST FAIL e fica fora da contagem de aprovação.

---

## 11. Scoreboard e reference model

### 11.1 Fonte do valor esperado

Só o `mm_ref_model` (§7.7). Ele usa M, N, K, A e B **observados** na DMEM e nunca C, `STATUS` ou qualquer outra saída do DUT. A aritmética é int8 × int8 → int32 com sinal e wrap em complemento de 2, a mesma do acumulador (`rtl/accel/pe.v`) e do `model/golden.py` (README §2.1). Com K ≤ 64 não há overflow, mas o wrap é implementado de qualquer forma, porque o tipo `int` garante.

### 11.2 Desfecho esperado

O ref model classifica o job só pela configuração lida da caixa, na prioridade do `dma_ctrl.v` (CHECK e RUN):

1. alguma dimensão 0 → `ERR_DIM` (código 1);
2. `ADDR_A/B/C[1:0] ≠ 0` → `ERR_ALIGN` (2);
3. alguma palavra lida de A ou de B fora da DMEM → `ERR_READ` (3). O motor de leitura lê só as linhas válidas e, em cada uma, as palavras que cobrem as colunas: o tamanho lido é `(linhas − 1)·STRIDE + STRIDE` (`mat_bytes`). Fora da DMEM, prefixo `0x1` com `addr[27:16] ≠ 0` dá SLVERR (`axi_mem_ctrl`) e prefixo diferente de `0x1`/`0x4` dá DECERR (xbar);
4. alguma palavra de C fora da DMEM → `ERR_WRITE` (4);
5. senão, `OK`.

Com `F_SOFT_RESET`, o aborto também é aceito, porque o instante é decidido pelo DUT (o job pode terminar antes do `SOFT_RESET`; §9, `mm_soft_reset_seq`).

| Desfecho | `MB_STATUS` | `MB_STATUS_W1C` | irq | C | `CYC_COMPUTE` | Regiões que o job pode escrever |
|---|---|---|---|---|---|---|
| OK | `0x02` | `0x00` | `= F_IRQ` | `== A × B` | `= ⌈M/T⌉·⌈N/T⌉·⌈K/T⌉·(3T−1)` | Saída da caixa, C, rascunho (se `F_CONTEND`) |
| `ERR_DIM`, `ERR_ALIGN` | `(código<<4) \| 0x06` | `código<<4` | `= F_IRQ` | Não comparada (o DUT não gera tráfego) | `≤ 0` | Saída da caixa, rascunho |
| `ERR_READ`, `ERR_WRITE` | `(código<<4) \| 0x06` | `código<<4` | `= F_IRQ` | Não comparada (MAS §13.2: "C fica parcialmente escrito") | `≤` fórmula | Saída da caixa, C ∩ DMEM, rascunho |
| ABORT | `0x00` | `0x00` | 0 | Não comparada | `≤` fórmula | Saída da caixa, C ∩ DMEM |

O valor `0x46` do código 4 confere com o MAS §16.4 item 4. Em todos os desfechos, `MB_STATE = 1` e `INFO` igual ao da configuração.

### 11.3 Teto de `CYCLES` e checagens da espera (U14, LIM-06)

- Em todo job: `CYC_COMPUTE ≤ CYCLES`.
- Job OK: `CYCLES ≤ teto`, com
  - `teto = CYC_COMPUTE_esperado + Kr·(w_rd + w_wr) + K0`;
  - `w_rd = ⌈M/T⌉·⌈N/T⌉·⌈K/T⌉·2·T·⌈T/4⌉` (palavras de A e B lidas: cada tile recarrega o bloco T×T de A e de B);
  - `w_wr = M·N` (palavras de C);
  - `Kr = 14,0` ciclos por palavra e `K0 = 400` ciclos (`mm_agent_cfg.cyc_kr_x10`, `cyc_k0`). Valores e calibração no §11.5.
- `MB_WAIT_COUNT ≥ 1` no polling, no `F_CONTEND` e no aborto (o firmware lê o `STATUS` pelo menos uma vez). No modo `wfi` o valor só é registrado e coberto: 0 é legítimo quando o DONE chega antes do 1º `wfi`.
- `F_CONTEND` (sem aborto): Σ`scratch_after` − Σ`scratch_before` = `MB_WAIT_COUNT`. O rascunho acumula entre jobs; o firmware nunca o zera. Sem `F_CONTEND`, o rascunho tem de ficar igual (coberto pelo `SB_MEM`).

### 11.4 Funcionamento

- Duas `uvm_tlm_analysis_fifo #(mm_obs_item)`: `obs_fifo` e `exp_fifo`.
- `run_phase`: `forever { obs_fifo.get(o); exp_fifo.get(x); compare(o, x); }`.
- **Comparação por job**, nesta ordem (cada mensagem tem o autoteste que a prova no §13.3):

| # | Mensagem | Condição |
|---|---|---|
| 1 | `SB_ORDER` | `job_id` diferente entre observado e esperado. O par **não** é comparado, para não gerar uma cascata de `SB_C` (LIM-10) |
| 2 | `SB_TIMEOUT` | Job sem `MB_END` (o par não é comparado) |
| 3 | `SB_OUTCOME` | Desfecho observado (pelo `MB_STATUS`) fora do esperado (ou do aborto, com `F_SOFT_RESET`). O resto é conferido contra o esperado |
| 4 | `SB_STS` | `MB_STATUS`, `MB_STATUS_W1C` ou `MB_STATE` diferentes da tabela do §11.2 |
| 5 | `SB_C` | Só no OK: C[i][j] diferente do esperado, com linha, coluna, esperado e obtido. Até 10 mensagens por job; as demais são contadas |
| 6 | `SB_C_UNWRITTEN` | Só no OK: o elemento divergente tem o valor de preenchimento `C_POISON` (U20, LIM-02) |
| 7 | `SB_X` | X/Z em A, B, C, na saída da caixa ou em qualquer palavra da DMEM (LIM-03) |
| 8 | `SB_MEM` | Palavra da DMEM alterada fora das regiões do §11.2 (LIM-04). Até 10 mensagens por job |
| 9 | `SB_GUARD` | Palavra-guarda alterada (exceto em `ERR_DIM`/`ERR_ALIGN`, quando está na DMEM) |
| 10 | `SB_INFO` | `INFO` diferente |
| 11 | `SB_CYC` | `CYC_COMPUTE` diferente da fórmula (OK) ou maior que ela (demais desfechos) |
| 12 | `SB_CYCLES` | `CYCLES` fora de `[CYC_COMPUTE, teto]` (§11.3) |
| 13 | `SB_WAIT` | `MB_WAIT_COUNT = 0` no polling, no `F_CONTEND` ou no aborto |
| 14 | `SB_SCRATCH` | `F_CONTEND`: variação da soma do rascunho ≠ `MB_WAIT_COUNT` |
| 15 | `SB_BUSY` | Com `F_BUSY_WR`: `BUSY = 0` no `STATUS` lido, ou `ADDR_A`/`DIM_M` lidos de volta diferentes dos da caixa (as escritas com `BUSY = 1` não foram ignoradas). Sem a flag: os campos do `F_BUSY_WR` na caixa diferentes de 0 |
| 16 | `SB_HALT` | Pino `halt = 1` no fim de um job (LIM-16) |
| 17 | `SB_IRQ` | `irq_seen ≠ F_IRQ` (no aborto, o irq não pode aparecer) |

- Job sem erro → `uvm_info("SB", "job N OK (desfecho) MxKxN cycles=...", UVM_MEDIUM)`.
- **Contadores:** `n_jobs`, `n_ok`, `n_fail`, `n_elem`, `n_elem_err` e `n_outcome[desfecho]`.
- **`check_phase`:** `obs_fifo` ou `exp_fifo` não vazias → `uvm_error("SB_PENDING")` com a quantidade. Teste com `n_jobs == 0` → `uvm_error("SB_EMPTY")`, para que um teste que não comparou nada nunca passe.
- **`report_phase`:**

```
SB: jobs comparados=64 acertos=64 divergencias=0 elementos=... elementos errados=0 pendentes=0
SB: desfechos: OC_OK=32 OC_ERR_DIM=8 OC_ERR_ALIGN=6 OC_ERR_READ=13 OC_ERR_WRITE=5 OC_ABORT=0
```

**Fora do scoreboard** (também derrubam o veredito):

| Mensagem | Onde | Condição |
|---|---|---|
| `SB_RST` | Monitor | `irq = 1` com `rst_n = 0` |
| `MON_TIMEOUT` | Monitor | Job sem `MB_END` dentro de `job_timeout` |
| `DRV_TIMEOUT` (fatal) | Driver | Firmware sem resposta (`MB_STATE`/`MB_END`) |
| `TEST_JOBS`, `TEST_RESET` | `mm_base_test.check_phase` | Contagem de jobs e de resets (§10) |
| `TEST_HALT` | `mm_base_test.run_phase` | `halt` não subiu depois do `MB_EXIT` |
| `RTL_ASSERT` | `mm_base_test.check_phase` | Falhas das assertions H1–H6 do `dma_assert` (LIM-01) |
| `AXI_PROTO` | `mm_base_test.check_phase` | Violações dos `axi_checker` (LIM-05) |
| `==== RTL CHECK FAIL ====` | `sim/Makefile` (alvo `run`) | O log tem `xmsim: *E,`/`*F,` (os `$error` do RTL, inclusive de `dma_c_fifo`, `sram_controller_onchip` e `cpu_axi_adapter`) ou `AXI_CHECKER(`. Força FAIL na regressão mesmo com o UVM em PASS (U17) |

### 11.5 Constantes calibradas

| Constante | Valor | Origem |
|---|---|---|
| `C_POISON` | `0xC5C5_C5C5` | U20: \|valor\| como int32 ≈ 9,8·10⁸ > 2²⁰ |
| `Kr`, `K0` (teto de `CYCLES`) | 14,0 ciclos/palavra, 400 ciclos | Calibradas na implementação: pior `(CYCLES − CYC_COMPUTE)/(w_rd + w_wr)` medido então, vezes 2 de margem. Na regressão final (14/12/2026, 6 configurações, com e sem `+STALL`), o maior uso do teto foi **70,5 %** (T2_PP0, `+STALL`, job 24×46×26: `CYCLES` = 160 705, teto = 228 004), ou seja, margem efetiva de 1,42× nesse caso. Tabela por configuração no [`fechamento_lacunas.md`](analise_limitacoes/fechamento_lacunas.md) §6. O scoreboard imprime o maior uso em todo teste (`SB: maior uso do teto de CYCLES`) |
| `job_timeout` | 4 × teto + 100 000 ciclos | U25 |
| `GLOBAL_TIMEOUT_NS` | 500/250/125 ms (T = 2/4/8) | `sim/Makefile` (só pega travamento) |
| `poll_period` | 16 ciclos | v0.1; menor job medido no §7.5 |
| `NEW_SEEDS` | 5 | U16 |

---

## 12. Modelo de cobertura

`mm_coverage extends uvm_subscriber #(mm_obs_item)` (`verif/env/mm_coverage.sv`). Em `write(t)`, calcula os valores do item e chama `sample()` dos covergroups. **Amostra só o item do monitor**, nunca o do driver: tudo vem do que foi observado no DUT. Itens com `timeout = 1` não são amostrados, e jobs interrompidos por reset nunca são publicados (§7.5). A seguir, T = `cfg.array_size`. Cada covergroup tem `option.name` e `option.per_instance = 1` (sem `*W,CGDEFN`).

**Quem é amostrado em cada grupo** (v0.2):

| Grupo | Itens amostrados | Por quê |
|---|---|---|
| `cg_dims`, `cg_data`, `cg_addr` | Só desfecho OK | Dimensões, dados e endereços válidos; os de erro são cobertos pelo `cg_outcome` |
| `cg_mode` | Todos menos os abortados (U22) | No `wfi`, `MB_WAIT_COUNT = 0` só ocorre em job com erro |
| `cg_outcome`, `cg_seq`, `cg_bus` | Todos os publicados | Desfechos, estado residual e barramento valem para qualquer job |

### 12.1 `cg_dims`: formato da operação e tiling

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_m`, `cp_n`, `cp_k` | `one = {1}`, `lt_t = [2:T−1]`, `eq_t = {T}`, `mult_t` (> T, ≤ 32, múltiplo de T), `non_mult` (> T, ≤ 32, não múltiplo), `big = [33:64]`. `ignore_bins lt_t` com T = 2 (vazio) | Dimensão mínima, tile parcial único, tile exato, vários tiles exatos, tiles com borda (zero-padding e máscara de C) e matrizes grandes |
| `cp_rem_m`, `cp_rem_n`, `cp_rem_k` | `X mod T` = 0 … T−1, cada um **pelo menos 2 vezes** (`option.at_least = 2`, LIM-20) | Cada largura de borda possível no último tile |
| `cp_tiles` | `⌈M/T⌉·⌈N/T⌉`: `{1}`, `[2:4]`, `[5:$]` | Gravação de C de vários tiles, uso do banco C |
| `cp_kblocks` | `⌈K/T⌉`: `{1}`, `[2:3]`, `[4:$]` | `first_k`/`last_k` e acumulação entre blocos (ping-pong) |
| `cp_tiles_max`, `cp_kblocks_max` | `max = ⌈64/T⌉²` e `⌈64/T⌉` (LIM-20) | O maior número de tiles e de blocos de K (64×64×64) |
| `cp_m_exact`, `cp_n_exact`, `cp_k_exact` | resto zero: `nao`, `sim` | Base do `x_rem_edge` |
| `x_m_k`, `x_n_k` | `cp_m × cp_k`, `cp_n × cp_k` | Formas de A e de B |
| `x_m_n` | `cp_m × cp_n` (LIM-21) | Formas de C |
| `x_tiles_kblocks` | `cp_tiles × cp_kblocks` | Combinações de prefetch/cálculo/gravação |
| `x_rem_edge` | `cp_m_exact × cp_n_exact × cp_k_exact`, 8 bins (LIM-20) | Toda combinação de borda em M, N e K |

### 12.2 `cg_data`: valores

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_data_kind` | Inferido de A e B observados: `zeros`, `has_min` (−128 presente), `has_max` (127 presente), `both_ext`, `mixed_sign`, `pos_only`, `neg_only` | Extremos da multiplicação com sinal |
| `cp_c_mag` | max \|C\|: `[0:255]`, `[256:65535]`, `[65536:$]` e `max = {2²⁰}` (LIM-23, `MIN_ALL` com K = 64) | Uso do acumulador além de 16 bits, até o maior valor possível |
| `cp_c_sign` | C com `neg`, `pos`, `mixed`, `all_zero` | Sinal do resultado |
| `x_kind_kblocks` | `cp_data_kind × cp_kblocks` | Extremos acumulados ao longo de vários blocos |

### 12.3 `cg_mode`: interação CPU/DMA

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_flags` | `irq`, `polling`, `irq_contend`, `contend` | Os quatro modos de espera do firmware |
| `cp_tiles` | como no `cg_dims` | Base do cross |
| `cp_wfi_count` | No modo `irq`: `zero = {0}`, `one = {1}`; `ignore_bins [2:$]` (U28) | Número de `wfi` executados: observável e independente das flags (LIM-22). 0 = DONE antes do 1º `wfi` |
| `x_flags_tiles` | `cp_flags × cp_tiles` | Disputa da DMEM durante operações curtas e longas |

O `cp_irq_seen` e o `x_flags_irq` da v0.1 saíram (LIM-22): o irq é consequência das flags e o scoreboard já confere em todo job (`SB_IRQ`).

### 12.4 Meta, coleta e relatório

- **Meta funcional:** 100 % de todos os covergroups **em cada uma das 6 configurações**. Bins impossíveis numa configuração ficam com `ignore_bins` e justificativa no código (`lt_t` com T = 2, `cp_wfi_count` ≥ 2). O que falta e é inalcançável sem ser impossível em geral fica na lista de exceções aceitas (§12.9).
- **Coleta:**
  - toda execução grava cobertura (funcional + código); `COV=1` usa `-covworkdir cov_work -covscope <CFG> -covtest <teste>_<seed>[_stall]`;
  - no `report_phase`, `mm_coverage` imprime `cg_*.get_inst_coverage()` dos 7 grupos;
  - por configuração: `imc_merge.tcl` junta `cov_work/<CFG>/*` em `cov_merged/<CFG>`; na união: `imc_union.tcl` junta as 6 com `merge -initial_model union_all` em `cov_merged/union` (§12.8);
  - relatórios em `sim/logs/cov/<CFG>/` (`imc_reports.tcl`): `func_summary.txt`, `func_uncovered.txt`, `code_summary.txt`, `code_by_inst.txt`, `code_uncovered.txt` e `html/`.
- **Visualização:** `make -C sim cov [CFG=<union|T2_PP0|...|T8_PP1>] [MERGE=1]` (`sim/cov_view.sh`, no WSL) abre o IMC com a base. Sem `CFG`, abre a `union`. Funcional em `uvm_test_top.env.coverage`, código em `top_tb.u_dut`.
  - `CFG` inválido: mostra a lista válida e para.
  - Base inexistente: diz o comando que a gera (`make full`/`regress_all` para a `union`, `make regress T= PP=` para uma configuração; `MERGE=1` se houver `cov_work/<CFG>`), lista as bases disponíveis e para, sem rodar nada.
  - Sem `DISPLAY`/`WAYLAND_DISPLAY` (WSLg): avisa e para.
  - O IMC roda desacoplado (`setsid nohup`) e continua aberto depois que o `make` e a sessão do WSL terminam. Saída em `logs/cov/<CFG>/imc_gui.log`; abertura confirmada por `*I,RUNLD` com o processo vivo.
  - No terminal, imprime onde olhar e as métricas do `cov_check.py` da base.
- **Na apresentação:** percentual por covergroup e métrica, e a explicação de cada item descoberto (§12.9 e [`fechamento_lacunas.md`](analise_limitacoes/fechamento_lacunas.md)).

### 12.5 `cg_addr`: mapa de endereços (LIM-12, CEN-10)

| Coverpoint | Bins | Por que importa |
|---|---|---|
| `cp_pos_a`, `cp_pos_b`, `cp_pos_c` | Posição na DMEM: `P_LOW`, `P_MID`, `P_HIGH` (terços) | Endereços espalhados, não só o mapa fixo da v0.1 |
| `cp_adj_ab`, `cp_adj_bc`, `cp_adj_ca` | `sim`: regiões encostadas | Fim de uma região e início da outra sem folga |
| `cp_x4k_a`, `cp_x4k_b`, `cp_x4k_c` | `sim`: a região cruza fronteira de 4 KiB | Bursts AXI que não podem cruzar 4 KiB |
| `cp_c_at_end` | `sim`: C + guarda terminam na última palavra da DMEM | Limite superior da DMEM |

### 12.6 `cg_outcome`: desfechos (CEN-01..04, 06..08)

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_cause` | Cada defeito de configuração visto na caixa (`mm_inj_e`: dimensão 0 em M, N ou K, desalinhado em A, B ou C, SLVERR/DECERR em A, B ou C, `SLV_A_PARTIAL`, dimensão 0 + desalinhado, leitura + escrita inválidas) e nenhum. Classificado na prioridade do `dma_ctrl` | Cada caminho de erro do DMA |
| `cp_outcome` | `OK`, `ERR_DIM`, `ERR_ALIGN`, `ERR_READ`, `ERR_WRITE`, `ABORT` | Cada desfecho |
| `x_outcome_wait` | `cp_outcome × {polling, wfi}` | Cada desfecho visto pelo firmware nos dois caminhos de espera |
| `x_sr` | Com `F_SOFT_RESET`: `{abort, done} × MB_SR_DELAY {zero, curto [1:50], medio [51:500], longo [501:$]}` | Aborto e DONE antes do aborto em cada faixa de atraso. `done,zero` em T = 8 é aceito (U29) |
| `cp_busy_wait` | Com `F_BUSY_WR`: cada modo de espera | Escritas com `BUSY = 1` em cada caminho do firmware |

### 12.7 `cg_seq` e `cg_bus`: estado residual e barramento

| Grupo | Coverpoint / cross | Bins | Por que importa |
|---|---|---|---|
| `cg_seq` | `cp_ok_after` | Job OK depois de `PREV_OK`, `PREV_ERR`, `PREV_ABORT`, `PREV_RESET` | Estado residual (U4): o DMA, os bancos e o acelerador voltam ao normal depois de cada tipo de job |
| `cg_seq` | `cp_tiles_tr` | Dois OK seguidos: `down` (menos tiles), `up` (mais) | Reuso do sistema com formas diferentes |
| `cg_bus` | `x_stall_wait` | `{off, on} × modo de espera` (LIM-05, CEN-12) | Backpressure no M1 e na S0 em cada modo |
| `cg_bus` | `cp_contention` | Ciclos com CPU e DMA pedindo a S0 no mesmo ciclo: `zero`, `some [1:15]`, `many [16:$]` (contador do `top_tb`) | Disputa real da DMEM |

O estado dos bancos ping-pong é white-box e fica com a cobertura de FSM do `dma_bank_ctrl` (§12.8).

### 12.8 Cobertura de código (LIM-24, U12, U27)

- **Compilação:** `xrun -coverage all -covfile cov_code.ccf` (`sim/Makefile`, em todas as compilações).
- **`sim/cov_code.ccf`:**
  - `select_coverage -block -expression -fsm -toggle -instance top_tb.u_dut...`;
  - fora da conta: `top_tb` e `mm_if` (ambiente), `axi_address_decoder`, `axi_transaction_manager` e `axi_narrow_read_align` (`rtl/third_party`) e `axi_rand_stall` (código de teste sob `MM_STALL`). Os `axi_checker` ficam no `top_tb`, fora do DUT;
  - o `dma_assert` (H1–H6, compilado com `DMA_ASSERT`) **fica na conta** (U29);
  - expressão no escopo padrão do Xcelium: `&&`/`||` em condições (U27).
- **Metas na união das 6 configurações (U12):** bloco ≥ 95 %, expressão ≥ 90 %, estados de FSM 100 %, transições ≥ 90 %. Toggle só reportado. Os números por configuração são informativos.
- **Relatório:** `report -summary ... -cumulative on -inst top_tb.u_dut` (texto legado, U26) em `code_summary.txt`; itens descobertos em `code_uncovered.txt`.
- **Portão:** `sim/cov_check.py --code logs/cov/union` compara com as metas. Cada métrica sai `META ATINGIDA`, `META NAO ATINGIDA - LACUNAS ACEITAS (cov_accepted.txt)` ou `META NAO ATINGIDA` (código de saída ≠ 0). O portão funcional por configuração é `cov_check.py --func logs/cov/<CFG>`.
- **Análise obrigatória:** cada item de código descoberto na união está classificado em [`fechamento_lacunas.md`](analise_limitacoes/fechamento_lacunas.md) em 3 classes: inalcançável no top (justificado), alcançável (virou estímulo) e código morto/redundante (listado para revisão do RTL, sem alteração, D7).

### 12.9 Lacunas aceitas (U28, U29)

`sim/cov_accepted.txt`, lido pelo `cov_check.py`. Uma meta não atingida passa no portão **só** se todo item que falta estiver na lista e nenhum estiver pior que o registrado; qualquer item novo derruba o portão. Formatos:

```
expr;<escopo>;<instância>;<linha>;<expressão>;<termos não cobertos aceitos>;<motivo>
func;<escopo>;<grupo.coverpoint_ou_cross.bin>;<motivo>
```

| Escopo | Itens | Termos | Motivo |
|---|---|---|---|
| Expressão, união | `dma_assert` linhas 58, 60, 65, 67, 71, 73, 81, 83 (H1, H2, H4, H6) | 12 | O termo que falta é a própria condição de falha da assertion: só aparece com defeito no RTL |
| Expressão, união | `u_c_fifo` 54 e 56, `u_adapter` 153 e 155, `u_mem.u_ram` 73 | 5 | Condições de `$error` de protocolo dentro do RTL: só com defeito (ou, no 155, com a CPU mudando `d_wstrb` numa leitura, o que ela não faz) |
| Expressão, união | `u_regs.u_axi_if` 86, 110, 149, 173 | 4 | Bursts de vários beats na S1 (registradores do DMA): a CPU só faz acessos de 1 beat e o DMA não endereça `0x4xxx_xxxx` (U8) |
| Expressão, união | `u_controller` 98 (`fence`) e 140 (`jalr`), `u_alu_controller` 30 (`sub`) | 3 | Instruções que o firmware do sistema (`sw/firmware.s`, fixo) não usa |
| Expressão, união | `u_compute` 65 (`cp_bank_full && !acc_busy`) | 1 | Guarda redundante: o acelerador só começa um tile pelo `tile_start` deste FSM, então `acc_busy = 1` em `C_WAIT_FULL` é impossível. Listado para revisão do RTL (D7) |
| Funcional, T8_PP0 e T8_PP1 | `cg_outcome.x_sr.done,zero` | — | Com T = 8, o menor job (1×1×1) leva 83 ciclos e o `SOFT_RESET` com atraso 0 chega antes (abortado com `CYCLES = 74`). Em T = 4 (52 ciclos) o bin é coberto |

Total da expressão: 25 termos, exatamente os 200 − 175 da união (87,5 %).

---

## 13. Injeção de falha e teste do próprio ambiente

### 13.1 `INJECT_BUG` (demonstração, SD242 §10.6)

O `pe.v` é genérico e não sabe a própria posição. Por isso a falha entra em dois pontos:
- um parâmetro `BUG` (padrão 0) no `pe.v`;
- o `accel.v` liga `BUG = 1` só na instância `gen_pe_row[0].gen_pe_col[0].u_pe`.

```verilog
// rtl/accel/pe.v
parameter BUG = 0;
...
`ifdef INJECT_BUG
    // falha preparada para a demonstracao: soma 1 a mais no primeiro produto do tile
    assign acc_next = en ? (acc_base + {{16{prod[15]}}, prod} + ((BUG && clr_acc) ? 32'sd1 : 32'sd0)) : acc_base;
`else
    assign acc_next = en ? (acc_base + {{16{prod[15]}}, prod}) : acc_base;
`endif

// rtl/accel/accel.v, no generate da malha
pe #(.BUG(gi == 0 && gj == 0)) u_pe ( ... );
```

- Compilação e execução: `make -C sim compile BUG=1 && make -C sim run TEST=mm_smoke_test SEED=1`. O `BUG=1` acrescenta `-define INJECT_BUG`.
- Resultado esperado:
  - `uvm_error SB_C` para C[i][j] no elemento (0,0) de cada tile, ou seja, C[i0][j0] com i0 e j0 múltiplos de T, com esperado e obtido;
  - resumo com divergências > 0;
  - **TEST FAIL**.
- Por padrão, nada muda: sem o define, o RTL é idêntico.

### 13.2 Checagens do próprio ambiente (SD242 §12: "testem o testbench")

Checagens da v0.1, hoje automatizadas no `make envcheck` (§13.3):

| Defeito provocado | Esperado |
|---|---|
| `INJECT_BUG` | `SB_C` + TEST FAIL (`make inject_bug`) |
| `+FW_HEX` apontando para um firmware que não escreve `MB_END` (`fw_no_end`) | `uvm_fatal DRV_TIMEOUT`, sem simulação travada |
| `MM_ENV_CHECK`: o driver troca A[0][0] na DMEM **depois** de gerar o item (o item continua com o valor original) | **TEST PASS.** O monitor lê a A da DMEM e o ref model calcula C com ela: o DUT e o esperado usam a mesma A, e o resultado bate. Prova que o esperado não depende do item do driver. (A v0.1 dizia que "a divergência aparece em C"; o texto estava errado, LIM-28) |
| Firmware que escreve uma palavra em C (`fw_write_c`) | `SB_C` |

### 13.3 `make envcheck`: autotestes do ambiente (U18, LIM-09)

Cada linha de `sim/envcheck.list` coloca um defeito **só no ambiente** (define `MM_ENV_CHECK_*` na compilação) ou **só no firmware** (variante gerada pelo `sim/fwcheck.py` a partir do `sw/firmware.s`, carregada com `+FW_HEX`) e diz que mensagem tem de aparecer (ou não pode aparecer, `!MSG`) e o veredito esperado. O RTL nunca muda (D7). Tudo roda em T = 4, PP = 1, com uma biblioteca por define (`work/envcheck_*`).

| Caso | Defeito | Teste | Esperado |
|---|---|---|---|
| `x` | `MM_ENV_CHECK_X`: o driver escreve `'x` em A[0][0] | `mm_smoke_test` | `SB_X`, FAIL |
| `assert` | `MM_ENV_CHECK_ASSERT`: o `top_tb` soma 1 ao `n_fail` do `dma_assert` e dá um `$error("H1: autoteste")` | `mm_smoke_test` | `RTL_ASSERT` + `RTL CHECK FAIL`, FAIL |
| `axi` | `MM_ENV_CHECK_AXI`: o `top_tb` soma 1 às violações de um `axi_checker` e imprime `AXI_CHECKER(...)` | `mm_smoke_test` | `AXI_PROTO` + `RTL CHECK FAIL`, FAIL |
| `order` | `MM_ENV_CHECK_ORDER`: o ref model publica `job_id + 1` (U21) | `mm_smoke_test` | `SB_ORDER` e **nenhum** `SB_C` (LIM-10), FAIL |
| `cycles` | `+CYC_BOUND_SCALE=0`: teto de `CYCLES` zerado | `mm_smoke_test` | `SB_CYCLES`, FAIL |
| `short_m` | `fw_short_m`: o DMA recebe `DIM_M − 1` | `mm_smoke_test` | `SB_C_UNWRITTEN` (LIM-02), FAIL |
| `write_out` | `fw_write_out`: o firmware escreve em `ADDR_C − 4` | `mm_smoke_test` | `SB_MEM` (LIM-04), FAIL |
| `shift_c` | `fw_shift_c`: o DMA recebe `ADDR_C + 4` | `mm_smoke_test` | `SB_MEM` + `SB_C_UNWRITTEN` (erro de endereço, LIM-08), FAIL |
| `scratch` | `fw_scratch2`: soma 2 no rascunho | `mm_wait_modes_test` | `SB_SCRATCH`, FAIL |
| `busy_rb` | `fw_bad_rb`: readback errado no `F_BUSY_WR` | `mm_busy_wr_test` | `SB_BUSY`, FAIL |
| `w1c_err` | `fw_no_w1c_err`: W1C só do DONE | `mm_err_test` | `SB_STS`, FAIL |
| `halt` | `fw_no_halt`: `ebreak` trocado por laço | `mm_smoke_test` | `TEST_HALT`, FAIL |
| `write_c` | `fw_write_c` (v0.1) | `mm_smoke_test` | `SB_C`, FAIL |
| `no_end` | `fw_no_end` (v0.1), `+JOB_TIMEOUT=20000` | `mm_smoke_test` | `DRV_TIMEOUT`, FAIL |
| `dmem_a` | `MM_ENV_CHECK` (v0.1, texto corrigido acima) | `mm_smoke_test` | PASS |

- **Saída:** `sim/logs/envcheck/envcheck.log` (caso;define/firmware;esperado;obtido;OK\|NOK) e os logs de cada caso, versionados. O alvo falha se alguma linha der NOK.
- **Resultado (14/12/2026):** 15/15 OK.
- **Variantes do `fwcheck.py`** (9): `fw_no_end`, `fw_write_c`, `fw_short_m`, `fw_write_out`, `fw_shift_c`, `fw_scratch2`, `fw_bad_rb`, `fw_no_w1c_err`, `fw_no_halt`, em `build/fwcheck/`.
- **LIM-08 (U13):** nenhuma falha nova no RTL além do `INJECT_BUG`. A capacidade de detectar erro de endereço e escrita fora de C fica provada pelos casos `write_out`, `shift_c` e `short_m`.

---

## 14. Organização e execução

### 14.1 Estrutura (SD242 §8)

```
verif/
├── agents/mm_agent/
│   ├── mm_if.sv            interface: clk, rst_n, irq, tarefas de backdoor
│   ├── mm_job_item.sv      transação de estímulo
│   ├── mm_obs_item.sv      transação observada / esperada
│   ├── mm_agent_cfg.sv     configuração do agente
│   ├── mm_sequencer.sv     typedef do sequencer
│   ├── mm_driver.sv        reset, backdoor, doorbell
│   ├── mm_monitor.sv       início/término do job, leitura de A, B, C e caixa
│   ├── mm_agent.sv         agente
│   ├── mm_seq_lib.sv       sequences dirigidas e aleatórias
│   └── mm_agent_pkg.sv     pacote (importa uvm_pkg e mailbox_pkg)
├── env/
│   ├── mm_env_cfg.sv
│   ├── mm_ref_model.sv
│   ├── mm_scoreboard.sv
│   ├── mm_coverage.sv
│   ├── mm_env.sv
│   └── mm_env_pkg.sv       pacote (importa mm_agent_pkg)
├── tests/
│   ├── mm_base_test.sv
│   ├── mm_tests.sv         testes derivados (§10)
│   └── mm_test_pkg.sv      pacote (importa mm_env_pkg)
├── top/
│   └── top_tb.sv           clk, DUT, interface, config_db, run_test()
└── README.md               exigido pelo SD242 §8 (§14.4)
sw/                         firmware.s, mailbox.inc, mailbox_pkg.sv (já existentes; o firmware não muda na v0.2)
rtl/top/top.v               único arquivo de RTL alterado: axi_rand_stall sob `ifdef MM_STALL (§7.12)
tb/common/                  axi_checker.v e axi_rand_stall.v, reaproveitados (U10)
sim/
├── Makefile                todos os alvos do §14.2
├── verif.f                 lista de arquivos (RTL + tb/common + verif, na ordem dos pacotes)
├── regress.list            teste;seed[;NUM_JOBS[;PLUSARGS]] por linha
├── golden.list             vetores do model/golden.py para o mm_golden_test
├── cov_code.ccf            seleção da cobertura de código (§12.8)
├── imc_merge.tcl           merge de uma configuração no IMC → cov_merged/<CFG>
├── imc_union.tcl           união das 6 configurações → cov_merged/union
├── imc_reports.tcl         relatórios de texto e HTML (§12.4)
├── cov_check.py            portões de cobertura (§12.8)
├── cov_accepted.txt        lacunas aceitas (§12.9)
├── fwcheck.py              firmwares com defeito para o envcheck (§13.3)
├── envcheck.list           casos do envcheck
├── envcheck.sh             executor do envcheck
├── full.sh                 fluxo completo (§14.5)
├── cov_view.sh             make cov: abre a cobertura no IMC (§12.4)
├── full_flow.ps1           chamada do fluxo completo a partir do Windows
├── waves.tcl               sinais da demonstração
└── logs/                   regress.log, <CFG>/regress.log, cov/<CFG>/, envcheck/, full.log
```

Camadas: `mm_agent_pkg` → `mm_env_pkg` → `mm_test_pkg`. Cada pacote só importa o de baixo.

Cada configuração `CFG = T<T>_PP<PP>` tem biblioteca, logs e cobertura próprios: `sim/work/<CFG>/`, `sim/logs/<CFG>/`, `sim/cov_work/<CFG>/<teste>_<seed>[_stall]/` e `sim/cov_merged/<CFG>/`. Assim as 6 configurações compilam e rodam em paralelo sem colisão.

### 14.2 Comandos (`sim/Makefile`, Xcelium, no WSL `cademics-novo`, U19)

| Alvo | O que faz |
|---|---|
| `make -C sim clean` | Remove `work`, `cov_work`, `cov_merged`, `waves.shm` e os logs não versionados (mantém `regress.log`, `<CFG>/regress.log`, `inject_bug_*`, `full.log`, `envcheck/` e os resumos de cobertura) |
| `make -C sim compile [T=4 PP=1 BUG=1 ENV_CHECK=1\|X\|ASSERT\|AXI\|ORDER]` | `make fw golden`, depois `xrun -elaborate -sv -uvm -uvmhome CDNS-1.2 -f verif.f -define DMA_ASSERT -define MM_STALL -define T= -define PP= -coverage all -covfile cov_code.ccf -xmlibdirname work/<CFG>` [`-define INJECT_BUG`] [`-define MM_ENV_CHECK[_<X>]`] |
| `make -C sim run TEST=mm_rand_test SEED=1234 [T= PP=] [COV=1] [NUM_JOBS=50] [PLUSARGS="+STALL"]` | `xrun -R +UVM_TESTNAME= -svseed +SEED= +FW_HEX= +GLOBAL_TIMEOUT_NS=` [+COV, cobertura em `cov_work/<CFG>`] → `logs/<CFG>/<teste>_<seed>[_stall].log`. Depois varre o log (U17) e imprime o veredito |
| `make -C sim wave TEST=mm_smoke_test [SEED=1]` | O mesmo run com `+SHM`, depois `simvision waves.shm -input waves.tcl` (`make shm` só grava) |
| `make -C sim regress [T=4 PP=1] [NEW_SEEDS=5]` | Uma configuração: compila, roda o `regress.list` + `NEW_SEEDS` seeds novas do `mm_rand_test` (U16), faz o merge e os relatórios e escreve `logs/<CFG>/regress.log` (teste;seed;plusargs;veredito;UVM_ERROR;UVM_FATAL;RTL_CHECK;jobs, cobertura funcional contra a meta e bins descobertos) |
| `make -C sim regress_all [NEW_SEEDS=5]` | As 6 configurações em paralelo (`-j6`) com as mesmas seeds novas, união no IMC e portões; escreve `logs/regress.log`. Sai com erro se houver FAIL, se alguma configuração não tiver a funcional atingida/aceita ou se as metas de código não forem atingidas/aceitas |
| `make -C sim cov_report CFG=<T4_PP1\|...\|union>` | Merge e relatórios no IMC sem interface (`logs/cov/<CFG>/`) |
| `make -C sim cov [CFG=<union\|T2_PP0\|...>] [MERGE=1]` | Abre o IMC (interface gráfica) com `cov_merged/<CFG>`; padrão `union`. `MERGE=1` refaz o merge antes. Valida `CFG`, para com o comando que gera a base quando ela não existe e grava `logs/cov/<CFG>/imc_gui.log` (§12.4) |
| `make -C sim envcheck` | Autotestes do ambiente (§13.3) |
| `make -C sim envlint` | SD242 §6: nenhum `u_dut` em `verif/agents`, `verif/env`, `verif/tests`; nenhum `force` em `verif/`; nenhum `0x4xxx_xxxx` no `mm_job_item` (U8) |
| `make -C sim inject_bug` | Compila com `BUG=1` (T = 4, PP = 1, `work/inject_bug`), roda o `mm_smoke_test` e confere TEST FAIL com 4 `SB_C` (`logs/inject_bug_mm_smoke_test_1.log`) |
| `make -C sim full [NEW_SEEDS=5] [OPEN_IMC=1]` | Fluxo completo de ponta a ponta (§14.5) |
| `make -C sim fw golden fwcheck` | Firmware, vetores do `golden.py`, firmwares de autoteste |

Do Windows, o comando-base é `wsl -d cademics-novo -- bash -lc 'cd "<projeto>" && make -C sim <alvo>'`, ou `powershell -ExecutionPolicy Bypass -File sim\full_flow.ps1 [-NewSeeds 5] [-OpenImc]` para o fluxo completo (o caminho com espaço quebra as aspas no PowerShell 5.1).

**Plusargs** (lidos pelo `mm_base_test`/`top.v`):

| Plusarg | Efeito |
|---|---|
| `+UVM_TESTNAME`, `+SEED`, `+NUM_JOBS`, `+FW_HEX`, `+COV` | Como na v0.1 |
| `+STALL` | Liga os `axi_rand_stall` no M1 e na S0 (só com `MM_STALL`, U10) |
| `+STALL_SEED=<n>` | Semente do stall (padrão: `+SEED`) |
| `+JOB_TIMEOUT=<ciclos>` | Fixa o timeout por job (padrão automático, U25) |
| `+GLOBAL_TIMEOUT_NS=<ns>` | Timeout global; o Makefile passa 500/250/125 ms para T = 2/4/8 |
| `+CYC_BOUND_SCALE=<pct>` | Escala do teto de `CYCLES` (só para o autoteste `cycles`) |

**Defines:** `T`, `PP`, `DMA_ASSERT` (sempre), `MM_STALL` (sempre no UVM), `INJECT_BUG` (`BUG=1`), `MM_ENV_CHECK`, `MM_ENV_CHECK_X`, `MM_ENV_CHECK_ASSERT`, `MM_ENV_CHECK_AXI`, `MM_ENV_CHECK_ORDER` (`ENV_CHECK=`, só no `envcheck`).

**Variáveis do Makefile:** `TEST`, `SEED`, `T`, `PP`, `CFG`, `BUG`, `ENV_CHECK`, `COV`, `NUM_JOBS`, `VERB`, `PLUSARGS`, `NEW_SEEDS` (padrão 5), `MERGE`, `OPEN_IMC`.

### 14.3 Veredito

No `report_phase` do `mm_base_test`, a partir do `uvm_report_server`:

```
==== TEST PASS ====  mm_rand_test  seed=1234  UVM_ERROR=0  UVM_FATAL=0  jobs=30  stall=1
==== TEST FAIL ====  mm_smoke_test  seed=1  UVM_ERROR=4  UVM_FATAL=0  jobs=1  stall=0
==== RTL CHECK FAIL ==== mm_smoke_test seed=1 ocorrencias=2
```

- PASS exige `UVM_ERROR == 0`, `UVM_FATAL == 0` e `n_jobs > 0` no scoreboard.
- A linha `RTL CHECK FAIL` é acrescentada pelo alvo `run` quando o log tem `xmsim: *E,`/`*F,` ou `AXI_CHECKER(` (U17). Na regressão, ela vira FAIL mesmo com o UVM em PASS, e a contagem vai para a coluna `RTL_CHECK` do `regress.log`.

### 14.4 `verif/README.md` (SD242 §8)

Deve conter:
- o DUT em um parágrafo;
- a função de cada arquivo (a árvore do §14.1);
- os comandos para compilar, rodar um teste, abrir o waveform, rodar a regressão (uma e 6 configurações), o `envcheck`, o fluxo completo e abrir a cobertura no IMC;
- a lista de testes com o resultado esperado de cada um (tabela do §10);
- o ambiente de execução (WSL `cademics-novo`, U19).

Precisa ser suficiente para alguém de fora do grupo rodar a regressão.

### 14.5 `make -C sim full`: fluxo completo (VREQ-47)

`sim/full.sh`, chamado por `make -C sim full [NEW_SEEDS=5] [OPEN_IMC=1]`. Para no primeiro passo que falhar e imprime o resumo com o motivo.

| Passo | O que faz | Portão (§16) |
|---|---|---|
| 1 | `clean` | — |
| 2 | `fw golden fwcheck` | Firmware e vetores gerados |
| 3 | `envlint` | Regras do SD242 §6 |
| 4 | `regress_all NEW_SEEDS=<n>` (6 configurações, união, `regress.log`) | Todos PASS, zero `RTL CHECK FAIL` |
| 5 | Base da união gerada (`logs/cov/union/code_summary.txt`) | — |
| 6 | `cov_check.py --func` em cada configuração e `--code` na união | Funcional 100 % ou lacunas aceitas por configuração; metas de código atingidas ou aceitas |
| 7 | `envcheck` | 15/15 OK |
| 8 | `inject_bug` | TEST FAIL com 4 `SB_C` |
| 9 | `make -C .. tb_top SIM=xcelium` e `tb_fw SIM=xcelium` (`logs/full_rtl_tbs.log`) | 6/6 e 12/12 PASS (não regressão do RTL, E4) |
| 10 | Resumo em `logs/full.log` e no terminal: duração de cada passo, PASS/FAIL por configuração, seeds novas, `RTL CHECK FAIL` e `AXI_PROTO`, cobertura funcional por configuração, métricas de código da união contra a meta, `envcheck`, `inject_bug`, TBs da raiz e os avisos `*W` de cada compilação | `FLUXO COMPLETO: PASS` só com todos os passos aprovados |
| 11 | Com `OPEN_IMC=1`, abre o IMC com `cov_merged/union` | — |

Duração medida: ver §16.1.

---

## 15. Roteiro da demonstração (SD242 §10)

| Passo | Comando | O que mostrar |
|---|---|---|
| 0. Evidência já no repositório | `sim/logs/regress.log` (versionado; o `clean` não o apaga, `KEEP_LOGS`) | Regressão das 6 configurações com seeds, vereditos, cobertura funcional e de código por configuração e da união. É a fonte do passo 4 |
| 1. Compilação limpa | `make -C sim clean compile` | Artefatos removidos e compilação do zero, sem erros (SD242 §10.1) |
| 2. Teste dirigido em batch | `make -C sim run TEST=mm_smoke_test SEED=1` | Topologia impressa pelo UVM, `SB: job 1 OK`, resumo do scoreboard, `TEST PASS` |
| 3. Teste aleatório com seed do professor | `make -C sim run TEST=mm_rand_full_test SEED=<seed> NUM_JOBS=40 COV=1 [PLUSARGS=+STALL]` | Seed no log, jobs com dimensões, endereços e desfechos variados, `TEST PASS` |
| 4. Cobertura, no log | `grep "\[COV\]" sim/logs/T4_PP1/mm_rand_full_test_<seed>*.log`; `grep "^Cobertura funcional" sim/logs/regress.log`; `grep -B2 "done,zero" sim/logs/regress.log \| head -3`; `sed -n '/uniao das 6/,$p' sim/logs/regress.log` | Os 7 covergroups do teste do passo 3; a funcional de cada configuração e da união; o único bin descoberto (`x_sr done,zero` em T = 8) e o motivo (§12.9); a cobertura de código da união contra as metas e os 25 termos de expressão aceitos em `sim/cov_accepted.txt` |
| 5. Operação completa no SimVision | `make -C sim wave TEST=mm_smoke_test` | Sinais da tabela abaixo |
| 6. Ambiente detectando um erro | `make -C sim inject_bug` (ou `compile BUG=1` + `run TEST=mm_smoke_test SEED=1`) | A saída do alvo, `inject_bug: OK (TEST FAIL com 4 SB_C ...)`, e no log os 4 `uvm_error SB_C` com C[i][j], esperado e obtido, e o `TEST FAIL`. **Confira a saída do `make` antes do `grep`:** o `logs/inject_bug_mm_smoke_test_1.log` é versionado, então, se a compilação falhar, o `grep` mostra o log antigo como se tivesse rodado |
| 7. Autotestes do ambiente | `logs/envcheck/envcheck.log` (ou `make -C sim envcheck`) | Cada checagem nova acusando o defeito certo (§13.3) |

**Sinais do passo 5** (salvos em `sim/waves.tcl`), na ordem em que aparecem numa operação:

| Fase | Sinais |
|---|---|
| Configuração pela CPU | `u_cpu.d_valid`, `d_addr`, `d_wdata` (escritas em `0x4000_0008` … `0x4000_0000`), `u_dma.u_regs.irq_en_q`, `start_q` |
| Leituras do DMA | `u_dma.m_arvalid`, `m_araddr`, `m_arlen`, `m_rvalid`, `m_rlast` |
| Processamento no systolic array | `u_accel.tile_start`, `tile_bank`, `first_k`, `last_k`, `acc_active`, `tile_done`, `pe_acc[0][0]` |
| Escrita de C | `u_dma.m_awvalid`, `m_awaddr`, `m_wvalid`, `m_wdata`, `m_bvalid`, `c_release` |
| Sinalização de término | `irq`, `u_dma.u_regs.done_q`, `error_q`, `err_code_q`, `u_cpu` estado WAIT → FETCH, escrita em `MB_END` (`0x1000_007C`) |

**Cobertura no log, não no IMC:** o passo 1 exige compilação limpa, e o `clean` apaga as bases `cov_merged/`; um clone novo também não as tem. Por isso o passo 4 mostra a cobertura no log, como o SD242 §10.4 permite. Para mostrar também no IMC, rode antes `make -C sim full` numa segunda cópia do repositório e abra `make -C sim cov` a partir dela.

**Antes do dia:** ensaiar no servidor da disciplina, com o mesmo usuário, e gravar a tela da demonstração como contingência (SD242 §10).

---

## 16. Entregáveis e critérios de aceite

| Entregável (SD242 §9) | Conteúdo |
|---|---|
| Repositório | `verif/`, `sim/`, `sw/` e `verif/README.md`; commit identificado por tag (ex.: `uvm-final`) |
| Log de regressão | `sim/logs/regress.log` (6 configurações, seeds, vereditos, `RTL_CHECK`, cobertura funcional e de código) e `sim/logs/<CFG>/regress.log` |
| Evidência do fluxo completo | `sim/logs/full.log` (§14.5) |
| Autotestes | `sim/logs/envcheck/envcheck.log` e logs de cada caso; `sim/logs/inject_bug_mm_smoke_test_1.log` |
| Cobertura | `sim/logs/cov/<CFG>/` e `sim/logs/cov/union/` (texto e HTML); bases `sim/cov_merged/` para o IMC |
| Fechamento das lacunas | [`fechamento_lacunas.md`](analise_limitacoes/fechamento_lacunas.md): matriz LIM/CEN × critérios I/E/M/A/D com a evidência de cada item |
| Slides | PDF: arquitetura (§4), decisões U1–U29, transações, cobertura e resultados |
| Apresentação e demonstração | Os passos do §15 |

**Aceite do ambiente (portões da v0.2; os portões 1–6 são conferidos automaticamente pelo `make -C sim full`):**
- [ ] **1.** `regress_all`: todos os testes do §10 em TEST PASS nas 6 configurações, zero `RTL CHECK FAIL`, zero `AXI_PROTO`, seeds novas registradas.
- [ ] **2.** Cobertura funcional 100 % em cada configuração, ou cada bin descoberto com `ignore_bins` justificado no código ou na lista de exceções (§12.9).
- [ ] **3.** `cov_check.py` na união: bloco ≥ 95 %, estados 100 %, transições ≥ 90 % e expressão ≥ 90 % ou aceita (§12.9); todo item descoberto classificado no `fechamento_lacunas.md`.
- [ ] **4.** `make envcheck`: todas as linhas OK.
- [ ] **5.** `make envlint` limpo; compilação sem aviso novo em relação à linha de base (lista dos `*W` no `full.log`).
- [ ] **6.** `INJECT_BUG` gera TEST FAIL com 4 `SB_C`; `tb_top` 6/6 e `tb_fw` 12/12 no Xcelium.
- [ ] **7.** Matriz do `fechamento_lacunas.md` sem linha aberta.
- [ ] **8.** Plano consistente com o código: cada arquivo alterado tem linha no §19, e cada teste, covergroup, mensagem, alvo, define e plusarg do código aparece no plano.
- [ ] `verif/README.md` seguido por alguém de fora do grupo.
- [ ] Demonstração ensaiada e gravada.

### 16.1 Resultados da execução final

`make -C sim full NEW_SEEDS=5`, 14/12/2026, 629 s (`sim/logs/full.log`): **`FLUXO COMPLETO: PASS`**.

| Portão | Resultado |
|---|---|
| 1 | 234 execuções (39 por configuração), 234 PASS, 0 FAIL; 0 `RTL CHECK FAIL`; 0 `AXI_PROTO`; seeds novas 1745410051, 1882968359, 472761354, 127371772, 327130062 |
| 2 | Funcional 100 % em T2 (280/280) e T4 (322/322); 99,70 % (333/334) em T8, com a única lacuna aceita `x_sr done,zero` (U29) |
| 3 | União: bloco 95,79 %, estados 100 %, transições 98,65 % (atingidas); expressão 87,50 % (aceita, os 25 termos do §12.9); toggle 89,67 % (só reportado). Os 53 blocos e a transição descobertos estão classificados no `fechamento_lacunas.md` §7: nenhum alcançável |
| 4 | `envcheck` 15/15 OK |
| 5 | `envlint` OK. Avisos `*W` novos em relação ao E0: os 6 do `xmelab` ao ligar a cobertura de código (`COVDCL`, `COVFDP`, `COVFHT`, `COVMDD`, `COVUTA`, `CGPIDF`). **Aceitos e documentados** (`fechamento_lacunas.md` §10, P1) |
| 6 | `inject_bug` OK (TEST FAIL com 4 `SB_C`); `tb_top` 6/6, `tb_fw` 12/12 |
| 7 | Matriz sem linha aberta (`fechamento_lacunas.md` §3 e §4) |
| 8 | Comparação com `build/e0_snapshot/`: 24 arquivos alterados e 12 novos (com o `cov_view.sh`), todos no §19 (`fechamento_lacunas.md` §9) |

Medições: maior uso do teto de `CYCLES` 70,5 % (T2_PP0, `+STALL`; margem efetiva de 1,42×, aceita na decisão P2); menor job 416 ciclos (§7.5).

---

## 17. Plano de construção passo a passo

Segue o SD242 §12: fechar primeiro o caminho completo com um único teste simples, e só depois acrescentar randomização, cobertura e mais testes.

| # | Passo | Arquivos | Depende de | Critério de aceite |
|---|---|---|---|---|
| 1 | Interface e `top_tb` | `mm_if.sv`, `top_tb.sv`, `sim/Makefile` (compile) | P1–P3 | Compila; `imem_load`/`dmem_write`/`dmem_read` funcionam num teste vazio |
| 2 | Transações, cfg, sequencer e driver | `mm_job_item`, `mm_agent_cfg`, `mm_driver`, `mm_agent` | 1 | `mm_smoke_test` executa o job: `MB_END == 1` dentro do timeout |
| 3 | Monitor | `mm_obs_item`, `mm_monitor` | 2 | O monitor publica 1 item com A, B e C lidos; `convert2string` no log |
| 4 | Ref model e scoreboard | `mm_ref_model`, `mm_scoreboard`, `mm_env` | 3 | `mm_smoke_test` em TEST PASS; com `INJECT_BUG`, TEST FAIL |
| 5 | Testes dirigidos | `mm_seq_lib` (dirigidas), `mm_tests` | 4 | `mm_cases_test`, `mm_edge_dims_test`, `mm_data_test` e `mm_wait_modes_test` passam |
| 6 | Aleatório | `mm_rand_seq`, `mm_rand_test`, constraints | 5 | 10 seeds passam; a mesma seed reproduz o mesmo log |
| 7 | Cobertura | `mm_coverage`, `COV=1` | 4 | Percentuais no log e no IMC |
| 8 | Regressão | `sim/regress.list`, alvo `regress` | 6, 7 | `logs/regress.log` completo |
| 9 | Teste do ambiente | `INJECT_BUG` no `pe.v`, checagens do §13.2 | 4 | Todas as checagens do §13.2 dão o resultado esperado |
| 10 | Documentação | `verif/README.md`, `sim/waves.tcl` | 8 | Alguém de fora do grupo roda a regressão só com o README |
| 11 | Ensaio | — | 10 | Os passos do §15 no servidor da disciplina, com gravação |
| 12 | v0.2: fechamento das lacunas | Pacotes WP1–WP9, nesta ordem: veredito e checagens; AXI e stall; desfechos; estímulo; cobertura funcional; `envcheck`; 6 configurações; cobertura de código; documentação (§19) | 11 | Portões 1–8 do §16; `make -C sim full` em `FLUXO COMPLETO: PASS` |

---

## 18. Riscos e questões em aberto

### 18.1 Riscos

| Risco | Impacto | Mitigação |
|---|---|---|
| `top.v`, xbar e adapter atrasados (P3) | Alto: o ambiente depende do DUT final | Começar pelos passos 1–4 assim que o `top.v` compilar, mesmo sem testes completos. A interface e as transações não dependem dele |
| Caminhos hierárquicos diferentes dos esperados no §2 | Baixo | Ficam isolados em `` `define `` no `top_tb.sv` |
| Tempo de simulação dos jobs 64×64×64 nas 6 configurações, com cobertura de código | Médio | O aleatório vai até 64 (U11) com distribuição que favorece dimensões menores; as 6 configurações rodam em paralelo (`regress_all -j6`). Duração medida no §16.1 |
| Job curto demais para o cenário pedido (ex.: `F_BUSY_WR` em T = 2, `SOFT_RESET` com atraso 0 em T = 8) | Médio: falso FAIL ou bin inalcançável | Medido com sonda no Xcelium; resolvido por constraint (U24) ou registrado como lacuna aceita (U29) |
| Portão de cobertura passar escondendo item novo | Alto | A lista de exceções é exata (instância, linha, expressão, termos): qualquer item novo ou pior derruba o portão (U29) |
| Polling por backdoor deixar a simulação lenta | Baixo | `poll_period` de 16 ciclos no cfg |
| Licença ou servidor indisponível no dia | Alto para a nota da demonstração | Gravação de tela da demonstração (SD242 §10) |

### 18.2 Questões em aberto

1. ~~**Para o professor:** a escrita por backdoor na DMEM com a CPU rodando (depois do 1º job, com o firmware ocioso em `MB_STATE = IDLE`) é aceita dentro da alternativa A?~~ **Respondida: aceita** (U15/D9, LIM-29).
2. ~~**Para a equipe:** confirmar os nomes de instância do `top.v` (`u_mem`, `u_imem`, `u_cpu`, `u_dma`, `u_accel`) usados no §2 e no §15.~~ **Confirmados:** são os nomes do `rtl/top/top.v`, e o `verif/top/top_tb_paths.svh` usa os mesmos.
3. ~~**Para a equipe:** responsáveis por cada passo do §17.~~ **Fechada sem divisão por passo:** o ambiente foi construído pela equipe, e a frente de cada integrante está na tabela Equipe do README.

---

## 19. Registro de alterações (v0.2)

Uma linha por arquivo criado (**novo**) ou alterado. Nenhum arquivo do projeto mudou sem uma linha aqui (portão 8 do §16). O RTL funcional e o firmware não mudaram.

### 19.1 RTL e reuso

| Arquivo | O que mudou | Por quê | Origem | Seção | Evidência |
|---|---|---|---|---|---|
| `rtl/top/top.v` | Só dentro de `` `ifdef MM_STALL ``: dois `axi_rand_stall` (M1 do DMA e S0 da DMEM), `stall_en` por `+STALL`, semente por `+STALL_SEED` (padrão `+SEED`), atribuições sem `if`. Sem o define, o texto é o original | Backpressure AXI no sistema integrado | LIM-05, CEN-12, U10 | §7.12 | `cg_bus.x_stall_wait`; `tb_top` 6/6 e `tb_fw` 12/12 (E4, `logs/full_rtl_tbs.log`) |
| `tb/common/axi_checker.v`, `axi_rand_stall.v` | Sem mudança; passam a ser compilados no UVM (`verif.f`) | Reuso dos módulos validados | U10 | §7.11, §7.12 | `envcheck` caso `axi` |

### 19.2 Ambiente UVM (`verif/`)

| Arquivo | O que mudou | Por quê | Origem | Seção | Evidência |
|---|---|---|---|---|---|
| `agents/mm_agent/mm_defs.sv` (**novo**) | Mapa da DMEM, `C_POISON`, `GUARD_WORD`, `mm_inj_e`, `mm_outcome_e`, `mm_mem_diff_t`, regiões permitidas, funções de região | Tipos comuns ao driver, monitor, ref model, scoreboard e cobertura | LIM-02, 04, 07 | §5.2, §6, §11 | Compila em todas as configurações |
| `agents/mm_agent/mm_agent_pkg.sv` | Inclui `mm_defs.sv` | — | — | §14.1 | — |
| `agents/mm_agent/mm_if.sv` | `halt`, `rtl_assert_fail`, `axi_violations`, `contention_cycles`; `dmem_read4`/`dmem_write4` (4 estados) e `dmem_snapshot` | Veredito com assertions e AXI, X/Z, integridade da DMEM, halt | LIM-01, 03, 04, 05, 16 | §7.1 | `envcheck` `x`, `assert`, `axi`, `write_out`, `halt` |
| `agents/mm_agent/mm_job_item.sv` | Endereços `rand` com `c_addr_valid` (limite superior explícito: corrige estouro de 32 bits encontrado na implementação); `c_addr_fixed`; dimensões 1–64; `sr_delay`, `inj`, `reset_delay`, `reset_len`; flags `F_SOFT_RESET`/`F_BUSY_WR`; `c_busy_wr` com M, N, K ≥ max(T, 4); `MIN_ALL` | Endereços aleatórios, erros, aborto, `BUSY_WR`, reset, \|C\| = 2²⁰ | LIM-12, 13, 14, 15, 17, 18, 23; U11, U24 | §6.1 | `mm_addr_test`, `mm_err_test`, `mm_busy_wr_test`; `cg_addr`, `cg_outcome`, `cp_c_mag.max` |
| `agents/mm_agent/mm_obs_item.sv` | Campos `sr_delay`, `busy_status`, `rb_*`, `scratch_before/after`, `mem_diff`, `x_*`, `halt_at_end`, `stall_on`, `contention`, `after_reset`, `guard_valid`; campos do esperado (`exp_outcome`, `exp_abort_ok`, `exp_c_valid`, `exp_cycles_max`); `obs_outcome()` (desfecho pelo `MB_STATUS`) | Observação dos novos desfechos e checagens | LIM-03, 04, 06, 07, 16 | §6.2 | Mensagens do §11.4 |
| `agents/mm_agent/mm_agent_cfg.sv` | `stall` (`+STALL`), `job_timeout_cycles` (0 = automático, U25) e as funções de teto e timeout por job, `cyc_kr_x10`, `cyc_k0`, `cyc_bound_scale` | Teto de `CYCLES`, timeouts por configuração | LIM-06, U25 | §7.2, §11.5 | `envcheck` `cycles`, `no_end` |
| `agents/mm_agent/mm_driver.sv` | C com `C_POISON`; `MB_SR_DELAY` e campos do `F_BUSY_WR`; defeitos `inj` na caixa (A/B só escritos se na DMEM); reset no meio do job (U23) e ocioso; `MM_ENV_CHECK_X` | Novos cenários e autoteste | LIM-02, 13, 14, 15; CEN-01..09 | §7.4 | `mm_err_test`, `mm_soft_reset_test`, `mm_reset_test`; `envcheck` `x` |
| `agents/mm_agent/mm_monitor.sv` | Snapshot da DMEM antes/depois, leitura em 4 estados, campos novos da caixa, descarte de job com reset, `SB_RST`, `halt`, menor duração de job | Integridade da DMEM, X/Z, reset, LIM-11 | LIM-03, 04, 11, 15, 16 | §7.5 | `envcheck` `write_out`, `x`; log `[MON] menor job` |
| `agents/mm_agent/mm_seq_lib.sv` | Tarefas `send_job_ra/at`, `send_err_job`, `send_sr_job`, `send_reset_mid_job`, `send_idle_reset`; sequences `mm_dim_mn`, `mm_addr`, `mm_err`, `mm_soft_reset` (com a varredura 1×1×1 e o 64³ com atraso 800), `mm_busy_wr` (`tb = max(T, 4)`), `mm_reset`, `mm_rand_full`; `MIN_ALL` no `mm_data_seq`; aleatório até 64 | Estímulo dos cenários novos e bins alcançáveis | LIM-12..15, 18, 21, 23; CEN-01..10 | §9 | Testes do §10 em PASS nas 6 configurações |
| `agents/mm_agent/mm_agent.sv`, `mm_sequencer.sv` | Sem mudança | — | — | — | — |
| `env/mm_ref_model.sv` | `classify()` na prioridade do `dma_ctrl`; regiões permitidas; esperado por desfecho; `CYC_COMPUTE` esperado; autoteste `MM_ENV_CHECK_ORDER` (U21) | Esperado dos desfechos novos sem usar saída do DUT | LIM-04, 07, 10 | §7.7, §11.2 | `envcheck` `order`; `mm_err_test` |
| `env/mm_scoreboard.sv` | `return` depois de `SB_ORDER`; mensagens `SB_OUTCOME`, `SB_C_UNWRITTEN`, `SB_X`, `SB_MEM`, `SB_CYCLES`, `SB_WAIT`, `SB_SCRATCH`, `SB_BUSY`, `SB_HALT`; contadores por desfecho; maior uso do teto de `CYCLES` no `report_phase` (variável `pct_use`; o nome `use` dava `*W,CFGKWD`) | Checagens novas | LIM-02, 03, 04, 06, 07, 10, 16 | §11.3, §11.4 | `envcheck` (12 casos FAIL esperados) |
| `env/mm_coverage.sv` | Amostragem por grupo; `cg_dims` com `x_m_n`, `x_rem_edge`, bins `max`, `at_least = 2`; `cg_data` com `max = 2²⁰`; `cg_mode` sem `cp_irq_seen`, com `cp_wfi_count` (`ignore_bins` ≥ 2, U28); grupos novos `cg_addr`, `cg_outcome`, `cg_seq`, `cg_bus`; `option.name` | Modelo de cobertura novo | LIM-20..23, CEN-01..12 | §12 | `logs/cov/<CFG>/func_summary.txt` |
| `env/mm_env.sv`, `mm_env_cfg.sv`, `mm_env_pkg.sv` | Sem mudança de comportamento | — | — | — | — |
| `tests/mm_base_test.sv` | Plusargs novos; `TEST_HALT`, `TEST_JOBS`, `TEST_RESET`, `RTL_ASSERT`, `AXI_PROTO`; `+GLOBAL_TIMEOUT_NS`; veredito com `jobs=` e `stall=` | Veredito completo | LIM-01, 05, 15, 16 | §10, §14.3 | `envcheck` `assert`, `axi`, `halt` |
| `tests/mm_tests.sv` | `mm_dim_mn_test`, `mm_addr_test`, `mm_err_test`, `mm_soft_reset_test`, `mm_busy_wr_test`, `mm_reset_test`, `mm_rand_full_test` | Cenários novos | CEN-01..13, LIM-12..15, 21 | §10 | `logs/regress.log` |
| `tests/mm_golden.sv`, `mm_test_pkg.sv` | Sem mudança | — | — | — | — |
| `top/top_tb.sv` | `vif.halt`; `n_fail` do `dma_assert`; 6 `axi_checker` (M0, M1 dos dois lados do stall, S0 dos dois lados, S1) com a soma das violações; contador de disputa da S0; `MM_ENV_CHECK_ASSERT`/`_AXI` | Assertions e AXI no veredito, disputa | LIM-01, 05, 16; U10, U17 | §7.11 | `envcheck` `assert`, `axi`; `cg_bus.cp_contention` |
| `README.md` (verif) | Reescrito para a v0.2 | SD242 §8 | WP9 | §14.4 | — |

### 19.3 Simulação (`sim/`)

| Arquivo | O que mudou | Por quê | Origem | Seção | Evidência |
|---|---|---|---|---|---|
| `Makefile` | Biblioteca, logs e cobertura por `CFG`; `-define MM_STALL`; `-coverage all -covfile cov_code.ccf`; varredura `RTL_PAT` e `RTL CHECK FAIL`; `regress` com `NEW_SEEDS` e 4ª coluna; `regress_all` (`-j6`, união, portões com lacunas aceitas); `cov_report`, `cov CFG= MERGE=` (via `cov_view.sh`, padrão `union`), `envcheck`, `envlint`, `inject_bug`, `full`; `GLOBAL_TIMEOUT_NS` por T; `clean` com logs versionados | Execução de todas as evidências | LIM-01, 19, 24, 25; U16, U17 | §14.2 | `logs/full.log` |
| `verif.f` | `tb/common/axi_checker.v` e `axi_rand_stall.v` | U10 | LIM-05 | §14.1 | Compilação |
| `regress.list` | 4ª coluna `PLUSARGS`; testes novos; runs com `+STALL` | 6 configurações com e sem backpressure | LIM-19, 25; CEN-11, 12 | §10 | `logs/<CFG>/regress.log` |
| `cov_code.ccf` (**novo**) | Seleção de código do DUT, sem third party e `axi_rand_stall`; `dma_assert` na conta | Cobertura de código | LIM-24; U12, U27, U29 | §12.8 | `logs/cov/union/code_summary.txt` |
| `imc_merge.tcl` | Merge por configuração em `./cov_merged/<CFG>` (o prefixo `./` evita `*E,OPTDFL`/`*E,DRNTFND`; caminho absoluto falha por causa do espaço) | Base por configuração | LIM-24, 25 | §12.4 | `cov_merged/<CFG>` |
| `imc_union.tcl` (**novo**) | `merge -initial_model union_all` das 6 bases em `./cov_merged/union` (com `eval`: o Tcl do IMC não aceita `{*}`, `*E,TCLERR`) | União das configurações | LIM-24, U12 | §12.4, §12.8 | `cov_merged/union` |
| `imc_reports.tcl` (**novo**) | Relatórios de texto (U26) e HTML | Entrada do `cov_check.py` e navegação | LIM-24 | §12.4 | `logs/cov/<CFG>/` |
| `cov_check.py` (**novo**) | Portões funcional (`--func`) e de código (`--code`), leitura da lista de exceções, saída `META ATINGIDA`/`LACUNAS ACEITAS`/`NAO ATINGIDA` | Portões 2 e 3 | LIM-24; U29 | §12.8 | `logs/regress.log` |
| `cov_accepted.txt` (**novo**) | 21 linhas de expressão (25 termos) e 2 funcionais | Lacunas aceitas pela equipe | U28, U29 | §12.9 | `cov_check.py` |
| `fwcheck.py` | 7 variantes novas (9 no total) | Autotestes por firmware | LIM-08, 09; U13, U18 | §13.3 | `logs/envcheck/envcheck.log` |
| `envcheck.list`, `envcheck.sh` (**novos**) | 15 casos e o executor | Autoteste do ambiente | LIM-09; U18 | §13.3 | `logs/envcheck/envcheck.log` (15/15 OK) |
| `cov_view.sh` (**novo**) | Exibição da cobertura no IMC, chamada pelo alvo `cov` (que passa a abrir a `union` por padrão): validação de `CFG`, base ausente (avisa e para), checagem do WSLg, IMC desacoplado com log, guia e métricas no terminal | Pedido da equipe (14/12/2026): script de exibição do IMC no padrão `make` | LIM-24 | §12.4, §14.2 | Verificado: `union`, T8_PP1, IMC vivo após o fim da sessão, `CFG` inválido, base ausente e `MERGE=1`, sem `DISPLAY` |
| `full.sh`, `full_flow.ps1` (**novos**) | Fluxo completo e chamada do Windows | Pedido da equipe: um comando até os resultados de cobertura | VREQ-47 | §14.5 | `logs/full.log` |
| `golden.list`, `waves.tcl` | Sem mudança | — | — | — | — |

### 19.4 Documentação

| Arquivo | O que mudou | Origem |
|---|---|---|
| `docs/uvm/plano_verificacao_uvm.md` | v0.2: §1.3, §3 (VREQ-17 reescrita, VREQ-32 a 47), §4.2 (U7–U29), §5–§16, §18 e este §19 | LIM-26..29, WP9 |
| `docs/uvm/analise_limitacoes/fechamento_lacunas.md` (**novo**) | Matriz de fechamento, experimentos E0–E4, calibração, análise do código descoberto, resultados por configuração | WP9 |
| `docs/uvm/analise_limitacoes/relatorio_limitacoes_verificacao.md` | Só um parágrafo no topo apontando para o fechamento (o relatório fica como registro histórico) | WP9 |
| `README.md` (raiz) | Checklist da Entrega 4 e §6.3: comandos e resultados do ambiente UVM atualizados | WP9 |
