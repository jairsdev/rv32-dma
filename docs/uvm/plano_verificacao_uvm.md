# Plano de Verificação UVM — top-level RV32I + DMA + Systolic Array

Ambiente UVM 1.2 com checagem automática e cobertura funcional para o top-level do Projeto Final, executado no Cadence Xcelium + SimVision.

| Documento-base | O que pede |
|---|---|
| [Enunciado](../spec/enunciado.pdf) §3, §7, §8.d (Entrega 4.iii) e §10.a.iii | Ambiente UVM integrado, dimensões e valores variados, comparação automática com o modelo de referência, waveform de uma operação completa |
| [SD242 — Trabalho Final de Verificação UVM](Trabalho_Final_Verificacao_UVM.pdf) | Requisitos obrigatórios (§3), arquitetura de referência (§5), estímulo (§6), checagem e cobertura (§7), organização (§8), entregáveis e demonstração (§9–§10) |

### Histórico

| Versão | Data | Alteração |
|---|---|---|
| 0.1 | 29/11/2026 | Primeira versão do plano: arquitetura, transações, componentes, testes, cobertura, execução e roteiro da demonstração |

### Como ler este documento

- **§1–§3** dizem o que é verificado, o que precisa existir antes e de onde vem cada requisito (IDs `VREQ-xx`).
- **§4–§8** descrevem o ambiente: arquitetura, estímulo, transações, componentes e o fluxo de um job.
- **§9–§13** descrevem o que é exercitado e como se decide o veredito: sequences, testes, scoreboard, cobertura e injeção de falha.
- **§14–§17** tratam de execução, demonstração, entregáveis e ordem de construção.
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

| Dentro | Fora (já coberto por TBs unitários ou não exigido) |
|---|---|
| Jobs normais C = A × B com M, N, K de 1 a 64 | Códigos de erro `ERR_CODE` 1–4 (TB-DMA e TB-FW) |
| Valores aleatórios e dirigidos (extremos, zeros, identidade...) | `SOFT_RESET` e escritas com `BUSY = 1` (TB-DMA e TB-FW) |
| Modos de espera do firmware: `wfi` (irq), polling e `F_CONTEND` | Regressão com vários `ARRAY_SIZE` (fica parametrizável, mas a regressão usa T = 4) |
| Vários jobs por simulação | Monitor de barramento (autonomia do DMA) e latência no monitor (itens desejáveis não adotados) |

**Configuração da regressão:** `ARRAY_SIZE = 4`, `PINGPONG = 1`. Os dois parâmetros ficam no objeto de configuração do agente e no `top_tb`, para que outra configuração possa ser compilada sem mudar o ambiente.

**Item desejável adotado:** reference model separado do scoreboard, ligado por TLM (SD242 §4).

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
| VREQ-17 | Esperado respeita a largura do acumulador (int32, complemento de 2, wrap) | SD242 §7.1, README §2.1 | `mm_ref_model` (§11) | `mm_data_test` (extremos, K = 64) |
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
| reference model (opcional) | `mm_ref_model` — **adotado** (desenho contínuo) |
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

---

## 5. Como o estímulo chega ao DUT

### 5.1 Caixa de correio

O protocolo completo está no `sw/README.md` da branch `entrega4-firmware`. O que o ambiente usa:

| Offset | Campo | Quem escreve | Uso no ambiente |
|---|---|---|---|
| `0x00` | `MB_DOORBELL` | driver, **por último** | Número do job (1, 2, 3...); `0xFFFF_FFFF` = `MB_EXIT` |
| `0x04` | `MB_FLAGS` | driver | `F_IRQ` (bit 0), `F_CONTEND` (bit 1); `F_SOFT_RESET` e `F_BUSY_WR` não são usados (§1.3) |
| `0x08`–`0x10` | `MB_ADDR_A/B/C` | driver | Endereços-base |
| `0x14`–`0x1C` | `MB_DIM_M/N/K` | driver | Dimensões |
| `0x40` | `MB_STATE` | firmware | 1 ocioso · 2 rodando · 3 parado. O monitor usa `RUN` como início do job, e o driver usa `IDLE` como permissão para escrever o próximo |
| `0x44` | `MB_STATUS` | firmware | `STATUS` antes do W1C (esperado `0x02`) |
| `0x48`, `0x4C` | `MB_CYCLES`, `MB_CYC_COMPUTE` | firmware | Registrados na transação |
| `0x50` | `MB_INFO` | firmware | Configuração do hardware (T, `PINGPONG`, versão) |
| `0x54` | `MB_STATUS_W1C` | firmware | `STATUS` depois do W1C (esperado `0x00`: o irq caiu) |
| `0x58` | `MB_WAIT_COUNT` | firmware | `wfi` executados, leituras de `STATUS` ou voltas |
| `0x7C` | `MB_END` | firmware, **por último** | Término do job |
| `0x80`–`0xFC` | `MB_SCRATCH` | firmware | Rascunho do `F_CONTEND` |

### 5.2 Mapa da DMEM usado pelo ambiente

| Endereço | Conteúdo | Tamanho máximo |
|---|---|---|
| `0x1000_0000` | Caixa de correio | 256 B |
| `0x1000_1000` | A (int8 empacotado, `STRIDE_A = ⌈K/4⌉·4`) | 12 KiB |
| `0x1000_4000` | B (int8 empacotado, `STRIDE_B = ⌈N/4⌉·4`) | 16 KiB |
| `0x1000_8000` | C (int32, `STRIDE_C = 4N`) | 32 KiB |
| `ADDR_C + 4·M·N` | **Palavra-guarda** `0xDEAD_BEEF`, escrita pelo driver | 4 B |

Com M, N, K ≤ 64, o pior caso é A = 4 KiB, B = 4 KiB e C = 16 KiB: tudo cabe nas regiões. A, B e C usam o layout do README §3.3, o mesmo do `golden.py`.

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

### 6.1 `mm_job_item` — estímulo (`uvm_sequence_item`)

| Campo | Tipo | rand | Descrição |
|---|---|---|---|
| `kind` | `enum {JOB, EXIT}` | não | `EXIT` encerra o firmware |
| `m`, `n`, `k` | `int unsigned` | sim | Dimensões |
| `flags` | `bit [31:0]` | sim | `F_IRQ`, `0` (polling), `F_IRQ \| F_CONTEND`, `F_CONTEND` |
| `data_mode` | `enum {RANDOM, EXTREMES, ZEROS, ONES, IDENTITY, ALT_SIGN, SMALL}` | sim | Como A e B são preenchidas |
| `a[][]`, `b[][]` | `byte` (int8) dinâmicos | via `post_randomize` | Matrizes M×K e K×N |
| `addr_a/b/c` | `bit [31:0]` | não | `0x1000_1000`, `0x1000_4000`, `0x1000_8000` |

**Constraints:**
- `c_dims_range`: `m`, `n`, `k` em `[1:32]` (padrão; os testes dirigidos chegam a 64 com `randomize() with`).
- `c_dims_dist`, com T vindo do cfg do agente: `dist { 1 := 2, [2:T-1] := 2, T := 3, T+1 := 3, [T+2:32] :/ 10 }` para cada dimensão. Isso favorece tiles parciais, tile exato e um tile a mais.
- `c_flags`: `flags dist { F_IRQ := 6, 0 := 2, F_IRQ|F_CONTEND := 1, F_CONTEND := 1 }`.
- `c_mem`: `m*((k+3)/4*4) <= 12288`, `k*((n+3)/4*4) <= 16384`, `4*m*n + 4 <= 32768`.
- `solve m, n, k before data_mode`.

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

A semente vem do `-svseed`, então o conteúdo é reprodutível.

**Métodos:** `convert2string` (dims, flags, modo e as primeiras linhas de A e B), `do_copy`, `do_compare` (dims, flags e A/B elemento a elemento), `do_print`. Field macros só nos campos escalares.

### 6.2 `mm_obs_item` — observado (`uvm_sequence_item`)

Montado **só** com o que o monitor lê do DUT. O mesmo tipo leva o esperado do reference model ao scoreboard.

| Campo | Origem (monitor) | Uso |
|---|---|---|
| `job_id` | `MB_DOORBELL` no início do job | Pareia obs × exp no scoreboard |
| `m`, `n`, `k`, `flags`, `addr_a/b/c` | Entrada da caixa | Ref model, cobertura |
| `a[][]`, `b[][]` (int8) | DMEM, por `ADDR_A/B` e strides | Ref model, cobertura |
| `c[][]` (int32) | DMEM, por `ADDR_C` | Comparação |
| `status`, `status_w1c`, `state`, `cycles`, `cyc_compute`, `info`, `wait_count` | Saída da caixa | Checagens extras, cobertura, relatório |
| `irq_seen` | Pino `irq` entre `RUN` e `MB_END` | Checagem do modo `F_IRQ`, cobertura |
| `guard` | Palavra em `ADDR_C + 4·M·N` | Prova que nada foi escrito depois de C |
| `start_time`, `end_time`, `timeout` | Monitor | Log e checagem de término |

**Métodos:** `convert2string` (dims, `STATUS`, `CYCLES`, `irq_seen` e um resumo de C), `do_copy`, `do_compare` (C elemento a elemento + `status`, `status_w1c`, `info`, `cyc_compute`), `do_print`.

O scoreboard usa uma comparação própria (§11) para conseguir reportar linha e coluna. O `do_compare` serve para o `compare()` genérico e para os testes do próprio ambiente.

---

## 7. Componentes

### 7.1 `mm_if` (interface)

| Item | Descrição |
|---|---|
| Sinais | `clk` (gerado no `top_tb`), `rst_n` (dirigido pelo driver), `irq` (saída do DUT) |
| `task imem_load(string file)` | `$readmemh` no array da IMEM |
| `task dmem_clear()` | Zera os 16K de palavras da DMEM |
| `task dmem_write(bit [31:0] addr, bit [31:0] data)` | Escreve uma palavra, com índice `(addr − 0x1000_0000) >> 2` |
| `function bit [31:0] dmem_read(bit [31:0] addr)` | Lê uma palavra |
| `task wait_clks(int n)` | `repeat (n) @(posedge clk)` |
| Clocking blocks | `drv_cb` (saída `rst_n`) e `mon_cb` (entrada `irq`) |

### 7.2 `mm_agent_cfg` (`uvm_object`)

| Campo | Padrão | Descrição |
|---|---|---|
| `vif` | — | `virtual mm_if`, do `uvm_config_db` |
| `is_active` | `UVM_ACTIVE` | Com `UVM_PASSIVE`, o agente só cria o monitor |
| `array_size` | 4 | T; usado nas constraints e no esperado de `INFO`/`CYC_COMPUTE` |
| `pingpong` | 1 | Usado no esperado de `INFO` |
| `fw_hex` | `build/fw/firmware.hex` | `+FW_HEX=` |
| `job_timeout_cycles` | 200 000 | `+JOB_TIMEOUT=`; limite por job no driver e no monitor |
| `poll_period` | 16 | Ciclos entre leituras de backdoor da caixa |

### 7.3 `mm_sequencer`

`typedef uvm_sequencer #(mm_job_item) mm_sequencer;`. O agente o cria no `build_phase`, por factory.

### 7.4 `mm_driver` (`uvm_driver #(mm_job_item)`)

```
forever:
  get_next_item(req)
  se 1º item:  rst_n = 0; imem_load(fw_hex); dmem_clear(); espera 10 ciclos
  senão:       espera MB_STATE == IDLE  (timeout → uvm_fatal)
  se req.kind == EXIT: MB_DOORBELL = MB_EXIT; espera MB_END == MB_EXIT; item_done; continua
  escreve A e B nos endereços, com o layout do README §3.3 (padding com 0)
  zera C e escreve a palavra-guarda em ADDR_C + 4·M·N
  escreve MB_FLAGS, MB_ADDR_A/B/C, MB_DIM_M/N/K
  job_id++ ; escreve MB_DOORBELL = job_id            ← sempre por último
  se 1º item: rst_n = 1
  espera MB_END == job_id  (timeout → uvm_fatal)
  item_done
```

O driver **não** publica nada e **não** fala com o monitor. A espera pelo `MB_END` serve só para não escrever o próximo job sobre o atual.

### 7.5 `mm_monitor` (`uvm_monitor`, passivo)

```
forever:
  espera MB_STATE == RUN e MB_DOORBELL ∉ {último job visto, MB_EXIT}   (laço por poll_period)
  t0 = $time ; job = MB_DOORBELL
  lê MB_FLAGS, MB_ADDR_*, MB_DIM_*; lê A e B da DMEM
  em paralelo: @(posedge irq) → irq_seen = 1
  espera MB_END == job  (timeout de job_timeout_cycles → `uvm_error, timeout = 1)
  lê a saída da caixa, C e a palavra-guarda
  ap.write(obs)
```

- Na primeira espera não há timeout, porque a duração do teste é limitada pelo teste.
- Ignora o job `MB_EXIT`.
- Também publica o item com `timeout = 1`, para o scoreboard contar a operação como falha.

### 7.6 `mm_agent` (`uvm_agent`)

- `build_phase`: busca o `mm_agent_cfg` no `config_db`, cria o monitor e, se `UVM_ACTIVE`, o sequencer e o driver.
- `connect_phase`: `driver.seq_item_port.connect(sequencer.seq_item_export)`. Repassa `monitor.ap` como `agent.ap`.

### 7.7 `mm_ref_model` (`uvm_component`)

- **Entrada:** `uvm_analysis_imp #(mm_obs_item)`.
- **Saída:** `uvm_analysis_port #(mm_obs_item) ap`.
- **Em `write(obs)`:** clona o item e substitui os campos de resposta pelo esperado:
  - `c[i][j] = Σk int'(a[i][k]) * int'(b[k][j])`, em `int` (32 bits com sinal): soma com wrap em complemento de 2, igual ao `golden.py` e ao acumulador;
  - `status = 0x02`, `status_w1c = 0x00`, `state = 1`, `guard = 0xDEAD_BEEF`;
  - `info = {3'b0, PINGPONG, 4'd2, 8'd32, 8'd8, 8'(T)}`, que dá `0x1220_0804` para T = 4 e `PINGPONG = 1`;
  - `cyc_compute = ⌈M/T⌉ · ⌈N/T⌉ · ⌈K/T⌉ · (3T − 1)` (tiles × blocos × latência do tile);
  - `irq_seen = flags[0]`.
- Publica o esperado em `ap`.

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
- por job: `job_timeout_cycles` no driver e no monitor;
- global: `+UVM_TIMEOUT` (padrão 50 ms simulados) e `uvm_top.set_timeout`.

---

## 9. Sequences (`verif/agents/mm_agent/mm_seq_lib.sv`)

| Sequence | Tipo | Conteúdo |
|---|---|---|
| `mm_base_seq` | base | `p_sequencer`, `cfg` e a tarefa `send_job(m, n, k, flags, mode)`, com `start_item`/`randomize() with {...}`/`finish_item` |
| `mm_case_seq` | dirigida | Casos do golden (README §8): 2×2×2, 4×4×4, 6×5×7, 8×8×8 `EXTREMES`, 1×1×1, 3×64×3, mais 16×16×16 |
| `mm_edge_dims_seq` | dirigida | Para cada dimensão, valores {1, T−1, T, T+1, 2T, 2T+1} com as outras fixas em T+1. Mais 1×64×1, 64×1×64 e 64×64×64 |
| `mm_data_seq` | dirigida | 8×8×8 e 6×5×7 em cada `data_mode`; `EXTREMES` com K = 64 (maior \|C\|) |
| `mm_wait_mode_seq` | dirigida | O mesmo job (6×5×7) com `F_IRQ`, polling, `F_IRQ \| F_CONTEND` e `F_CONTEND` |
| `mm_rand_seq` | aleatória | `num_jobs` (`+NUM_JOBS`, padrão 20) jobs com todos os campos aleatórios |
| `mm_exit_seq` | controle | Um item `kind = EXIT` |

---

## 10. Plano de testes (`verif/tests/`)

`mm_base_test`:
- cria o `mm_env_cfg` e o `mm_agent_cfg` (lê `+JOB_TIMEOUT`, `+FW_HEX` e `+COV`) e cria o `mm_env`;
- no `end_of_elaboration_phase`, imprime a topologia (`uvm_top.print_topology()`);
- no `run_phase`: levanta a objeção, roda `main_seq()` (virtual), roda o `mm_exit_seq` e derruba a objeção;
- no `report_phase`, imprime o veredito (§14.3).

| Teste | Sequences | Objetivo | VREQ | Resultado esperado |
|---|---|---|---|---|
| `mm_smoke_test` | `send_job(6, 7, 5, F_IRQ, RANDOM)` | Caminho completo sequence → driver → DUT → monitor → scoreboard (caso 3) | 01–08, 27 | TEST PASS, 1 job, 42 elementos |
| `mm_cases_test` | `mm_case_seq` | Casos do golden model | 21, 23, 25 | TEST PASS, 7 jobs |
| `mm_edge_dims_test` | `mm_edge_dims_seq` | Dimensões de borda e tiling, inclusive 64 | 21, 25 | TEST PASS, 21 jobs |
| `mm_data_test` | `mm_data_seq` | Valores extremos, zeros, identidade, sinais; wrap do int32 | 17, 22 | TEST PASS, 15 jobs |
| `mm_wait_modes_test` | `mm_wait_mode_seq` | `wfi` × polling × disputa da DMEM; `irq_seen` de acordo com `F_IRQ` | 23 | TEST PASS, 4 jobs |
| `mm_rand_test` | `mm_rand_seq` | Aleatório reprodutível por seed | 21, 22, 28 | TEST PASS, `NUM_JOBS` jobs |

**Regressão:**
- os 5 dirigidos com seed 1;
- `mm_rand_test` com 10 seeds fixas, gravadas no log;
- todos com `COV=1`;
- as bases de cobertura juntadas no IMC.

**Teste negativo:** `mm_smoke_test` compilado com `INJECT_BUG` (§13). Tem de terminar em TEST FAIL e fica fora da contagem de aprovação.

---

## 11. Scoreboard e reference model

### 11.1 Fonte do valor esperado

Só o `mm_ref_model` (§7.7). Ele usa M, N, K, A e B **observados** na DMEM e nunca C, `STATUS` ou qualquer outra saída do DUT. A aritmética é int8 × int8 → int32 com sinal e wrap em complemento de 2, a mesma do acumulador (`rtl/accel/pe.v`) e do `model/golden.py` (README §2.1). Com K ≤ 64 não há overflow, mas o wrap é implementado de qualquer forma, porque o tipo `int` garante.

### 11.2 Funcionamento

- Duas `uvm_tlm_analysis_fifo #(mm_obs_item)`: `obs_fifo` e `exp_fifo`.
- `run_phase`: `forever { obs_fifo.get(o); exp_fifo.get(x); compare(o, x); }`. O pareamento é pelo `job_id`, e `job_id` diferente gera `uvm_error("SB_ORDER")`.
- **Comparação por job:**
  1. `o.timeout` → `uvm_error("SB_TIMEOUT")`, job divergente.
  2. Dimensões iguais (sanidade do par).
  3. Para cada i, j: `o.c[i][j] != x.c[i][j]` → `` `uvm_error("SB_C", $sformatf("job %0d C[%0d][%0d]: esperado=%0d (0x%08h) obtido=%0d (0x%08h)", ...)) ``. Até 10 mensagens por job; as demais são só contadas.
  4. `status` (`0x02`), `status_w1c` (`0x00`), `state` (1), `info`, `cyc_compute` e `guard` → `uvm_error("SB_STS"/"SB_INFO"/"SB_CYC"/"SB_GUARD")`.
  5. `irq_seen` tem de ser igual a `flags[0]` → `uvm_error("SB_IRQ")`.
  6. Job sem erro → `uvm_info("SB", "job N OK MxKxN cycles=...", UVM_MEDIUM)`.
- **Contadores:** `n_jobs`, `n_ok`, `n_fail`, `n_elem`, `n_elem_err`.
- **`check_phase`:** `obs_fifo` ou `exp_fifo` não vazias → `uvm_error("SB_PENDING")` com a quantidade. Teste com `n_jobs == 0` → `uvm_error("SB_EMPTY")`, para que um teste que não comparou nada nunca passe.
- **`report_phase`:**

```
SB: jobs comparados=21 acertos=21 divergências=0 elementos=12345 elementos errados=0 pendentes=0
```

---

## 12. Modelo de cobertura

`mm_coverage extends uvm_subscriber #(mm_obs_item)`. Em `write(t)`, guarda o item e chama `sample()` de cada covergroup. **Amostra só o item do monitor**, nunca o do driver. Itens com `timeout = 1` não são amostrados. A seguir, T = `cfg.array_size`.

### 12.1 `cg_dims` — formato da operação e tiling

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_m`, `cp_n`, `cp_k` | `one = {1}`, `lt_t = [2:T−1]`, `eq_t = {T}`, `mult_t` (> T, ≤ 32, múltiplo de T), `non_mult` (> T, ≤ 32, não múltiplo), `big = [33:64]` | Dimensão mínima, tile parcial único, tile exato, vários tiles exatos, tiles com borda (zero-padding e máscara de C) e matrizes grandes |
| `cp_rem_m`, `cp_rem_n`, `cp_rem_k` | `X mod T` = 0 … T−1 | Cada largura de borda possível no último tile |
| `cp_tiles` | `⌈M/T⌉·⌈N/T⌉`: `{1}`, `[2:4]`, `[5:$]` | Gravação de C de vários tiles, uso do banco C |
| `cp_kblocks` | `⌈K/T⌉`: `{1}`, `[2:3]`, `[4:$]` | `first_k`/`last_k` e acumulação entre blocos (ping-pong) |
| `x_m_k` | `cp_m × cp_k` | Formas de A |
| `x_n_k` | `cp_n × cp_k` | Formas de B |
| `x_tiles_kblocks` | `cp_tiles × cp_kblocks` | Combinações de prefetch/cálculo/gravação |

### 12.2 `cg_data` — valores

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_data_kind` | Inferido de A e B observados: `zeros`, `has_min` (−128 presente), `has_max` (127 presente), `both_ext`, `mixed_sign`, `pos_only`, `neg_only` | Extremos da multiplicação com sinal |
| `cp_c_mag` | max \|C\|: `[0:255]`, `[256:65535]`, `[65536:$]` | Uso do acumulador além de 16 bits |
| `cp_c_sign` | C com `neg`, `pos`, `mixed`, `all_zero` | Sinal do resultado |
| `x_kind_kblocks` | `cp_data_kind × cp_kblocks` | Extremos acumulados ao longo de vários blocos |

### 12.3 `cg_mode` — interação CPU/DMA

| Coverpoint / cross | Bins | Por que importa |
|---|---|---|
| `cp_flags` | `irq`, `polling`, `irq_contend`, `contend` | Os quatro modos de espera do firmware |
| `cp_irq_seen` | 0, 1 | Caminho do irq até a CPU |
| `x_flags_tiles` | `cp_flags × cp_tiles` | Disputa da DMEM durante operações curtas e longas |

### 12.4 Meta, coleta e relatório

- **Meta:** 100 % de `cg_dims`, `cg_data` e `cg_mode` na regressão. Bins impossíveis são excluídos com `ignore_bins` e justificativa no código:
  - `lt_t` é vazio se T = 2;
  - `polling × irq_seen = 1` não pode acontecer.
- **Coleta:**
  - `COV=1` passa `-coverage functional -covworkdir cov_work -covtest <teste>_<seed>`;
  - no `report_phase`, `mm_coverage` imprime `cg_*.get_inst_coverage()` no log;
  - a regressão roda `imc -execcmd "merge cov_work/scope/* -out all; load all; report -summary"`.
- **Na apresentação:** percentual por covergroup e explicação do que ficou descoberto e de qual estímulo falta.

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

Executadas uma vez na construção do ambiente, sem fazer parte da regressão:

| Defeito provocado | Esperado |
|---|---|
| `INJECT_BUG` | `SB_C` + TEST FAIL |
| `+FW_HEX` apontando para um firmware que não escreve `MB_END` | `uvm_fatal` de timeout no driver, sem simulação travada |
| Driver alterado para escrever A com 1 elemento trocado depois do `MB_DOORBELL` | O ref model usa a A **lida**, e a divergência aparece em C — prova de que o monitor não depende do item do driver |
| Firmware que escreve uma palavra em C | `SB_C` ou `SB_GUARD` |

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
sw/                         firmware.s, mailbox.inc, mailbox_pkg.sv (já existentes)
sim/
├── Makefile                compile, run, wave, regress, clean
├── verif.f                 lista de arquivos (RTL + verif, na ordem dos pacotes)
└── regress.list            teste;seed por linha
```

Camadas: `mm_agent_pkg` → `mm_env_pkg` → `mm_test_pkg`. Cada pacote só importa o de baixo.

### 14.2 Comandos (`sim/Makefile`, Xcelium)

| Alvo | O que faz |
|---|---|
| `make -C sim clean` | Remove `xcelium.d`, `cov_work`, `waves.shm` e os logs |
| `make -C sim compile [T=4 PP=1 BUG=1]` | `make fw`, depois `xrun -elaborate -uvm -uvmhome CDNS-1.2 -sv -f verif.f -define DMA_ASSERT -define T=$(T) -define PP=$(PP) [-define INJECT_BUG]` |
| `make -C sim run TEST=mm_rand_test SEED=1234 [COV=1] [NUM_JOBS=50]` | `xrun -R +UVM_TESTNAME=$(TEST) -svseed $(SEED) [+COV -coverage functional -covworkdir cov_work -covtest $(TEST)_$(SEED)]` → `logs/$(TEST)_$(SEED).log` |
| `make -C sim wave TEST=mm_smoke_test` | O mesmo run com `+SHM -access +r`, depois `simvision waves.shm -input sim/waves.tcl` |
| `make -C sim regress` | Roda todo o `regress.list` com `COV=1`, junta a cobertura e escreve `logs/regress.log` com teste, seed, veredito, UVM_ERROR, UVM_FATAL e cobertura por covergroup |

### 14.3 Veredito

No `report_phase` do `mm_base_test`, a partir do `uvm_report_server`:

```
==== TEST PASS ====  mm_rand_test  seed=1234  UVM_ERROR=0  UVM_FATAL=0
==== TEST FAIL ====  mm_smoke_test seed=1     UVM_ERROR=4  UVM_FATAL=0
```

PASS exige `UVM_ERROR == 0`, `UVM_FATAL == 0` e `n_jobs > 0` no scoreboard. A regressão extrai a primeira coluna com `grep`.

### 14.4 `verif/README.md` (SD242 §8)

Deve conter:
- o DUT em um parágrafo;
- a função de cada arquivo (a árvore do §14.1);
- os comandos para compilar, rodar um teste, abrir o waveform e rodar a regressão;
- a lista de testes com o resultado esperado de cada um (tabela do §10).

Precisa ser suficiente para alguém de fora do grupo rodar a regressão.

---

## 15. Roteiro da demonstração (SD242 §10)

| Passo | Comando | O que mostrar |
|---|---|---|
| 1. Compilação limpa | `make -C sim clean compile` | Compilação sem erros |
| 2. Teste dirigido em batch | `make -C sim run TEST=mm_smoke_test SEED=1` | Topologia impressa pelo UVM, `SB: job 1 OK`, resumo do scoreboard, `TEST PASS` |
| 3. Teste aleatório com seed do professor | `make -C sim run TEST=mm_rand_test SEED=<seed> COV=1` | Seed no log, jobs com dimensões variadas, `TEST PASS` |
| 4. Cobertura | `make -C sim regress` (log pronto) ou `imc -load cov_work/scope/all` | Percentual por covergroup e os bins descobertos, com explicação |
| 5. Operação completa no SimVision | `make -C sim wave TEST=mm_smoke_test` | Sinais da tabela abaixo |
| 6. Ambiente detectando um erro | `make -C sim compile BUG=1 && make -C sim run TEST=mm_smoke_test SEED=1` | `uvm_error SB_C` com C[i][j], esperado e obtido; `TEST FAIL` |

**Sinais do passo 5** (salvos em `sim/waves.tcl`), na ordem em que aparecem numa operação:

| Fase | Sinais |
|---|---|
| Configuração pela CPU | `u_cpu.d_valid`, `d_addr`, `d_wdata` (escritas em `0x4000_0008` … `0x4000_0000`), `u_dma.u_regs.irq_en_q`, `start_q` |
| Leituras do DMA | `u_dma.m_arvalid`, `m_araddr`, `m_arlen`, `m_rvalid`, `m_rlast` |
| Processamento no systolic array | `u_accel.tile_start`, `tile_bank`, `first_k`, `last_k`, `acc_active`, `tile_done`, `pe_acc[0][0]` |
| Escrita de C | `u_dma.m_awvalid`, `m_awaddr`, `m_wvalid`, `m_wdata`, `m_bvalid`, `c_release` |
| Sinalização de término | `irq`, `u_dma.u_regs.done_q`, `error_q`, `err_code_q`, `u_cpu` estado WAIT → FETCH, escrita em `MB_END` (`0x1000_007C`) |

**Antes do dia:** ensaiar no servidor da disciplina, com o mesmo usuário, e gravar a tela da demonstração como contingência (SD242 §10).

---

## 16. Entregáveis e critérios de aceite

| Entregável (SD242 §9) | Conteúdo |
|---|---|
| Repositório | `verif/`, `sim/`, `sw/` e `verif/README.md`; commit identificado por tag (ex.: `uvm-final`) |
| Log de regressão | `sim/logs/regress.log`: todos os testes, a seed de cada execução, o veredito e a cobertura |
| Slides | PDF: arquitetura (§4), decisões U1–U6, transações, cobertura e resultados |
| Apresentação e demonstração | Os 6 passos do §15 |

**Aceite do ambiente:**
- [ ] Todos os testes do §10 em TEST PASS na regressão, com as seeds registradas.
- [ ] `INJECT_BUG` gera TEST FAIL com o elemento divergente apontado.
- [ ] As checagens do §13.2 feitas e registradas.
- [ ] Cobertura de 100 % ou cada bin descoberto explicado.
- [ ] `grep -r u_dut verif/agents verif/env verif/tests` vazio; nenhum `force` em `verif/`.
- [ ] `verif/README.md` seguido por alguém de fora do grupo.
- [ ] Demonstração ensaiada e gravada.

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
| 11 | Ensaio | — | 10 | Os 6 passos do §15 no servidor da disciplina, com gravação |

---

## 18. Riscos e questões em aberto

### 18.1 Riscos

| Risco | Impacto | Mitigação |
|---|---|---|
| `top.v`, xbar e adapter atrasados (P3) | Alto: o ambiente depende do DUT final | Começar pelos passos 1–4 assim que o `top.v` compilar, mesmo sem testes completos. A interface e as transações não dependem dele |
| Caminhos hierárquicos diferentes dos esperados no §2 | Baixo | Ficam isolados em `` `define `` no `top_tb.sv` |
| Tempo de simulação dos jobs 64×64×64 | Médio | Ficam só no `mm_edge_dims_test`; o aleatório vai até 32 |
| Polling por backdoor deixar a simulação lenta | Baixo | `poll_period` de 16 ciclos no cfg |
| Licença ou servidor indisponível no dia | Alto para a nota da demonstração | Gravação de tela da demonstração (SD242 §10) |

### 18.2 Questões em aberto

1. **Para o professor:** a escrita por backdoor na DMEM com a CPU rodando (depois do 1º job, com o firmware ocioso em `MB_STATE = IDLE`) é aceita dentro da alternativa A? O texto do SD242 §6 descreve a carga "com o sistema em reset". Justificativa: decisão U4 (§4.2).
2. **Para a equipe:** confirmar os nomes de instância do `top.v` (`u_mem`, `u_imem`, `u_cpu`, `u_dma`, `u_accel`) usados no §2 e no §15.
3. **Para a equipe:** responsáveis por cada passo do §17.
