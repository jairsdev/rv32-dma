#!/bin/bash
# Fluxo completo da verificacao UVM, de ponta a ponta (plano de verificacao, secao 14.5).
# Chamado por: make -C sim full [NEW_SEEDS=5] [OPEN_IMC=1]
#
#  1. clean                      bibliotecas, bases de cobertura e logs nao versionados
#  2. fw golden fwcheck          firmware, vetores do golden.py e firmwares de autoteste
#  3. envlint                    regras do SD242 secao 6 no codigo do ambiente
#  4. regress_all                6 configuracoes em paralelo (regress.list + seeds novas)
#  5. uniao no IMC               cov_merged/union e logs/cov/union/ (feita no regress_all)
#  6. cov_check                  metas de D6 na uniao e 100 % funcional por configuracao
#  7. envcheck                   autotestes do ambiente (logs/envcheck/envcheck.log)
#  8. inject_bug                 teste negativo da demonstracao
#  9. TBs do sistema na raiz     make tb_top / tb_fw SIM=xcelium (nao regressao do RTL)
# 10. resumo                     logs/full.log e terminal: "FLUXO COMPLETO: PASS" so com
#                                todos os portoes (plano, secao 8) aprovados
# 11. OPEN_IMC=1                 abre o IMC com a uniao
#
# Para no primeiro passo que falhar, com a mensagem do passo.
cd "$(dirname "$0")" || exit 1
NEW_SEEDS=${1:-5}
OPEN_IMC=${2:-0}
FL=logs/full.log
T0=$(date +%s)

step_log=()
log() { echo "$*" | tee -a "$FL"; }

run_step() {           # run_step <n> <descricao> <comando...>
    local n=$1 desc=$2; shift 2
    local t=$(date +%s)
    echo "---- passo $n: $desc  ($(date '+%H:%M:%S'))"
    "$@"
    local rc=$?
    local dt=$(( $(date +%s) - t ))
    local st=PASS; [ $rc -ne 0 ] && st=FAIL
    step_log+=("passo $n  $(printf '%-28s' "$desc") $(printf '%5d' $dt) s  $st")
    if [ $rc -ne 0 ]; then
        summary FAIL "passo $n ($desc) falhou com codigo $rc"
        exit 1
    fi
}

summary() {            # summary <PASS|FAIL> [motivo]
    {
    echo ""
    echo "================ resumo do fluxo completo  $(date)"
    printf '%s\n' "${step_log[@]}"
    echo "duracao total: $(( $(date +%s) - T0 )) s"
    if [ -f logs/regress.log ]; then
        echo ""
        echo "Regressao por configuracao:"
        for c in T2_PP0 T2_PP1 T4_PP0 T4_PP1 T8_PP0 T8_PP1; do
            grep -h "^Resumo $c" logs/$c/regress.log 2>/dev/null || echo "  $c: sem resultado"
            grep -h "^Cobertura funcional" logs/$c/regress.log 2>/dev/null | sed 's/^/  /'
        done
        echo "seeds novas: $(cat logs/new_seeds.txt 2>/dev/null)"
        echo "ocorrencias de RTL CHECK FAIL: $(cat logs/T*_PP*/*.log 2>/dev/null | grep -c '==== RTL CHECK FAIL')"
        echo "mensagens AXI_PROTO:           $(cat logs/T*_PP*/*.log 2>/dev/null | grep -c '^UVM_ERROR .*\[AXI_PROTO\]')"
        echo ""
        grep -h "^Resumo global" logs/regress.log
    fi
    if [ -f logs/cov/union/code_summary.txt ]; then
        echo ""
        python3 cov_check.py --code logs/cov/union
        python3 cov_check.py --func logs/cov/union
    fi
    [ -f logs/envcheck/envcheck.log ] && { echo ""; echo "envcheck: $(tail -1 logs/envcheck/envcheck.log)"; }
    [ -f logs/full_inject_bug.out ] && echo "inject_bug: $(tail -1 logs/full_inject_bug.out)"
    [ -f logs/full_rtl_tbs.log ] && echo "TBs do sistema: $(grep -c 'TB_TOP.*PASS' logs/full_rtl_tbs.log)/6 TB_TOP PASS, $(grep -c 'TB_FW.*PASS' logs/full_rtl_tbs.log)/12 TB_FW PASS, $(grep -c 'FALHA\|\*[EF],' logs/full_rtl_tbs.log) falhas"
    echo ""
    echo "FLUXO COMPLETO: $1${2:+  ($2)}"
    } | tee -a "$FL"
}

rtl_tbs() {
    { make -C .. tb_top SIM=xcelium; make -C .. tb_fw SIM=xcelium; } > logs/full_rtl_tbs.log 2>&1
    local np_top=$(grep -c 'TB_TOP.*PASS' logs/full_rtl_tbs.log)
    local np_fw=$(grep -c 'TB_FW.*PASS' logs/full_rtl_tbs.log)
    local nf=$(grep -c 'FALHA\|\*[EF],' logs/full_rtl_tbs.log)
    echo "TB_TOP: $np_top/6 PASS  TB_FW: $np_fw/12 PASS  falhas: $nf"
    [ "$np_top" -eq 6 ] && [ "$np_fw" -eq 12 ] && [ "$nf" -eq 0 ]
}

gate_cov() {
    local ok=0
    for c in T2_PP0 T2_PP1 T4_PP0 T4_PP1 T8_PP0 T8_PP1; do
        python3 cov_check.py --func logs/cov/$c || ok=1
    done
    python3 cov_check.py --code logs/cov/union || ok=1
    return $ok
}

compile_warnings() {
    echo ""
    echo "Avisos de compilacao (*W) por biblioteca:"
    for f in logs/compile_*.log; do
        echo "  $f:"; grep -hoE "\*W,[A-Z0-9]+" "$f" | sort | uniq -c | sed 's/^/    /'
    done
}

mkdir -p logs
make --no-print-directory clean > /dev/null 2>&1
mkdir -p logs
echo "Fluxo completo da verificacao UVM  $(date)  NEW_SEEDS=$NEW_SEEDS" > "$FL"
step_log+=("passo 1  clean                         0 s  PASS")
run_step 2 "fw golden fwcheck"       make --no-print-directory fw golden fwcheck
run_step 3 "envlint"                 make --no-print-directory envlint
run_step 4 "regress_all"             make --no-print-directory regress_all NEW_SEEDS="$NEW_SEEDS"
run_step 5 "uniao no IMC"            test -f logs/cov/union/code_summary.txt
run_step 6 "metas de cobertura"      gate_cov
run_step 7 "envcheck"                make --no-print-directory envcheck
run_step 8 "inject_bug"              bash -c "make --no-print-directory inject_bug | tee logs/full_inject_bug.out; exit \${PIPESTATUS[0]}"
run_step 9 "TBs do sistema (raiz)"   rtl_tbs
compile_warnings >> "$FL"
summary PASS
if [ "$OPEN_IMC" = "1" ]; then
    make --no-print-directory cov CFG=union
fi
