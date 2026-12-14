# Uniao das 6 configuracoes (T = 2, 4, 8 x PP = 0, 1) numa base so (plano 12.4, D6).
# Cada configuracao e uma especializacao diferente do DUT (parametros ARRAY_SIZE
# e PINGPONG); -initial_model union_all junta os modelos de todas antes de somar
# os acertos, entao nada de uma configuracao se perde na uniao.
# Chamado por make cov_report CFG=union (depois do make regress_all).
# Saida: cov_merged/union e logs/cov/union/
set cfg union
set out logs/cov/union
file mkdir $out
set runs {}
foreach c {T2_PP0 T2_PP1 T4_PP0 T4_PP1 T8_PP0 T8_PP1} {
    if {[file isdirectory cov_merged/$c]} { lappend runs ./cov_merged/$c }
}
# Prefixo ./ obrigatorio: sem ele o IMC procura em cov_work/<caminho> (*E,OPTDFL,
# *E,DRNTFND). Caminho absoluto nao serve: o do projeto tem espaco e o load o rejeita.
set dst ./cov_merged/union
# eval: o Tcl do IMC nao tem {*} (*E,TCLERR); os caminhos ./cov_merged/... nao tem espaco
eval merge $runs -initial_model union_all -out $dst -overwrite
load $dst
source imc_reports.tcl
exit
