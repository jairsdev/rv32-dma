#!/bin/bash
# Autotestes do ambiente UVM (plano de verificacao, secao 13.3; WP8, D12).
# Chamado por make envcheck (depois de fw e fwcheck). Para cada linha do
# envcheck.list: compila a biblioteca do define (work/envcheck_<define>, uma vez
# por define), roda o teste com o firmware pedido e confere o veredito e as
# mensagens esperadas.
# Saida: logs/envcheck/envcheck.log  (checagem;define/firmware;esperado;obtido;OK|NOK)
#        logs/envcheck/<nome>.log    (log de cada caso)
cd "$(dirname "$0")" || exit 1
out=logs/envcheck
mkdir -p "$out"
el=$out/envcheck.log
echo "Autotestes do ambiente UVM (make envcheck)  $(date)" > "$el"
echo "checagem;define/firmware;esperado;obtido;resultado" >> "$el"

declare -A built
nok=0; nall=0
while IFS=';' read -r name def fw test plus msgs verdict; do
    # biblioteca propria por define, inclusive sem define (envcheck_0): reaproveitar
    # work/T4_PP1 sobrescrevia o logs/compile_T4_PP1.log da regressao
    lib=envcheck_$def
    if [ -z "${built[$lib]}" ]; then
        echo "envcheck: compilando $lib (ENV_CHECK=$def)"
        make --no-print-directory compile NODEPS=1 T=4 PP=1 ENV_CHECK="$def" LIBNAME="$lib" \
             > "$out/compile_$lib.out" 2>&1 || { echo "envcheck: compilacao de $lib falhou"; exit 1; }
        built[$lib]=1
    fi
    fwhex=../build/fw/firmware.hex
    [ -n "$fw" ] && fwhex=../build/fwcheck/$fw.hex
    lf=$out/$name.log
    make --no-print-directory run TEST="$test" SEED=1 T=4 PP=1 LIBNAME="$lib" VERB=UVM_LOW \
         PLUSARGS="$plus" FW_HEX="$fwhex" LOGFILE="$lf" > /dev/null 2>&1 < /dev/null
    got=$(grep -h "==== TEST" "$lf" | head -1 | awk '{print $3}')
    [ -z "$got" ] && got="SEM_VEREDITO"
    rtl=$(grep -c "==== RTL CHECK FAIL" "$lf")
    final=$got; [ "$rtl" -ne 0 ] && final=FAIL
    res=OK; miss=""
    [ "$final" != "$verdict" ] && res=NOK
    IFS='+' read -ra want <<< "$msgs"
    for m in "${want[@]}"; do
        [ -z "$m" ] && continue
        if [ "${m:0:1}" = "!" ]; then           # !MSG: a mensagem nao pode aparecer
            grep -qE "^UVM_(ERROR|FATAL) .*\[${m:1}\]" "$lf" && { res=NOK; miss="$miss $m"; }
        elif [ "$m" = "RTL CHECK FAIL" ]; then
            [ "$rtl" -eq 0 ] && { res=NOK; miss="$miss $m"; }
        elif ! grep -qE "^UVM_(ERROR|FATAL) .*\[$m\]" "$lf"; then
            res=NOK; miss="$miss $m"
        fi
    done
    seen=$(grep -ohE "^UVM_(ERROR|FATAL) [^[]*\[[A-Z_]+\]" "$lf" | grep -oE "\[[A-Z_]+\]" | sort | uniq -c | awk '{printf "%s%s ", $2, $1}')
    [ "$rtl" -ne 0 ] && seen="$seen[RTL CHECK FAIL]"
    desc="${def}/${fw:-firmware.hex}"
    echo "$name;$desc;$verdict ${msgs//+/ };$final ${seen:-sem mensagens};$res${miss:+ (faltou:$miss)}" >> "$el"
    echo "envcheck $name: $res (esperado $verdict ${msgs//+/ }; obtido $final ${seen})"
    nall=$((nall+1)); [ "$res" = "NOK" ] && nok=$((nok+1))
done < <(tr -d '\r' < envcheck.list | grep -v '^\s*#' | grep -v '^\s*$')

echo "" >> "$el"
echo "Resumo: $((nall-nok)) OK, $nok NOK de $nall checagens" | tee -a "$el"
[ "$nok" -eq 0 ]
