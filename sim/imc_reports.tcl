# Relatorios de uma base ja carregada (source de imc_merge.tcl e imc_union.tcl).
# Usa $out (diretorio de saida). Todos os numeros de codigo sao acumulados
# (-cumulative on) a partir de top_tb.u_dut, que e o que as metas de D6 medem.
#
#   func_summary.txt    covergroups: cobertos/total por grupo (meta: 100 %)
#   func_uncovered.txt  bins nao cobertos
#   code_summary.txt    bloco, expressao, estados e transicoes de FSM e toggle
#                       acumulados no DUT (metas de D6; usado pelo cov_check.py)
#   code_by_inst.txt    o mesmo por instancia (local e acumulado)
#   code_uncovered.txt  itens de codigo nao cobertos, por instancia (analise do WP7)
#   html/               relatorio navegavel (report_metrics), o mesmo que o IMC mostra
#
# Os relatorios em texto usam o comando "report" (o IMC avisa *W,REPDEP: legado);
# o report_metrics so gera HTML/JSON, e o texto e o que o cov_check.py le.
report -summary -metrics covergroup -cumulative on -local off -grading covered -out $out/func_summary.txt
report -detail -metrics covergroup -uncovered -out $out/func_uncovered.txt
report -summary -metrics block:expression:state:transition:toggle -cumulative on -local off -grading covered -inst top_tb.u_dut -out $out/code_summary.txt
report -summary -metrics block:expression:state:transition:toggle -cumulative on -grading covered -inst top_tb.u_dut... -out $out/code_by_inst.txt
report -detail -metrics block:expression:state:transition -uncovered -inst top_tb.u_dut... -out $out/code_uncovered.txt
report_metrics -summary -out $out/html -overwrite
