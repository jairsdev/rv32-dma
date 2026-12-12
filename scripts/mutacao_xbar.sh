#!/bin/bash
# Testa o TB-XBAR (tb/unit_xbar/tb_axi_xbar.v): injeta defeitos de proposito
# no axi_xbar, um de cada vez, e mostra se o TB acusa cada um.
#   scripts/mutacao_xbar.sh        (roda com o Icarus; ~5 min)
# Resultado esperado: FALHA em todos, menos "WREADY antes da grant", que e
# equivalente com estes slaves (o WREADY deles so sobe com uma escrita em
# andamento, entao tirar o w_busy do WREADY nao muda nada que se possa observar).
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
cd "$RAIZ"
mkdir -p build/mut
SRC="tb/unit_xbar/tb_axi_xbar.v tb/common/axi_checker.v tb/common/axi_rand_stall.v $(tr -d '\r' < rtl/top/axi_mem_ctrl.f | tr '\n' ' ')"
run() {
  name=$1; expr=$2
  sed "$expr" rtl/top/axi_xbar.v > build/mut/axi_xbar.v
  if cmp -s build/mut/axi_xbar.v rtl/top/axi_xbar.v; then echo "$name: MUTACAO NAO APLICADA"; return; fi
  iverilog -g2012 -I rtl/common -o build/mut/x.vvp build/mut/axi_xbar.v $SRC 2>&1 | grep -v timescale | head -3
  r=$(timeout 300 vvp -n build/mut/x.vvp +NRAND=100 | grep -E "^TB_XBAR|FALHA" | head -3 | tr '\n' '|')
  echo "$name: ${r:-SEM VEREDITO (timeout)}"
}
run "trava R solta no AR"          's/if (sl_rvalid\[s\] \&\& sl_rready\[s\] \&\& sl_rlast\[s\])/if (sl_arvalid[s] \&\& sl_arready[s])/'
run "trava W solta no AW"          's/if (sl_bvalid\[s\] \&\& sl_bready\[s\])$/if (sl_awvalid[s] \&\& sl_awready[s])/'
run "ID sem indice do master"      's/assign sl_arid\[gs\]    = {ro, /assign sl_arid[gs]    = {1'"'"'b0, /'
run "prioridade fixa M0"           's/r_own\[s\]  <= ~r_last\[s\];/r_own[s]  <= 1'"'"'b0;/'
run "slave padrao responde OKAY"   's/localparam \[1:0\] RESP_DECERR = 2'"'"'b11;/localparam [1:0] RESP_DECERR = 2'"'"'b00;/'
run "W sem filtro do dono"         's/assign sl_wvalid\[gs\]  = w_busy\[gs\] \&\& !w_w_done\[gs\] \&\& (wo ? m1_wvalid : m0_wvalid);/assign sl_wvalid[gs]  = w_busy[gs] \&\& !w_w_done[gs] \&\& (m1_wvalid | m0_wvalid);/'
run "slave padrao sem RLAST"       's/assign sl_rlast\[SD\]   = ds_r_act \&\& (ds_r_cnt == ds_r_len);/assign sl_rlast[SD]   = ds_r_act;/'
run "WREADY antes da grant"        's/if (w_busy\[k\] \&\& !w_w_done\[k\] \&\& sl_wready\[k\]) begin/if (!w_w_done[k] \&\& sl_wready[k]) begin/'
echo FIM
