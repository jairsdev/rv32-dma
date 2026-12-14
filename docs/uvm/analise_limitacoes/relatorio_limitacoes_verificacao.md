# Relatório de limitações da verificação UVM — top-level RV32I + DMA + Systolic Array

> **Fechamento (14/12/2026):** todas as lacunas e cenários deste relatório foram tratados na versão 0.2 do [plano de verificação](../plano_verificacao_uvm.md). As decisões da equipe sobre as questões da seção 9 estão no plano, §4.2 (U7–U29). Cada item, com o critério de fechamento e a evidência, está em [`fechamento_lacunas.md`](fechamento_lacunas.md). O texto abaixo fica como estava, como registro do estado analisado (commit `bce7fe2`).

| Item | Valor |
|---|---|
| Data | 14/12/2026 |
| Commit analisado | `bce7fe2` (`main`) |
| Escopo | Plano de verificação ([`../plano_verificacao_uvm.md`](../plano_verificacao_uvm.md)) e ambiente UVM (`verif/`, `sim/`) |
| Fora do escopo | TBs unitários (`tb/unit_*`): citados só quando servem de comparação |
| Método | Só análise estática: leitura do código, do plano, do SD242 e dos logs versionados. **Nenhuma simulação foi rodada** |

---

## 1. Resumo

- O "100 % de cobertura funcional" do [`sim/logs/regress.log`](../../../sim/logs/regress.log) é **real e consistente**. Os 180 bins somam 117 + 38 + 25, o log corresponde ao código atual e nenhum arquivo de `verif/`, `sim/` ou `rtl/` mudou depois dele.
- Esse número mede **só o modelo definido em `mm_coverage.sv`**, numa única configuração (T = 4, PINGPONG = 1) e somente para jobs que terminam sem erro.
- **Cobertura de código nunca foi medida.** A compilação usa `-coverage functional`.
- **Há quatro pontos em que o veredito pode dar TEST PASS com defeito presente** (LIM-01 a LIM-04):
  - as assertions do RTL não entram no veredito;
  - C é zerada antes de cada job;
  - a leitura da DMEM é feita em 2 estados;
  - não há checagem de escrita fora de C, exceto a palavra logo depois dela.
- Cenários que o DUT tem e o UVM não exercita:
  - os 4 códigos de erro;
  - `SOFT_RESET`;
  - escritas com `BUSY = 1`;
  - endereços diferentes dos fixos;
  - reset no meio de uma operação;
  - `PINGPONG = 0` e T ≠ 4;
  - backpressure no barramento.

---

## 2. Método e critérios

### 2.1 O que foi lido

| Tipo | Arquivos |
|---|---|
| Requisitos | `docs/uvm/Trabalho_Final_Verificacao_UVM.pdf` (SD242), `docs/spec/enunciado.pdf` (só dimensões), `docs/dma_mas.md` §13 e §16.4 |
| Plano | `docs/uvm/plano_verificacao_uvm.md` (inteiro) |
| Ambiente | Todos os arquivos de `verif/` e `sim/`, incluindo `sim/logs/regress.log` e `sim/logs/inject_bug_mm_smoke_test_1.log` |
| Firmware | `sw/firmware.s`, `sw/mailbox.inc` |
| RTL (para levantar cenários alcançáveis) | `rtl/dma/dma_assert.v`, `dma_ctrl.v`, `dma_regs.v`, `dma_c_fifo.v`, `dma_cmd_queue.v`, `dma_bank_ctrl.v`, `dma_rd_engine.v`, `dma_wr_engine.v`, `rtl/top/axi_xbar.v`, `axi_mem_ctrl.v`, `cpu_axi_adapter.v`, `sram_controller_onchip.v` |

### 2.2 O que não foi feito

- Nenhuma simulação. O Xcelium não está instalado na máquina onde a análise foi feita.
- Nenhum número de cobertura de código. A seção 6 traz só o procedimento.
- Os itens que dependem do comportamento do simulador estão marcados **"a confirmar no servidor"**, com o comando ou a verificação correspondente.

### 2.3 Critério da prioridade sugerida

A prioridade é **sugestão**; a decisão fica com o grupo.

| Prioridade | Critério |
|---|---|
| **Alta** | Pode deixar passar um defeito real com TEST PASS (mascara o veredito) |
| **Média** | Cenário alcançável no DUT que não é exercitado ou não é medido |
| **Baixa** | Documentação, redundância ou qualidade, sem efeito no veredito |

---

## 3. Tabela de lacunas

Status:
- **C** = confirmado na leitura do código;
- **S** = a confirmar no servidor.

### 3.1 Checagem (pode mascarar defeito)

| ID | Lacuna | Evidência | Impacto | O que precisa ser feito | Prior. | Status |
|---|---|---|---|---|---|---|
| LIM-01 | As assertions do RTL não entram no veredito | Checagens com `$error`: `rtl/dma/dma_assert.v:55-86` (H1–H6, com o contador `n_fail` em `:52`), `rtl/dma/dma_c_fifo.v:52-58`, `rtl/top/sram_controller_onchip.v:71-75` e `rtl/top/cpu_axi_adapter.v:150-157`. O veredito conta só `UVM_ERROR`/`UVM_FATAL` (`verif/tests/mm_base_test.sv:70-78`). Nenhum arquivo de `verif/` lê `n_fail`. O TB unitário lê (`tb/unit_dma/tb_dma.v:649`) | Uma violação de H1–H6, da FIFO de C ou do adapter pode coexistir com `TEST PASS`, se o Xcelium não tratar o `$error` como falha | Fazer as violações de assertion contarem no veredito do UVM e registrar no log quantas ocorreram | Alta | C (no código); S (efeito do `$error` no Xcelium) |
| LIM-02 | C é zerada pelo driver antes de cada job | `verif/agents/mm_agent/mm_driver.sv:79` | Um elemento de C que o DUT **não** escreve passa despercebido quando o esperado é 0: modo `ZEROS`, `IDENTITY` fora da diagonal ou qualquer C com zeros | Garantir que um elemento não escrito seja distinguível de um elemento escrito com 0 | Alta | C |
| LIM-03 | A DMEM é lida em 2 estados | `verif/agents/mm_agent/mm_if.sv:39-41` (`function automatic bit [31:0] dmem_read`). O monitor usa essa função para A, B e C (`mm_monitor.sv:105-127`) | Um X ou Z escrito pelo DUT vira 0 na leitura. Se o esperado for 0, a comparação passa. O `!==` do `mm_golden.sv:102` também compara valores já convertidos | Detectar X/Z em C, A, B e na caixa antes da conversão | Alta | C |
| LIM-04 | Escritas fora de C só são detectadas na palavra seguinte a C | Palavra-guarda: `mm_driver.sv:80`, `mm_monitor.sv:126`, `mm_scoreboard.sv:79`. A e B são lidas só no início do job (`mm_monitor.sv:61`) | Escritas espúrias antes de C, dentro de A ou B, na caixa ou em qualquer outra região da DMEM não geram erro | Checar, ao fim de cada job, que nenhuma região além de C foi alterada (A, B, a caixa fora dos campos de saída e o restante da DMEM) | Alta | C |
| LIM-05 | Não há checagem de protocolo AXI nem backpressure no top-level | `tb/common/axi_checker.v` e `tb/common/axi_rand_stall.v` existem, mas só `tb/unit_top/` e TBs unitários os usam. Nenhum arquivo de `verif/` os instancia | Uma violação de protocolo entre CPU, xbar, DMA e DMEM que não altere C passa. A latência da DMEM é sempre a mesma (`axi_mem_ctrl.v:19`), então caminhos de espera do DMA não são exercitados | Ter checagem de protocolo nos barramentos internos do top e variar a latência/ready | Média | C |
| LIM-06 | Campos observados sem valor esperado | `cycles` e `wait_count` têm `UVM_NOCOMPARE` (`mm_obs_item.sv:31,34`) e o scoreboard não os confere. O firmware diz que o UVM "pode conferir" a soma do rascunho do `F_CONTEND` (`sw/firmware.s:149-151`), e o monitor não lê `MB_SCRATCH` | Uma regressão de desempenho (`CYCLES` muito maior) ou um erro na contagem do `F_CONTEND` não aparece | Definir o que se espera de `CYCLES` e de `MB_WAIT_COUNT` e conferir. No `F_CONTEND`: soma do rascunho = `MB_WAIT_COUNT` | Média | C |
| LIM-07 | O reference model só sabe o caso de sucesso | `mm_ref_model.sv:47-53`: `status = 0x02`, `status_w1c = 0`, `irq_seen = flags[0]`, fixos | Nenhum job com erro, aborto ou `F_BUSY_WR` pode ser checado. O ambiente não suporta os cenários da seção 5 | O esperado precisa considerar `ERR_CODE`, o aborto (`STATUS = 0`, C parcial) e os campos `MB_BUSY_STATUS`/`MB_RB_*` | Média | C |
| LIM-08 | Só um tipo de falha injetada | `INJECT_BUG`: +1 no PE (0,0) quando `clr_acc` (plano §13.1). O log `sim/logs/inject_bug_mm_smoke_test_1.log` mostra 4 `SB_C` | Prova que o scoreboard pega erro de valor no acelerador. Não prova que o ambiente pega erro de endereço, de stride, de borda de tile, de irq ou de escrita fora de C | Ter falhas preparadas em outros pontos (DMA, xbar, firmware) e registrar o resultado de cada uma | Média | C |
| LIM-09 | As checagens do §13.2 não têm registro | Só o log do `INJECT_BUG` está versionado (`sim/Makefile`, `KEEP_LOGS`). `sim/fwcheck.py` gera `fw_no_end` e `fw_write_c`, e existe `-define MM_ENV_CHECK` (`mm_driver.sv:81-91`), mas não há log desses resultados | O aceite do plano (§16: "checagens do §13.2 feitas e registradas") não tem evidência no repositório | Rodar as checagens e versionar os logs ou o resultado | Média | C |
| LIM-10 | `SB_ORDER` não interrompe a comparação | `mm_scoreboard.sv:34-38`: depois do `uvm_error`, a comparação de C continua | Com par trocado, saem `SB_C` em série que confundem o diagnóstico. O veredito já é FAIL | Encerrar a comparação do par depois de `SB_ORDER` | Baixa | C |
| LIM-11 | O início e o fim do job são detectados por polling a cada 16 ciclos | `mm_monitor.sv:45-47,76`; espera fixa de `2·poll_period` no driver (`mm_driver.sv:114`) | Um job que comece e termine entre duas amostras não é visto. A falha é segura: o `check_phase` do teste compara jobs entregues × comparados (`mm_base_test.sv:65-67`) e dá FAIL | Registrar o limite no plano. Opcionalmente, medir a menor duração de job vista na regressão | Baixa | C |

### 3.2 Estímulo e cenários

| ID | Lacuna | Evidência | Impacto | O que precisa ser feito | Prior. | Status |
|---|---|---|---|---|---|---|
| LIM-12 | Endereços de A, B e C fixos | `mm_job_item.sv:13-15` (sem `rand`); a caixa os repassa ao DMA (`sw/firmware.s:84-89`) | Nenhum outro endereço-base, nenhuma sobreposição ou adjacência entre A, B e C, e nenhum C perto do fim da DMEM | Randomizar os endereços dentro da DMEM, respeitando o alinhamento, e cobri-los | Média | C |
| LIM-13 | Os códigos de erro não são exercitados no UVM | `dma_ctrl.v:96-97,133-158` (`ERR_DIM`, `ERR_ALIGN`, `ERR_READ`, `ERR_WRITE`); fontes alcançáveis no top: `axi_mem_ctrl.v:16-17` (SLVERR com `addr[27:16] ≠ 0`) e `axi_xbar.v:24-25` (DECERR fora de `0x1`/`0x4`). O plano exclui (§1.3) e remete aos TBs unitários | Todos são alcançáveis só com o conteúdo da caixa (`MB_DIM_*`, `MB_ADDR_*`). No sistema completo não há prova de que o firmware, o irq e o W1C tratam o erro | Decidir se entram no UVM (questão Q1). Se entrarem: estímulo, esperado (LIM-07) e cobertura | Média | C |
| LIM-14 | `SOFT_RESET` e `F_BUSY_WR` existem no firmware e não são usados | `sw/firmware.s:105-120` (`F_BUSY_WR`; o comentário da linha 109 diz que "o UVM confere"), `:165-183` (`F_SOFT_RESET`, `MB_SR_DELAY`). O monitor não lê `MB_BUSY_STATUS`, `MB_RB_ADDR_A` nem `MB_RB_DIM_M` | A regra "com BUSY, `ADDR_*`/`DIM_*`/`START` são ignorados" (`dma_regs.v:16`) e o aborto com dreno não são verificados no sistema. O comentário do firmware descreve uma checagem que não existe | Mesmo caso do LIM-13 (Q1). No mínimo, corrigir o comentário ou implementar a checagem | Média | C |
| LIM-15 | Reset só antes do 1º job | `mm_driver.sv:57-63` | `rst_n` é a única entrada funcional do DUT além do clock. Reset no meio de uma operação, ou entre jobs, não é exercitado | Ter cenário de reset assíncrono durante o job, com o esperado de que o sistema volta a funcionar | Média | C |
| LIM-16 | O pino `halt` não é observado | `verif/top/top_tb.sv:25,35` (`wire halt`, sem ligação ao `mm_if`) | Não se confere que a CPU para depois do `MB_EXIT` (`ebreak`, `sw/firmware.s:213`) | Observar `halt` e conferir no fim do teste | Baixa | C |
| LIM-17 | Dimensões > 64 não são exercitadas | O registrador aceita 16 bits (`dma_regs.v:206-208`). O enunciado não fixa limite. O plano fixa 1–64 (§1.3) e o item o impõe (`mm_job_item.sv:32-36`) | Jobs válidos que cabem na DMEM, como 1×1000×1, não são testados. Não está decidido se isso faz parte do requisito | Decisão do grupo (Q2) | Baixa | C |
| LIM-18 | O aleatório vai só até 32 | `mm_job_item.sv:39-43`. Valores > 32 só aparecem nos dirigidos: 40 (`mm_seq_lib.sv:119`) e 64 (`:81-83`) | Formas grandes e assimétricas só com os valores fixos 40 e 64 | Avaliar ampliar a faixa do aleatório | Baixa | C |
| LIM-19 | Só seeds fixas na regressão | `sim/regress.list` (10 seeds fixas) | A regressão nunca explora seeds novas | Ter uma rodada com seeds novas, registradas no log | Baixa | C |

### 3.3 Cobertura funcional

| ID | Lacuna | Evidência | Impacto | O que precisa ser feito | Prior. | Status |
|---|---|---|---|---|---|---|
| LIM-20 | Eixos sem covergroup | `mm_coverage.sv` só tem `cg_dims`, `cg_data` e `cg_mode` | Não são medidos: endereços; erros e `ERR_CODE`; `SOFT_RESET`/`BUSY_WR`; sequência de jobs (forma de um job após outro, decisão U4 do plano §4.2: "estado residual"); disputa CPU × DMA medida no barramento; latência/`CYCLES`; estado dos bancos ping-pong | Acrescentar os eixos que o grupo decidir verificar (depende de Q1) | Média | C |
| LIM-21 | Não há cross entre M e N nem entre os restos | Crosses existentes: `x_m_k`, `x_n_k` e `x_tiles_kblocks` (`mm_coverage.sv:55-57`). O `mm_dim_cross_seq` fecha `x_m_k`/`x_n_k` sempre com M = N (`mm_seq_lib.sv:122`) | Combinações como M pequeno × N grande, ou bordas simultâneas em M, N e K (`rem_m × rem_n × rem_k`), podem não ter ocorrido sem que o relatório mostre | Avaliar `cp_m × cp_n` e o cross dos restos | Média | C |
| LIM-22 | `x_flags_irq` e `cp_irq_seen` não acrescentam informação | `mm_coverage.sv:88,95-100`: com os `ignore_bins`, os 4 bins equivalem aos 4 de `cp_flags`; `irq_seen` é determinado por `F_IRQ` (o scoreboard exige isso, `mm_scoreboard.sv:84`) | 6 dos 180 bins são preenchidos automaticamente com `cp_flags` | Retirar ou trocar por algo observável independente das flags | Baixa | C |
| LIM-23 | Bins largos e `at_least` padrão | `cp_tiles` e `cp_kblocks` `[5:$]`/`[4:$]` (`:50,53`), `cp_c_mag` `[65536:$]` (`:69`). Não há `option.at_least`, então vale 1 | Um único job preenche cada bin; os extremos (por exemplo, 256 tiles do 64×64×64) não se distinguem dos intermediários | Avaliar bins para os extremos e `at_least > 1` nos bins críticos | Baixa | C |

### 3.4 Cobertura de código e configuração

| ID | Lacuna | Evidência | Impacto | O que precisa ser feito | Prior. | Status |
|---|---|---|---|---|---|---|
| LIM-24 | Cobertura de código nunca medida | `sim/Makefile:33-34` (`-coverage functional`); `sim/imc_merge.tcl` só tem relatórios de covergroup | Não se sabe quais linhas, ramos, estados de FSM e transições do RTL a regressão exercitou | Seguir o procedimento da seção 6 | Média | C |
| LIM-25 | Só T = 4 e PINGPONG = 1 | `sim/Makefile` (`T ?= 4`, `PP ?= 1`); `regress.log`, linha 1. Plano §1.3 | O código de `PINGPONG = 0` não é exercitado no UVM: a assertion H5 só existe com PP = 0 (`dma_assert.v:77`). Os `ignore_bins` para T = 2 (`mm_coverage.sv:31`) nunca rodaram. O SD242 §4 lista "mais de um `ARRAY_SIZE`" como item desejável | Decisão do grupo (Q3) | Média | C |

### 3.5 Plano de verificação (documentação)

| ID | Lacuna | Evidência | O que precisa ser feito | Prior. | Status |
|---|---|---|---|---|---|
| LIM-26 | O plano está desatualizado em relação ao código | Seção 4 deste relatório | Atualizar o plano e o histórico de versões (está em 0.1, linha 14) | Baixa | C |
| LIM-27 | A VREQ-17 (wrap do int32) não pode ser exercitada | Com `DIM_K` de 16 bits, o maior \|C\| possível é 65535 · 128 · 128 = 1 073 725 440 < 2³¹. Com K ≤ 64, 1 048 576. O plano (linha 100) cita o `mm_data_test` como prova | Reescrever a VREQ-17: o `mm_data_test` prova que não há saturação nem truncamento até \|C\| = 2²⁰. O wrap só é garantido pelo tipo `int` do ref model | Baixa | C |
| LIM-28 | O §13.2 contradiz o código no teste do driver com A alterada | Plano linha 554: "a divergência aparece em C". `mm_driver.sv:82-84`: "o teste tem de continuar passando". O correto pelo desenho é o segundo: o ref model usa a A lida da DMEM | Corrigir o texto do plano | Baixa | C |
| LIM-29 | Questão ao professor sem registro de resposta | Plano §18.2, item 1 (linha 711): backdoor na DMEM com a CPU rodando (decisão U4). O SD242 §6 descreve a carga "com o sistema em reset" | Registrar a resposta no plano (Q4) | Baixa | C |

---

## 4. Divergências entre o plano e a implementação

| Seção do plano | Plano diz | Implementação | Evidência |
|---|---|---|---|
| §6.1 `data_mode` | 7 modos | 8: inclui `NEGATIVE` | `mm_job_item.sv:3,94` |
| §7.2 `job_timeout_cycles` | 200 000 | 1 000 000 (o comentário explica: 64×64×64 passa de 170 000) | `mm_agent_cfg.sv:13` |
| §10 testes | 6 testes; regressão com "os 5 dirigidos" | 8 testes; a regressão tem 7 dirigidos (`mm_dim_cross_test` e `mm_golden_test` não estão no plano) | `sim/regress.list`, `mm_tests.sv`, `mm_golden.sv` |
| §10 `mm_data_test` | 15 jobs | 18 jobs | `regress.log`, linha `mm_data_test` |
| §12.1 `big` | `[33:64]` | `x > 32`. Na prática é igual, porque `c_dims_hw` limita a 64 | `mm_coverage.sv:115`, `mm_job_item.sv:32-36` |
| §12.3 `cg_mode` | 3 itens | 5 (inclui `x_flags_irq`, com `ignore_bins` dos dois lados) | `mm_coverage.sv:95-100` |
| §12.4 comando do IMC | `imc -execcmd "merge ...; report -summary"` | `imc -exec imc_merge.tcl`, com 3 relatórios | `sim/Makefile`, `sim/imc_merge.tcl` |
| §13.2 teste do driver com A alterada | "a divergência aparece em C" | O teste deve passar | LIM-28 |
| Histórico | Versão 0.1 (29/11/2026) | O ambiente mudou depois | Plano linha 14 |

---

## 5. Cenários faltantes (alcançáveis no DUT, não exercitados pelo UVM)

Cada cenário abaixo é alcançável **só com o conteúdo da caixa de correio ou com `rst_n`**, sem violar as regras do SD242 §6 (nada de `force` ou backdoor em registradores).

| # | Cenário | Como é alcançável | Linha do RTL/firmware | Lacuna |
|---|---|---|---|---|
| CEN-01 | `DIM_M`, `DIM_N` ou `DIM_K` = 0 → `ERR_CODE = 1` | `MB_DIM_* = 0` | `dma_ctrl.v:96,137-140` | LIM-13 |
| CEN-02 | Endereço desalinhado → `ERR_CODE = 2` | `MB_ADDR_*[1:0] ≠ 0` | `dma_ctrl.v:97,141-144` | LIM-13 |
| CEN-03 | Leitura com SLVERR → `ERR_CODE = 3`, dreno | `MB_ADDR_A` ou `MB_ADDR_B` em `0x1xxx_xxxx` com `addr[27:16] ≠ 0` | `axi_mem_ctrl.v:16-17`, `dma_rd_engine.v:282`, `dma_ctrl.v:151-154` | LIM-13 |
| CEN-04 | Leitura ou escrita com DECERR → `ERR_CODE = 3/4` | Endereço com `addr[31:28]` diferente de `0x1` e `0x4` | `axi_xbar.v:24-25`, `dma_wr_engine.v:333`, `dma_ctrl.v:155-158` | LIM-13 |
| CEN-05 | DMA endereçando a região dos próprios registradores | Endereço `0x4xxx_xxxx` | `axi_xbar.v:6-7` (S1 = `dma_regs`) | LIM-13 (comportamento esperado a definir: Q1) |
| CEN-06 | Erro seguido de job válido (limpeza dos bancos no `CHECK`) | Job com erro e depois um job normal | `dma_ctrl.v:17-19`; MAS §16.4 item 7 | LIM-13 |
| CEN-07 | `SOFT_RESET` em vários pontos da operação | `F_SOFT_RESET` + `MB_SR_DELAY` variável | `sw/firmware.s:165-183`, `dma_ctrl.v:133-134,159-161,166-171` | LIM-14 |
| CEN-08 | Escritas em `ADDR_*`, `DIM_*` e `START` com `BUSY = 1` | `F_BUSY_WR` | `sw/firmware.s:105-120`, `dma_regs.v:16` | LIM-14 |
| CEN-09 | Reset no meio de um job | `rst_n` | `mm_if.sv:12` | LIM-15 |
| CEN-10 | Endereços diferentes e adjacência entre A, B e C | `MB_ADDR_*` | `mm_job_item.sv:13-15` | LIM-12 |
| CEN-11 | `PINGPONG = 0` e T ≠ 4 | `-define PP=0`, `-define T=...` (já suportados no `top_tb.sv`) | `dma_bank_ctrl.v:10-12`, `dma_assert.v:77` | LIM-25 |
| CEN-12 | Latência e ready variáveis no barramento | Depende de mudança no top de teste (o `axi_mem_ctrl` tem latência fixa) | `axi_mem_ctrl.v:19` | LIM-05 (a forma é decisão do grupo, Q5) |
| CEN-13 | Dimensões > 64 dentro da DMEM | `MB_DIM_*` | `dma_regs.v:206-208` | LIM-17 (Q2) |

---

## 6. Cobertura de código: estado e procedimento

### 6.1 Estado

- **Não medida.** A elaboração usa `-coverage functional` (`sim/Makefile:34`).
- O `sim/imc_merge.tcl` gera só relatórios de covergroup.
- Não existe meta de cobertura de código no plano.

### 6.2 Procedimento

Todos os passos ficam **a validar no servidor**: as opções exatas do Xcelium e do IMC precisam ser conferidas na documentação da versão instalada (o log mostra `XCELIUM2409`).

1. **Elaboração.** Trocar `-coverage functional` por uma seleção que inclua bloco, expressão, FSM e toggle, além da funcional (por exemplo, `-coverage all` ou `-coverage b:e:f:t:u`). Limitar a coleta ao DUT (`top_tb.u_dut`), para que o testbench não entre na conta.
2. **Exclusões.** Decidir se `rtl/third_party/interface_amba/` entra na conta (Q6). Exclusões precisam de justificativa por item, como já é feito com os `ignore_bins`.
3. **Merge e relatório.** Acrescentar ao `imc_merge.tcl` os relatórios por métrica de código (resumo por módulo e itens não cobertos). Versionar o resumo junto com o `regress.log`.
4. **Análise.** Classificar cada item não coberto em uma de três classes:
   - **inalcançável no top**: por exemplo, código de `PINGPONG = 0` numa compilação com PP = 1, ou erro de protocolo que nenhum master do sistema gera. Fica excluído com justificativa;
   - **alcançável e não exercitado**: vira cenário novo;
   - **código morto**: vai para revisão do RTL.
5. **Repetir por configuração** (se Q3 for aceita): o código dependente de parâmetro só aparece na configuração correspondente.

### 6.3 Onde olhar primeiro

A expectativa abaixo vem da leitura do RTL e dos cenários da seção 5; não é medição.

| Módulo | Trechos que a regressão atual não deve alcançar | Por quê |
|---|---|---|
| `dma_ctrl.v` | `CT_CHECK` → `CT_ERROR` (`:137-144`), `CT_RUN` → `CT_DRAIN` (`:151-161`), `CT_DRAIN` (`:166-171`), `CT_ERROR` (`:173`) | Nenhum job com erro ou aborto (CEN-01 a CEN-07) |
| `dma_rd_engine.v`, `dma_wr_engine.v` | Ramos de `rd_err`/`wr_err` (`:282`, `:333`) | Nenhuma resposta diferente de OKAY |
| `dma_regs.v` | `SOFT_RESET`, escritas ignoradas com `BUSY`, W1C e set no mesmo ciclo (`:14-18`) | Firmware sem `F_SOFT_RESET`/`F_BUSY_WR` |
| `axi_xbar.v` | Slave padrão (DECERR, a partir de `:346`) | Nenhum endereço fora de `0x1`/`0x4` |
| `axi_mem_ctrl.v` e `third_party` | Caminho de SLVERR (`:16-17`) | Nenhum endereço com `addr[27:16] ≠ 0` |
| `cpu_axi_adapter.v` | Resposta de erro (`:18,102`) | A CPU só acessa endereços válidos |
| `dma_bank_ctrl.v`, `dma_load.v` | Ramos de `PINGPONG = 0` | A regressão só usa PP = 1 |

---

## 7. O que precisa mudar no plano de verificação

| Seção | Mudança necessária | Lacunas |
|---|---|---|
| Histórico | Nova versão registrando as mudanças desde a 0.1 | LIM-26 |
| §1.3 Escopo | Registrar a decisão sobre erros, `SOFT_RESET`, `F_BUSY_WR`, reset no meio do job, dimensões > 64 e configurações T/PP (Q1–Q3) | LIM-13, 14, 15, 17, 25 |
| §3 VREQ-17 | Reescrever a forma de comprovação | LIM-27 |
| §5.3 / §11 | Incluir as checagens que faltam: regiões fora de C, X/Z, C não escrita, assertions no veredito | LIM-01 a 04 |
| §6.1 | Incluir `NEGATIVE`; endereços randomizados, se adotados | LIM-12, LIM-26 |
| §7.2 | Atualizar `job_timeout_cycles` | LIM-26 |
| §10 | Incluir `mm_dim_cross_test` e `mm_golden_test`; corrigir a contagem de jobs; incluir os testes novos que o grupo decidir | LIM-26 |
| §12 | Atualizar `cg_mode`; acrescentar os eixos decididos; justificar ou retirar `x_flags_irq`; meta e procedimento de cobertura de código | LIM-20 a 24 |
| §13 | Ampliar a injeção de falhas; corrigir o texto do teste do driver; definir como as checagens ficam registradas | LIM-08, 09, 28 |
| §16 | Critério de aceite para a cobertura de código e para as assertions | LIM-01, LIM-24 |
| §18.2 | Registrar a resposta do professor sobre a decisão U4 | LIM-29 |

---

## 8. O que precisa mudar no ambiente UVM

Cada linha diz **o quê**, não **como**: a forma de implementar fica com o grupo.

| Componente | Mudança necessária | Lacunas |
|---|---|---|
| `mm_base_test` / veredito | Contar as violações de assertion do RTL; observar `halt` no fim | LIM-01, 16 |
| `mm_if` | Leitura que preserve X/Z para checagem | LIM-03 |
| `mm_driver` | Preenchimento de C que distinga elemento não escrito; reset no meio do job, se adotado | LIM-02, 15 |
| `mm_job_item` / sequences | Endereços randomizados; flags de erro, `SOFT_RESET` e `BUSY_WR`; faixa de dimensões | LIM-12 a 14, 17, 18 |
| `mm_monitor` | Ler as regiões fora de C no fim do job; ler `MB_SCRATCH`, `MB_BUSY_STATUS` e `MB_RB_*` | LIM-04, 06, 14 |
| `mm_ref_model` | Esperado para erro, aborto e `BUSY_WR`; esperado de `CYCLES`/`MB_WAIT_COUNT`, se definido | LIM-06, 07 |
| `mm_scoreboard` | Checagens novas; encerrar o par depois de `SB_ORDER` | LIM-04, 06, 10 |
| `mm_coverage` | Eixos novos e crosses; rever `x_flags_irq` e os bins largos | LIM-20 a 23 |
| Top de teste | Checagem de protocolo AXI e variação de ready/latência, se adotadas | LIM-05 |
| `sim/Makefile`, `imc_merge.tcl`, `regress.list` | Cobertura de código; configurações T/PP; seeds novas; versionar os logs das checagens | LIM-09, 19, 24, 25 |
| RTL (`INJECT_BUG`) ou firmware | Mais pontos de falha preparados | LIM-08 |

---

## 9. Questões em aberto para o grupo

O relatório não decide estas questões, que alteram o que precisa ser feito.

| # | Questão | Afeta |
|---|---|---|
| Q1 | Erros (`ERR_CODE` 1–4), `SOFT_RESET` e `F_BUSY_WR` passam a fazer parte do escopo do UVM, ou continuam só nos TBs unitários, como diz o plano §1.3? E qual é o comportamento esperado quando o DMA endereça a região dos próprios registradores (CEN-05)? | LIM-07, 13, 14, 20 |
| Q2 | O requisito de dimensões é 1–64 (decisão do grupo) ou vale todo o intervalo que cabe na DMEM? | LIM-17 |
| Q3 | A regressão deve rodar outras configurações (T ≠ 4, PINGPONG = 0)? Quais? | LIM-25 |
| Q4 | O professor respondeu à questão do §18.2 (backdoor com a CPU rodando)? | LIM-29 |
| Q5 | A variação de latência e de ready no barramento entra no top de teste? Isso exige mudar o top de teste, porque o `axi_mem_ctrl` tem latência fixa | LIM-05 |
| Q6 | `rtl/third_party/` entra na conta da cobertura de código? | LIM-24 |
| Q7 | Qual é a meta de cobertura de código e quais exclusões são aceitas? | LIM-24 |

---

## 10. Como confirmar os itens "a confirmar no servidor"

| Item | Verificação |
|---|---|
| LIM-01 (efeito do `$error`) | Na documentação do Xcelium instalado, conferir se `$error` em bloco procedural altera o código de saída ou a contagem de erros do `xrun`. Na prática: compilar uma cópia do RTL com uma violação proposital de uma das checagens de `DMA_ASSERT`, rodar o `mm_smoke_test` e observar se o log mostra a mensagem do `$error` junto com `TEST PASS` |
| Ocorrência atual de violações | Depois de uma regressão: `grep -lE "H[1-6]:\|dma_c_fifo:\|sram_controller_onchip:\|cpu_axi_adapter:" sim/logs/*.log` (só o `regress.log` e o log do `INJECT_BUG` estão versionados) |
| Seção 6.2 | Opções de cobertura de código do `xrun` e comandos de relatório do IMC na versão instalada |
