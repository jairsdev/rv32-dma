# Ambiente UVM do sistema completo

Ambiente UVM 1.2 (Cadence Xcelium 24.09 + IMC 24.09) que verifica o `rtl/top/top.v` inteiro rodando o
firmware real (`sw/firmware.s`). O plano completo (requisitos, decisões U1–U29, checagens, cobertura,
critérios de aceite e o registro de todas as alterações da v0.2) está em
[`docs/uvm/plano_verificacao_uvm.md`](../docs/uvm/plano_verificacao_uvm.md). O fechamento das lacunas do
relatório de limitações, item por item e com evidência, está em
[`docs/uvm/analise_limitacoes/fechamento_lacunas.md`](../docs/uvm/analise_limitacoes/fechamento_lacunas.md).

## O DUT

O `top` calcula C = A × B (A e B int8, C int32), com M, N e K de 1 a 64. A CPU RV32I multiciclo roda o
firmware da IMEM. O firmware espera um job na caixa de correio da DMEM (`0x1000_0000`), configura o DMA
pelo crossbar AXI4 e espera o fim por `wfi` (irq), por polling ou disputando a DMEM com o DMA
(`F_CONTEND`). Também pode abortar o job (`F_SOFT_RESET`) ou tentar reescrever registradores com o DMA
ocupado (`F_BUSY_WR`). O DMA lê A e B da DMEM, o systolic array T×T calcula cada bloco e o DMA grava C
de volta. Configurações inválidas (dimensão 0, endereço desalinhado, região fora da DMEM) terminam com
`ERR_CODE` 1–4. No fim, o firmware escreve `STATUS`, `CYCLES`, `CYC_COMPUTE`, `INFO` e por último
`MB_END`. O protocolo da caixa está em `sw/mailbox.inc` e `sw/mailbox_pkg.sv`.

O ambiente só toca o DUT por estes caminhos (SD242 §6, conferido por `make -C sim envlint`):
- `rst_n` e `irq` pela `mm_if`;
- o backdoor da IMEM (firmware) e da DMEM (A, B, C preenchida com `0xC5C5_C5C5` e a caixa; leitura de tudo
  em 4 estados). Os caminhos hierárquicos ficam só em `verif/top/top_tb_paths.svh` e no `top_tb.sv`;
- referências hierárquicas só no `top_tb.sv`, para os 6 `axi_checker`, o contador de falhas do
  `dma_assert`, o pino `halt` e o contador de disputa da DMEM.

## Onde roda

No WSL `cademics-novo`, que tem só o software da Cadence (`xrun`, `imc`, `simvision`) e um Python em
`/opt/cadence-edu-python`. Não há iverilog: os TBs da raiz também rodam com `SIM=xcelium`.

Do PowerShell, o caminho do projeto tem espaço, então use o `--cd` do `wsl`:

```
wsl -d cademics-novo --cd "C:\caminho\do\projeto" -- bash -lc "make -C sim <alvo>"
```

ou, para o fluxo completo, `powershell -ExecutionPolicy Bypass -File sim\full_flow.ps1 [-NewSeeds 5] [-OpenImc]`.

## Arquivos

```
verif/
├── agents/mm_agent/
│   ├── mm_defs.sv          mapa da DMEM, C_POISON, palavra-guarda, defeitos (mm_inj_e), desfechos
│   ├── mm_if.sv            clk, rst_n, irq, halt, contadores do top_tb e o backdoor (IMEM/DMEM, 4 estados)
│   ├── mm_job_item.sv      estímulo: M, N, K, flags, endereços aleatórios, defeito, atrasos, dados
│   ├── mm_obs_item.sv      observado/esperado: entradas lidas, C, caixa, diff da DMEM, X/Z, desfecho
│   ├── mm_agent_cfg.sv     T, PINGPONG, firmware, +STALL, timeout por job, teto de CYCLES
│   ├── mm_sequencer.sv     typedef do sequencer
│   ├── mm_driver.sv        reset, firmware, A/B/C/caixa, DOORBELL, reset no meio do job
│   ├── mm_monitor.sv       início/fim do job, snapshot da DMEM, leitura de A, B, C e da caixa
│   ├── mm_agent.sv         agente
│   ├── mm_seq_lib.sv       sequences dirigidas, aleatórias e de saída
│   └── mm_agent_pkg.sv     pacote do agente
├── env/
│   ├── mm_env_cfg.sv       configuração do env
│   ├── mm_ref_model.sv     desfecho, C e saídas esperadas a partir das entradas LIDAS da DMEM
│   ├── mm_scoreboard.sv    17 checagens por job (plano §11.4)
│   ├── mm_coverage.sv      7 covergroups (plano §12)
│   ├── mm_env.sv           env
│   └── mm_env_pkg.sv       pacote do env
├── tests/
│   ├── mm_base_test.sv     monta tudo, roda main_seq() + MB_EXIT, confere halt, assertions e AXI
│   ├── mm_tests.sv         os testes da tabela abaixo
│   ├── mm_golden.sv        mm_golden_test: vetores e C do model/golden.py
│   └── mm_test_pkg.sv      pacote dos testes
└── top/
    ├── top_tb.sv           clock, DUT, interface, 6 axi_checker, contadores, config_db, run_test()
    └── top_tb_paths.svh    caminhos hierárquicos da IMEM e da DMEM
sim/
├── Makefile                todos os alvos (tabela abaixo)
├── verif.f                 lista de arquivos (RTL + tb/common + verificação)
├── regress.list            teste;seed[;NUM_JOBS[;PLUSARGS]] por linha
├── golden.list             vetores do golden.py para o mm_golden_test
├── cov_code.ccf            cobertura de código do DUT (sem rtl/third_party)
├── imc_merge.tcl           merge de uma configuração no IMC
├── imc_union.tcl           união das 6 configurações
├── imc_reports.tcl         relatórios de cobertura (texto e HTML)
├── cov_check.py            portões de cobertura (metas e lacunas aceitas)
├── cov_accepted.txt        lacunas de cobertura aceitas pela equipe, com o motivo
├── fwcheck.py              firmwares com defeito para o envcheck
├── envcheck.list           casos do envcheck
├── envcheck.sh             executor do envcheck
├── full.sh                 fluxo completo
├── cov_view.sh             make cov: abre a cobertura no IMC
├── full_flow.ps1           fluxo completo a partir do Windows
├── waves.tcl               sinais da demonstração no SimVision
└── logs/                   regress.log (versionado); <CFG>/, cov/, envcheck/ e full.log saem na execução
```

Cada configuração `CFG = T<T>_PP<PP>` (T ∈ {2, 4, 8}, PP ∈ {0, 1}) tem biblioteca, logs e cobertura
próprios: `sim/work/<CFG>/`, `sim/logs/<CFG>/`, `sim/cov_work/<CFG>/`, `sim/cov_merged/<CFG>/`.

## Como rodar

Todos os comandos a partir da raiz do repositório, dentro do WSL.

| Comando | O que faz |
|---|---|
| `make -C sim full [NEW_SEEDS=5] [OPEN_IMC=1]` | **Tudo, de ponta a ponta:** clean, firmware, envlint, regressão nas 6 configurações, união da cobertura, portões, envcheck, inject_bug e os TBs da raiz. Resumo em `sim/logs/full.log`, que termina em `FLUXO COMPLETO: PASS` ou `FAIL` |
| `make -C sim compile [T=4 PP=1]` | Firmware, vetores do `golden.py` e compilação de uma configuração |
| `make -C sim run TEST=mm_smoke_test SEED=1 [T= PP=]` | Um teste; log em `sim/logs/<CFG>/<teste>_<seed>.log`. Usa a biblioteca do `make -C sim compile` com os mesmos `T` e `PP`: rode o `compile` antes, senão o `xrun` para com `NOSTUP` |
| `make -C sim run TEST=mm_rand_full_test SEED=1234 NUM_JOBS=40 COV=1 PLUSARGS=+STALL` | Aleatório com todos os desfechos, cobertura e backpressure AXI |
| `make -C sim wave TEST=mm_smoke_test` | Roda com `+SHM` e abre o SimVision com `sim/waves.tcl`. Também precisa do `compile` antes |
| `make -C sim regress [T=4 PP=1] [NEW_SEEDS=5]` | Uma configuração: `regress.list` + seeds novas, cobertura e `sim/logs/<CFG>/regress.log` |
| `make -C sim regress_all [NEW_SEEDS=5]` | As 6 configurações em paralelo, união e portões: `sim/logs/regress.log` |
| `make -C sim cov [CFG=T4_PP1] [MERGE=1]` | Abre o IMC com a cobertura (funcional e de código). Sem `CFG`, abre a união das 6 configurações. `MERGE=1` refaz o merge antes. Se a base não existir, diz qual comando a gera e para. O IMC continua aberto depois que o terminal fecha; log em `sim/logs/cov/<CFG>/imc_gui.log` |
| `make -C sim cov_report CFG=<...>` | Só os relatórios, em `sim/logs/cov/<CFG>/` |
| `make -C sim envcheck` | Autotestes do ambiente: `sim/logs/envcheck/envcheck.log` |
| `make -C sim envlint` | Regras do SD242 §6 no código do ambiente |
| `make -C sim inject_bug` | Falha injetada no PE (0,0): tem de dar TEST FAIL com 4 `SB_C` |
| `make -C sim clean` | Apaga bibliotecas, bases de cobertura e logs não versionados |

Plusargs (`PLUSARGS="..."` no make): `+STALL` (backpressure no M1 e na S0), `+STALL_SEED=<n>`,
`+JOB_TIMEOUT=<ciclos>` (padrão automático por job), `+GLOBAL_TIMEOUT_NS=<ns>`, `+FW_HEX=<arquivo>`,
`+CYC_BOUND_SCALE=<pct>` (só autoteste), `+GOLDEN_DIR`, `+GOLDEN_LIST`. Verbosidade: `VERB=UVM_HIGH`.

O veredito sai no fim de cada log:

```
==== TEST PASS ====  mm_smoke_test  seed=1  UVM_ERROR=0  UVM_FATAL=0  jobs=1  stall=0
```

PASS exige `UVM_ERROR = 0`, `UVM_FATAL = 0`, pelo menos um job comparado, contagem de jobs e de resets
coerente, nenhuma falha das assertions do RTL e nenhuma violação AXI. Se o log tiver um `$error` do RTL
ou uma violação de `axi_checker`, o `make run` acrescenta `==== RTL CHECK FAIL ====`, e a regressão conta
como FAIL mesmo com o UVM em PASS.

## Testes

Contagem de jobs igual nas 6 configurações (sequências dirigidas fixas).

| Teste | O que roda | Resultado esperado |
|---|---|---|
| `mm_smoke_test` | 1 job 6×5×7 com `F_IRQ` | TEST PASS, 1 job |
| `mm_cases_test` | Casos do golden model: 2×2×2, 4×4×4, 6×5×7, 8×8×8 extremos, 1×1×1, 3×64×3, 16×16×16 | TEST PASS, 7 jobs |
| `mm_edge_dims_test` | Cada dimensão em {1, T−1, T, T+1, 2T, 2T+1}; 1×64×1, 64×1×64, 64×64×64 | TEST PASS, 21 jobs |
| `mm_dim_cross_test` | Pares de categoria M×K e N×K | TEST PASS, 36 jobs |
| `mm_dim_mn_test` | Pares de categoria M×N com endereços aleatórios | TEST PASS, 36 jobs |
| `mm_data_test` | Cada modo de dados, extremos e negativos com K = 64, \|C\| = 2²⁰ | TEST PASS, 21 jobs |
| `mm_wait_modes_test` | O mesmo job em `wfi`, polling e com disputa da DMEM | TEST PASS, 4 jobs |
| `mm_golden_test` | Vetores do `model/golden.py`; DUT, ref model e `golden.py` têm de concordar | TEST PASS, 9 jobs |
| `mm_addr_test` | A, B e C encostados, no fim da DMEM, cruzando 4 KiB, aleatórios | TEST PASS, 27 jobs |
| `mm_err_test` | Cada defeito de configuração (`ERR_CODE` 1–4) e prioridades, cada um seguido de job válido | TEST PASS, 64 jobs |
| `mm_soft_reset_test` | `SOFT_RESET` em vários instantes; DONE antes do aborto | TEST PASS, 38 jobs |
| `mm_busy_wr_test` | Escritas com o DMA ocupado são ignoradas | TEST PASS, 12 jobs |
| `mm_reset_test` | Reset no meio do job e entre jobs | TEST PASS, 8 jobs comparados, 5 descartados |
| `mm_rand_test` | Aleatório, dimensões até 64, endereços aleatórios | TEST PASS, `NUM_JOBS` jobs (30 na regressão) |
| `mm_rand_full_test` | Aleatório com todos os desfechos (erro, aborto, `BUSY_WR`, reset) | TEST PASS, `NUM_JOBS` jobs (40 na regressão, menos os descartados por reset) |
| `mm_smoke_test` com `BUG=1` | Teste negativo: PE (0,0) soma 1 a mais | TEST FAIL com 4 `SB_C` (`make -C sim inject_bug`) |

A regressão (`sim/regress.list`) roda cada dirigido com seed 1, os de borda, espera, endereço, erro,
aborto, `BUSY_WR` e reset também com seed 2 e `+STALL`, o `mm_rand_full_test` com 4 seeds e o
`mm_rand_test` com 10 seeds fixas mais `NEW_SEEDS` seeds novas, gravadas no log.

## O que o scoreboard confere em cada job

Desfecho (OK, `ERR_DIM`, `ERR_ALIGN`, `ERR_READ`, `ERR_WRITE`, aborto) previsto só pela configuração lida
da caixa; `STATUS`, `STATUS_W1C` e `STATE`; C inteiro contra o ref model (jobs OK), com identificação de
elemento não escrito; X/Z em qualquer palavra; nenhuma escrita na DMEM fora das regiões permitidas;
palavra-guarda; `INFO`; `CYC_COMPUTE`; `CYC_COMPUTE ≤ CYCLES ≤ teto`; contagem de espera e rascunho do
`F_CONTEND`; readback do `F_BUSY_WR`; `halt` em 0 durante o job; irq conforme `F_IRQ`. Lista completa
com as mensagens no plano, §11.4.

## Autotestes do ambiente (`make -C sim envcheck`)

15 casos, cada um coloca um defeito só no ambiente (define `MM_ENV_CHECK_*`) ou só no firmware
(variantes do `sim/fwcheck.py`) e confere que a checagem certa dispara. O RTL nunca muda. Lista no plano,
§13.3; o resultado sai em `sim/logs/envcheck/envcheck.log` (não versionado).

## Cobertura

- **Funcional:** `cg_dims`, `cg_data`, `cg_mode`, `cg_addr`, `cg_outcome`, `cg_seq`, `cg_bus` (plano §12).
  Meta: 100 % em cada configuração.
- **Código** do DUT (`top_tb.u_dut`, sem `rtl/third_party`): bloco, expressão, FSM e toggle. Metas na
  união das 6 configurações: bloco ≥ 95 %, expressão ≥ 90 %, estados 100 %, transições ≥ 90 %.
- **Lacunas aceitas:** o que não pode ser coberto no top (condições de falha das assertions, instruções
  que o firmware não usa, bursts que nenhum master gera etc.) está em `sim/cov_accepted.txt`, com o
  motivo. O portão só aceita exatamente esses itens: qualquer item novo derruba a regressão.
- **Ver no IMC:** `make -C sim cov` (união) ou `make -C sim cov CFG=T8_PP1` (uma configuração). Funcional
  em `uvm_test_top.env.coverage`; código em `top_tb.u_dut`. O terminal mostra também as métricas da base
  contra as metas. Relatórios de texto e HTML em `sim/logs/cov/<CFG>/`.

Resultado da última regressão: [`sim/logs/regress.log`](../sim/logs/regress.log). O `make -C sim full`
gera também o `sim/logs/full.log`, que não é versionado. Resumo no plano, §16.1.
