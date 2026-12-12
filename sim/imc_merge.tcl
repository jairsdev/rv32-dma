# Junta a cobertura de todos os runs da regressao e escreve os relatorios
merge cov_work/scope/* -out all -overwrite
load cov_work/scope/all
report -summary -out logs/imc_report.txt
report -detail -metrics covergroup -all -out logs/imc_covergroups.txt
report -detail -metrics covergroup -out logs/imc_uncovered.txt
exit
