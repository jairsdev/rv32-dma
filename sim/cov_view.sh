#!/bin/bash
# Abre a cobertura (funcional + codigo) no IMC, interface grafica
# (plano de verificacao, secoes 12.4 e 14.2). Chamado por:
#   make -C sim cov [CFG=union|T2_PP0|T2_PP1|T4_PP0|T4_PP1|T8_PP0|T8_PP1] [MERGE=1]
#
#  - CFG padrao: union (as 6 configuracoes juntas)
#  - MERGE=1: refaz o merge da base (make cov_report) antes de abrir
#  - base inexistente: avisa qual comando a gera e para (nao roda regressao)
#  - sem DISPLAY/WAYLAND_DISPLAY (WSLg): avisa e para
#  - o IMC roda desacoplado (setsid nohup): continua aberto depois que o make
#    e a sessao do WSL terminam; saida em logs/cov/<CFG>/imc_gui.log
#  - imprime onde olhar no IMC e as metricas da base (cov_check.py)
cd "$(dirname "$0")" || exit 1
CFG=${1:-union}
MERGE=${2:-0}
VALID="union T2_PP0 T2_PP1 T4_PP0 T4_PP1 T8_PP0 T8_PP1"
PY=python3

# 1. CFG valido
if ! [[ " $VALID " == *" $CFG "* ]]; then
    echo "cov: CFG=$CFG invalido. Use um de: $VALID"
    exit 1
fi

# 2. merge pedido explicitamente
if [ "$MERGE" = "1" ]; then
    if [ "$CFG" != "union" ] && [ ! -d "cov_work/$CFG" ]; then
        echo "cov: MERGE=1 sem cov_work/$CFG (nada a juntar)"
    else
        echo "cov: refazendo o merge de $CFG (make cov_report)"
        make --no-print-directory cov_report CFG="$CFG" > /dev/null 2>&1 \
            || echo "cov: o merge de $CFG falhou (veja logs/cov/$CFG/imc.log)"
    fi
fi

# 3. base existe?
db=cov_merged/$CFG
if ! ls "$db"/*.ucm > /dev/null 2>&1; then
    echo "cov: nao existe a base $db"
    if [ "$CFG" = "union" ]; then
        echo "     gere com: make -C sim full   (ou make -C sim regress_all)"
    else
        t=${CFG#T}; t=${t%%_*}; p=${CFG##*_PP}
        echo "     gere com: make -C sim regress T=$t PP=$p"
        [ -d "cov_work/$CFG" ] && echo "     ha resultados em cov_work/$CFG: make -C sim cov CFG=$CFG MERGE=1 refaz so o merge"
    fi
    if ls -d cov_merged/* > /dev/null 2>&1; then
        echo "     bases disponiveis:"
        for d in cov_merged/*; do echo "       $(basename "$d")  ($(date -r "$d" '+%d/%m/%Y %H:%M'))"; done
    else
        echo "     nenhuma base em cov_merged/"
    fi
    exit 1
fi

# 4. interface grafica (WSLg)
if [ -z "$DISPLAY" ] && [ -z "$WAYLAND_DISPLAY" ]; then
    echo "cov: sem DISPLAY/WAYLAND_DISPLAY: nao ha interface grafica nesta sessao (WSLg)"
    echo "     os relatorios em texto estao em logs/cov/$CFG/ (make -C sim cov_report CFG=$CFG)"
    exit 1
fi

# 5. abre o IMC desacoplado do terminal
mkdir -p "logs/cov/$CFG"
log=logs/cov/$CFG/imc_gui.log
# prefixo ./ obrigatorio: sem ele o IMC procura dentro de cov_work/ (imc_merge.tcl)
setsid nohup imc -nocopyright -load "./$db" > "$log" 2>&1 < /dev/null &
pid=$!
# Sucesso: "*I,RUNLD" (base carregada) com o processo vivo 2 s depois (a interface
# nao imprime mais nada no log). Falha: *E/*F no log ou processo encerrado.
ok=0
for _ in $(seq 1 40); do
    sleep 0.5
    if grep -qE '\*[EF],' "$log"; then ok=2; break; fi
    kill -0 "$pid" 2> /dev/null || { ok=3; break; }
    if grep -q '\*I,RUNLD' "$log"; then
        sleep 2
        if kill -0 "$pid" 2> /dev/null && ! grep -qE '\*[EF],' "$log"; then ok=1; else ok=2; fi
        break
    fi
done
if [ $ok -eq 2 ] || [ $ok -eq 3 ]; then
    echo "cov: o IMC nao abriu a base $db:"
    sed 's/^/     /' "$log"
    exit 1
fi
[ $ok -eq 0 ] && echo "cov: o IMC ainda esta carregando a base (20 s sem '*I,RUNLD'; acompanhe $log)"

# 6. guia
echo "cov: IMC aberto com $db (PID $pid; log em $log)"
echo "     cobertura funcional: uvm_test_top.env.coverage (cg_dims, cg_data, cg_mode, cg_addr, cg_outcome, cg_seq, cg_bus)"
echo "     cobertura de codigo: top_tb.u_dut (bloco, expressao, FSM, toggle)"
echo "     relatorios em texto: logs/cov/$CFG/ (func_summary.txt, code_summary.txt, code_uncovered.txt, html/index.html)"
echo "     lacunas aceitas:     sim/cov_accepted.txt (plano, secao 12.9)"
if [ -f "logs/cov/$CFG/func_summary.txt" ]; then
    echo ""
    if [ "$CFG" = "union" ]; then
        $PY cov_check.py --code "logs/cov/$CFG"
        $PY cov_check.py --func "logs/cov/$CFG"
    else
        $PY cov_check.py --func "logs/cov/$CFG"
    fi
fi
exit 0
