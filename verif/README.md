# Ambiente UVM do sistema completo

Ambiente UVM 1.2 (Cadence Xcelium) que verifica o `rtl/top/top.v` inteiro rodando o firmware real
(`sw/firmware.s`). O plano completo, com requisitos, decisões e critérios de aceite, está em
[`docs/uvm/plano_verificacao_uvm.md`](../docs/uvm/plano_verificacao_uvm.md).

## O DUT

O `top` calcula C = A × B (A e B int8, C int32). A CPU RV32I multiciclo roda o firmware da IMEM.
O firmware espera um job na caixa de correio da DMEM (`0x1000_0000`), configura o DMA pelo crossbar
AXI4 e espera o fim por `wfi` (irq), por polling ou disputando a DMEM com o DMA (`F_CONTEND`).
O DMA lê A e B da DMEM, o systolic array T×T calcula cada bloco e o DMA grava C de volta.
No fim, o firmware escreve `STATUS`, `CYCLES`, `CYC_COMPUTE`, `INFO` e por último `MB_END`.
O protocolo da caixa de correio está em `sw/mailbox.inc` e `sw/mailbox_pkg.sv`.

O ambiente só toca o DUT por dois caminhos:
- `rst_n` e `irq` pela `mm_if`;
- o backdoor da IMEM (carrega o firmware) e da DMEM (escreve A, B e a caixa de correio; lê C e as saídas).
  Os caminhos hierárquicos ficam só em `verif/top/top_tb_paths.svh`.

## Arquivos

```
verif/
├── agents/mm_agent/
│   ├── mm_if.sv            interface: clk, rst_n, irq e as tarefas de backdoor (IMEM e DMEM)
│   ├── mm_job_item.sv      transação de estímulo: M, N, K, flags, endereços, A, B, modo dos dados
│   ├── mm_obs_item.sv      transação observada/esperada: entradas lidas, C, STATUS, CYCLES, INFO, irq
│   ├── mm_agent_cfg.sv     T, PINGPONG, firmware, timeout por job, período de polling
│   ├── mm_sequencer.sv     typedef do sequencer
│   ├── mm_driver.sv        reset, carga do firmware, escrita de A/B/caixa e DOORBELL; espera MB_END
│   ├── mm_monitor.sv       detecta o início (STATE=RUN) e o fim (MB_END) e lê A, B, C e as saídas
│   ├── mm_agent.sv         agente (driver + sequencer + monitor)
│   ├── mm_seq_lib.sv       sequences dirigidas, aleatória e de saída (MB_EXIT)
│   └── mm_agent_pkg.sv     pacote do agente
├── env/
│   ├── mm_env_cfg.sv       configuração do env (cobertura liga/desliga)
│   ├── mm_ref_model.sv     calcula C e as saídas esperadas a partir de A e B **lidas** da DMEM
│   ├── mm_scoreboard.sv    compara observado × esperado (C, STATUS, INFO, CYC_COMPUTE, guarda, irq)
│   ├── mm_coverage.sv      covergroups cg_dims, cg_data e cg_mode
│   ├── mm_env.sv           env
│   └── mm_env_pkg.sv       pacote do env
├── tests/
│   ├── mm_base_test.sv     monta tudo, roda main_seq() + MB_EXIT e imprime o veredito
│   ├── mm_tests.sv         os testes dirigidos e o aleatório
│   ├── mm_golden.sv        mm_golden_test: vetores do model/golden.py e checker contra o c_expected.hex
│   └── mm_test_pkg.sv      pacote dos testes
└── top/
    ├── top_tb.sv           clock, DUT, interface, config_db, run_test()
    └── top_tb_paths.svh    caminhos hierárquicos da IMEM e da DMEM
sim/
├── Makefile                compile, run, wave, regress, clean
├── verif.f                 lista de arquivos (RTL + verificação, na ordem dos pacotes)
├── regress.list            teste;seed[;NUM_JOBS] por linha
├── golden.list             vetores do golden.py usados pelo mm_golden_test (make golden)
├── imc_merge.tcl           merge e relatório da cobertura no IMC
├── fwcheck.py              firmwares com defeito para as checagens do §13.2 (make fwcheck)
├── waves.tcl               sinais da demonstração no SimVision
└── logs/regress.log        resultado da última regressão (versionado)
```

## Como rodar

Pré-requisitos: Xcelium 24.09 com UVM CDNS-1.2 (`xrun`), IMC para a cobertura e Python 3
(o `make compile` monta o firmware com `sw/rvasm.py` e gera os vetores do `model/golden.py`). Todos os comandos são a partir da raiz do repositório.

| Comando | O que faz |
|---|---|
| `make -C sim clean compile` | Monta o firmware, gera os vetores do `golden.py` e compila o ambiente (T=4, PINGPONG=1) |
| `make -C sim compile T=8 PP=0` | Compila outra configuração do DUT |
| `make -C sim run TEST=mm_smoke_test SEED=1` | Roda um teste; log em `sim/logs/<teste>_<seed>.log` |
| `make -C sim run TEST=mm_rand_test SEED=1234 NUM_JOBS=50 COV=1` | Aleatório com seed e cobertura |
| `make -C sim wave TEST=mm_smoke_test` | Roda com `+SHM` e abre o SimVision com `sim/waves.tcl` (`make -C sim shm` só grava `sim/waves.shm`) |
| `make -C sim regress` | Compila, roda o `regress.list` com cobertura, junta no IMC e escreve `sim/logs/regress.log` |
| `make -C sim compile BUG=1 && make -C sim run TEST=mm_smoke_test` | Falha injetada no PE (0,0): tem de dar `SB_C` e TEST FAIL |

Outros plusargs: `+JOB_TIMEOUT=<ciclos>` (padrão 1 000 000), `+FW_HEX=<arquivo>`, `+GOLDEN_DIR=<dir>`, `+GOLDEN_LIST=<arquivo>`,
`+UVM_VERBOSITY=UVM_HIGH` (ou `VERB=UVM_HIGH` no make).

O veredito sai no fim de cada log:

```
==== TEST PASS ====  mm_smoke_test  seed=1  UVM_ERROR=0  UVM_FATAL=0  jobs=1
```

PASS exige `UVM_ERROR = 0`, `UVM_FATAL = 0`, pelo menos um job comparado e o número de jobs
comparados igual ao de jobs entregues ao DUT.

## Testes

| Teste | O que roda | Resultado esperado |
|---|---|---|
| `mm_smoke_test` | 1 job 6×5×7 (M×K×N) com `F_IRQ`: caminho completo sequence → driver → DUT → monitor → scoreboard | TEST PASS, 1 job, 42 elementos |
| `mm_cases_test` | Casos do golden model (README §8): 2×2×2, 4×4×4, 6×5×7, 8×8×8 extremos, 1×1×1, 3×64×3 e 16×16×16 | TEST PASS, 7 jobs |
| `mm_edge_dims_test` | Cada dimensão em {1, T−1, T, T+1, 2T, 2T+1}, mais 1×64×1, 64×1×64 e 64×64×64 | TEST PASS, 21 jobs |
| `mm_dim_cross_test` | Todos os pares de categoria (1, T−1, T, 2T, T+1, 40) de M×K, com N na categoria de M: fecha os crosses `x_m_k` e `x_n_k` | TEST PASS, 36 jobs |
| `mm_data_test` | 8×8×8 e 6×5×7 em cada modo de dados (aleatório, extremos, zeros, uns, identidade, sinais alternados, pequenos, só negativos), extremos com K = 64 e só negativos com K = 64 | TEST PASS, 18 jobs |
| `mm_wait_modes_test` | O mesmo job com `wfi`, polling, `wfi` + disputa e polling + disputa; confere o irq | TEST PASS, 4 jobs |
| `mm_rand_test` | `NUM_JOBS` jobs (padrão 20) com dimensões, flags e dados aleatórios, reprodutível pela seed | TEST PASS, `NUM_JOBS` jobs |
| `mm_golden_test` | Os 6 casos do README §8 e 3 aleatórios (até 64×64×64) gerados pelo `model/golden.py`: A e B vêm do `dmem.hex` dele, e o `mm_golden_checker` confere C contra o `c_expected.hex`. O scoreboard continua conferindo contra o ref model SV, então DUT, ref model e `golden.py` têm de concordar | TEST PASS, 9 jobs, `golden.py: ... divergencias=0` |
| `mm_smoke_test` com `BUG=1` | Teste negativo: o PE (0,0) soma 1 a mais no primeiro produto de cada tile | TEST FAIL com `SB_C` nos elementos C[i0][j0], i0 e j0 múltiplos de T ([log](../sim/logs/inject_bug_mm_smoke_test_1.log)) |
| `mm_golden_test` com `BUG=1` | O mesmo defeito visto pelo checker do `golden.py` | TEST FAIL com `GOLDEN_C` e `SB_C` |

Resultado da última regressão (seeds, veredito de cada execução e cobertura): [`sim/logs/regress.log`](../sim/logs/regress.log).

## Checagens do próprio ambiente (plano §13.2)

Feitas para provar que o ambiente acusa defeitos, e não só que passa. Ficam fora da regressão.

| Defeito provocado | Comando | Resultado |
|---|---|---|
| Falha no PE (0,0) (`INJECT_BUG`) | `make -C sim compile BUG=1 && make -C sim run TEST=mm_smoke_test` | `SB_C` em C[0][0], C[0][4], C[4][0] e C[4][4]; TEST FAIL. Com `TEST=mm_golden_test`, também `GOLDEN_C` |
| Firmware que nunca escreve `MB_END` | `make -C sim fwcheck && make -C sim run TEST=mm_smoke_test SEED=101 FW_HEX=../build/fwcheck/fw_no_end.hex PLUSARGS=+JOB_TIMEOUT=50000` | `uvm_fatal DRV_TIMEOUT` depois de 50 000 ciclos, TEST FAIL e fim normal da simulação (sem travar) |
| Firmware que escreve uma palavra em C | `make -C sim run TEST=mm_wait_modes_test SEED=102 FW_HEX=../build/fwcheck/fw_write_c.hex` | `SB_C` com obtido = 85 (0x55) em C[0][0] nos 4 jobs; TEST FAIL |
| DMEM com A[0][0] diferente do item do driver | `make -C sim compile ENV_CHECK=1 && make -C sim run TEST=mm_cases_test SEED=103` | TEST PASS nos 7 jobs: o ref model usa a A lida da DMEM (a mesma que o DMA lê), não a do item. Prova que monitor e scoreboard não dependem do driver |

Depois de `BUG=1` ou `ENV_CHECK=1`, rode `make -C sim compile` de novo para voltar ao RTL e ao driver normais.

## O que o scoreboard confere em cada job

- C inteiro contra o reference model (int8 × int8 → int32 com wrap), calculado a partir de A e B lidas da DMEM;
- `STATUS = DONE`, `STATUS_W1C = 0` e `STATE = IDLE` no fim;
- `INFO` (T, PINGPONG, largura de dados, profundidade da fila e versão);
- `CYC_COMPUTE = ⌈M/T⌉·⌈N/T⌉·⌈K/T⌉·(3T−1)`;
- a palavra de guarda logo depois de C (o DMA não pode escrever fora de C);
- irq visto se e só se `F_IRQ` estava ligado;
- timeout por job (sem travar a simulação).

## Cobertura

`COV=1` liga o `mm_coverage` e grava a base em `sim/cov_work/scope/<teste>_<seed>`.
O `make regress` junta todas as bases no IMC (`sim/imc_merge.tcl`), e o resumo vai para o fim do
`sim/logs/regress.log`. Para abrir no IMC: `imc -load sim/cov_work/scope/all`.

- `cg_dims`: M, N e K por categoria (1, < T, = T, múltiplo de T, não múltiplo, > 32), o resto da divisão por T, o número de tiles e de blocos de K, e os crosses M×K, N×K e tiles × blocos de K.
- `cg_data`: o tipo dos dados de A e B (zeros, com −128 e 127, só com −128, só com 127, sinais mistos, só positivos, só negativos), o maior |C| e o sinal de C, e o cross tipo × blocos de K.
- `cg_mode`: modo de espera do firmware (`wfi`, polling e os dois com disputa da DMEM), irq visto, e os crosses modo × tiles e modo × irq. Bins impossíveis ficam em `ignore_bins`, com o motivo no código (por exemplo, irq sem `F_IRQ`).

Na última regressão: **100 % nos três covergroups (180/180 bins)**.
