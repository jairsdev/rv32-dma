# Junta a cobertura de todos os runs de uma configuracao e escreve os relatorios
# (plano de verificacao, secoes 12 e 14). Chamado por make cov_report CFG=<T?_PP?>:
#   CFG=T4_PP1 imc -nocopyright -exec imc_merge.tcl
# Entrada: cov_work/<CFG>/<teste>_<seed>[_stall] (um por run da regressao)
# Saida:   cov_merged/<CFG> (base do IMC) e logs/cov/<CFG>/ (relatorios)
set cfg $::env(CFG)
set out logs/cov/$cfg
file mkdir $out
# Prefixo ./ obrigatorio: sem ele o IMC procura em cov_work/<caminho> (*E,OPTDFL,
# *E,DRNTFND). Caminho absoluto nao serve: o do projeto tem espaco e o load o rejeita.
file mkdir cov_merged
set dst ./cov_merged/$cfg
merge cov_work/$cfg/* -out $dst -overwrite
load $dst
source imc_reports.tcl
exit
