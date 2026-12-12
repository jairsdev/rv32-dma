# Forma de onda guardada: operação completa no top-level

`waves.shm/` é a forma de onda do `mm_smoke_test` (seed 1) do ambiente UVM, gravada no Xcelium 24.09 com
`make -C sim shm TEST=mm_smoke_test SEED=1`. O `top` está com T = 4 e PINGPONG = 1, e roda um job 6×5×7 (M×K×N) com `F_IRQ`.
É a forma de onda pedida no enunciado §7 e no MAS §16.5.

Para abrir no SimVision, com os sinais da demonstração em ordem e separados por fase (`sim/waves.tcl`):

```
cd docs/waves
simvision waves.shm -input ../../sim/waves.tcl
```

A mesma operação em imagem: [`docs/img/wave_top_smoke.png`](../img/wave_top_smoke.png), gerada a partir desta SHM
(`simvisdbutil ... -vcd` + `scripts/wave_png.py`).

| Tempo (aprox.) | O que acontece |
|---|---|
| 0,1 µs | Reset solto; o driver UVM já escreveu A, B e a caixa de correio, e o firmware sai do boot |
| 0,1 a 3,3 µs | A CPU lê o job da caixa e escreve `ADDR_A/B/C`, `DIM_M/N/K` e `CTRL` (START + IRQ_EN) do DMA pelo crossbar |
| 3,3 µs | `start_q`; a CPU entra em `wfi` (estado WAIT) |
| 3,3 a 6,1 µs | O DMA lê A e B em bursts, o systolic array calcula os 8 tiles (2×2 blocos de C × 2 blocos de K) e o DMA grava C |
| 6,4 µs | `done_q` e `irq` sobem; a CPU sai do WAIT |
| 6,4 a 8 µs | O firmware limpa o status (W1C, o irq cai), escreve STATUS, CYCLES, CYC_COMPUTE e INFO, e por último `MB_END` |

`CYCLES` = 313 e `CYC_COMPUTE` = 88 nesse job, os mesmos números do TB-TOP.
