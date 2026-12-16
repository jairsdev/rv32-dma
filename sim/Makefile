# Ambiente UVM do sistema completo (docs/uvm/plano_verificacao_uvm.md, secao 14)
# Roda no WSL cademics-novo (Xcelium/IMC 24.09). De dentro de sim/ ou com make -C sim:
#
#   make compile [T=4 PP=1 BUG=1 ENV_CHECK=1|X|ASSERT|AXI|ORDER]
#   make run TEST=mm_smoke_test SEED=1 [T= PP=] [COV=1] [NUM_JOBS=50] [PLUSARGS="+STALL"]
#   make wave TEST=mm_smoke_test [SEED=1]   (make shm: so grava waves.shm)
#   make regress [T=4 PP=1] [NEW_SEEDS=5]   uma configuracao: regress.list + seeds novas
#   make regress_all [NEW_SEEDS=5]          as 6 configuracoes em paralelo + uniao + metas
#   make cov_report CFG=<T4_PP1|...|union>  relatorios de cobertura (sem interface)
#   make cov [CFG=<union|T4_PP1|...>] [MERGE=1]  abre o IMC (funcional e codigo); padrao union
#   make envcheck                           autotestes do ambiente (envcheck.list)
#   make envlint                            regras do SD242 secao 6 no codigo do ambiente
#   make inject_bug                         INJECT_BUG: o mm_smoke_test tem de falhar
#   make full [NEW_SEEDS=5] [OPEN_IMC=1]    fluxo completo ate os resultados de cobertura
#   make clean
#
# Cada configuracao (CFG = T<T>_PP<PP>) tem biblioteca, logs e cobertura proprios:
#   work/<CFG>/  logs/<CFG>/  cov_work/<CFG>/<teste>_<seed>[_stall]/  cov_merged/<CFG>/
SHELL := /bin/bash

TEST      ?= mm_smoke_test
SEED      ?= 1
T         ?= 4
PP        ?= 1
BUG       ?= 0
ENV_CHECK ?= 0
COV       ?= 0
NUM_JOBS  ?=
VERB      ?= UVM_MEDIUM
PLUSARGS  ?=
NEW_SEEDS ?= 5
OPEN_IMC  ?= 0
MERGE     ?= 0

CFG_RUN  := T$(T)_PP$(PP)
CFG      ?= $(CFG_RUN)
CFGS     := T2_PP0 T2_PP1 T4_PP0 T4_PP1 T8_PP0 T8_PP1
LIBNAME  ?= $(CFG_RUN)
LIB      := work/$(LIBNAME)
LOGS     := logs
LOGDIR   := $(LOGS)/$(CFG_RUN)
# runs com +STALL ganham _stall no nome do log e do teste de cobertura
TAG      := $(if $(findstring +STALL,$(PLUSARGS)),_stall,)
LOGFILE  ?= $(LOGDIR)/$(TEST)_$(SEED)$(TAG).log

FW_HEX   := ../build/fw/firmware.hex
GOLDEN   := ../build/vec/golden
PYTHON   ?= python3
UVM_OPTS := -uvm -uvmhome CDNS-1.2

# Limite global de tempo simulado por configuracao (+GLOBAL_TIMEOUT_NS, plano 7.2):
# so pega travamento; cada job ja tem o proprio limite (cfg.job_timeout)
GT_2 := 500000000
GT_4 := 250000000
GT_8 := 125000000
GLOBAL_TIMEOUT_NS ?= $(GT_$(T))

# MM_STALL: axi_rand_stall no M1 e na S0 dentro do top.v, ligado por +STALL (D4)
DEFS := -define DMA_ASSERT -define MM_STALL -define T=$(T) -define PP=$(PP)
ifeq ($(BUG),1)
  DEFS += -define INJECT_BUG
endif
ifeq ($(ENV_CHECK),1)
  DEFS += -define MM_ENV_CHECK
else ifneq ($(ENV_CHECK),0)
  DEFS += -define MM_ENV_CHECK_$(ENV_CHECK)
endif

# Cobertura funcional (covergroups) e de codigo do DUT (cov_code.ccf, D6)
COMP_OPTS := -q -sv $(UVM_OPTS) -f verif.f $(DEFS) -top top_tb \
             -timescale 1ns/1ps -access +r -coverage all -covfile cov_code.ccf -covoverwrite \
             -nowarn CUVIHR -xmlibdirname $(LIB)

RUN_OPTS := -R -q -xmlibdirname $(LIB) +UVM_TESTNAME=$(TEST) -svseed $(SEED) +SEED=$(SEED) \
            +FW_HEX=$(FW_HEX) +UVM_VERBOSITY=$(VERB) +GLOBAL_TIMEOUT_NS=$(GLOBAL_TIMEOUT_NS)
ifneq ($(NUM_JOBS),)
  RUN_OPTS += +NUM_JOBS=$(NUM_JOBS)
endif
RUN_OPTS += $(PLUSARGS)
ifeq ($(COV),1)
  RUN_OPTS += +COV -covoverwrite -covworkdir cov_work -covscope $(CFG_RUN) -covtest $(TEST)_$(SEED)$(TAG)
else
  RUN_OPTS += -covoverwrite -covworkdir cov_work -covscope scratch_$(LIBNAME) -covtest $(TEST)_$(SEED)$(TAG)
endif

# LIM-01 (D11): $error das assercoes do RTL (H1-H6 do dma_assert, dma_c_fifo,
# sram_controller_onchip, cpu_axi_adapter) aparecem como "xmsim: *E,ERRSEV" (E1);
# os axi_checker imprimem "AXI_CHECKER(<porta>) VIOLACAO". Qualquer ocorrencia
# forca FAIL na regressao, mesmo com o UVM em PASS.
RTL_PAT := xmsim: \*[EF],|AXI_CHECKER\(

.PHONY: all compile run shm wave regress regress_all cov cov_report envcheck envlint \
        inject_bug full clean fw golden fwcheck

all: compile run

fw:
	$(MAKE) -C .. fw

# Vetores do model/golden.py para o mm_golden_test (um diretorio por linha do golden.list)
golden:
	@tr -d '\r' < golden.list | grep -v '^\s*#' | grep -v '^\s*$$' | while read d m k n args; do \
	  $(PYTHON) ../model/golden.py $$args --out-dir $(GOLDEN)/$$d > /dev/null || exit 1; \
	done
	@echo "vetores do golden.py em $(GOLDEN)"

# Firmwares com defeito para os autotestes do ambiente (plano 13.3)
fwcheck:
	$(PYTHON) fwcheck.py ../build/fwcheck

# NODEPS=1: sem fw/golden (o regress_all gera uma vez antes das 6 compilacoes paralelas)
compile: $(if $(NODEPS),,fw golden)
	@mkdir -p $(LIB) $(LOGDIR)
	xrun -elaborate $(COMP_OPTS) -l $(LOGS)/compile_$(LIBNAME).log

run:
	@mkdir -p $(dir $(LOGFILE))
	-xrun $(RUN_OPTS) -l $(LOGFILE)
	@n=$$(grep -cE '$(RTL_PAT)' $(LOGFILE)); \
	 if [ "$$n" -ne 0 ]; then echo "==== RTL CHECK FAIL ==== $(TEST) seed=$(SEED) ocorrencias=$$n" | tee -a $(LOGFILE); fi; \
	 grep -h "==== TEST" $(LOGFILE) || echo "==== TEST FAIL ====  $(TEST)  seed=$(SEED)  (sem veredito no log)"

# Mesmo run, gravando as formas de onda em waves.shm (sem abrir a interface)
shm:
	@mkdir -p $(LOGDIR)
	rm -rf waves.shm
	-xrun $(RUN_OPTS) +SHM -l $(LOGDIR)/$(TEST)_$(SEED)_wave.log
	@grep -h "==== TEST" $(LOGDIR)/$(TEST)_$(SEED)_wave.log || true

# shm + SimVision com os sinais da demonstracao (waves.tcl)
wave: shm
	simvision waves.shm -input waves.tcl &

# ---------------------------------------------------------------- regressao
# Uma configuracao: regress.list inteiro + NEW_SEEDS seeds novas do mm_rand_test
# (D10), com cobertura; depois o merge no IMC e as metas funcionais.
# Saida: logs/<CFG>/regress.log (teste;seed;plusargs;veredito;UVM_ERROR;UVM_FATAL;RTL_CHECK;jobs)
# NEW_SEED_LIST: seeds ja sorteadas (o regress_all passa as mesmas para as 6 configuracoes)
regress: compile
	@rm -rf cov_work/$(CFG_RUN) cov_merged/$(CFG_RUN)
	@mkdir -p $(LOGDIR)
	@seeds="$(NEW_SEED_LIST)"; \
	 if [ -z "$$seeds" ] && [ "$(NEW_SEEDS)" -gt 0 ]; then \
	   seeds=$$(od -An -N$$((4*$(NEW_SEEDS))) -tu4 /dev/urandom | tr -s ' ' '\n' | grep -v '^$$' | awk '{print $$1 % 2147483647 + 1}' | tr '\n' ' '); fi; \
	 rl=$(LOGDIR)/regress.log; \
	 echo "Regressao UVM  $(CFG_RUN)  $$(date)" > $$rl; \
	 echo "seeds novas (NEW_SEEDS=$(NEW_SEEDS)): $${seeds:-nenhuma}" >> $$rl; \
	 echo "teste;seed;plusargs;veredito;UVM_ERROR;UVM_FATAL;RTL_CHECK;jobs" >> $$rl; \
	 { tr -d '\r' < regress.list | grep -v '^\s*#' | grep -v '^\s*$$'; \
	   for s in $$seeds; do echo "mm_rand_test;$$s;30"; done; } > $(LOGDIR)/regress.runs; \
	 while IFS=';' read t s n p; do \
	   tag=""; case "$$p" in *+STALL*) tag="_stall";; esac; \
	   lf=$(LOGDIR)/$${t}_$${s}$${tag}.log; \
	   $(MAKE) --no-print-directory run TEST=$$t SEED=$$s COV=1 NUM_JOBS="$$n" PLUSARGS="$$p" \
	     T=$(T) PP=$(PP) LIBNAME=$(LIBNAME) VERB=UVM_LOW > /dev/null 2>&1 < /dev/null; \
	   v=$$(grep -h "==== TEST" $$lf | head -1); \
	   [ -z "$$v" ] && v="==== TEST FAIL ==== $$t seed=$$s (sem veredito)"; \
	   rc=$$(grep -h "==== RTL CHECK FAIL" $$lf | sed -n 's/.*ocorrencias=\([0-9]*\).*/\1/p'); rc=$${rc:-0}; \
	   ver=$$(echo $$v | awk '{print $$3}'); [ "$$rc" != "0" ] && ver=FAIL; \
	   echo "$(CFG_RUN) $$v $$p $$( [ "$$rc" != "0" ] && echo "RTL_CHECK=$$rc")"; \
	   echo "$$t;$$s;$$p;$$ver;$$(echo $$v | sed -n 's/.*UVM_ERROR=\([0-9]*\).*/\1/p');$$(echo $$v | sed -n 's/.*UVM_FATAL=\([0-9]*\).*/\1/p');$$rc;$$(echo $$v | sed -n 's/.*jobs=\([0-9]*\).*/\1/p')" >> $$rl; \
	 done < $(LOGDIR)/regress.runs
	@$(MAKE) --no-print-directory cov_report CFG=$(CFG_RUN) > /dev/null 2>&1 || true
	@rl=$(LOGDIR)/regress.log; \
	 echo "" >> $$rl; \
	 $(PYTHON) cov_check.py --func $(LOGS)/cov/$(CFG_RUN) >> $$rl; \
	 echo "Bins descobertos ($(LOGS)/cov/$(CFG_RUN)/func_uncovered.txt):" >> $$rl; \
	 grep -E "^(cg_|\|)" $(LOGS)/cov/$(CFG_RUN)/func_uncovered.txt 2>/dev/null | head -60 >> $$rl || true; \
	 $(PYTHON) cov_check.py --code $(LOGS)/cov/$(CFG_RUN) | sed 's/META ATINGIDA/(meta vale na uniao)/; s/META NAO ATINGIDA/(meta vale na uniao)/' >> $$rl; \
	 np=$$(grep -c ';PASS;' $$rl); nf=$$(grep -c ';FAIL;' $$rl); \
	 echo "" >> $$rl; echo "Resumo $(CFG_RUN): $$np PASS, $$nf FAIL" | tee -a $$rl; \
	 [ "$$nf" -eq 0 ]

# As 6 configuracoes em paralelo (D3), com as mesmas seeds novas; depois a uniao
# no IMC e as metas de codigo (cov_check.py). Saida: logs/regress.log
regress_all: fw golden
	@mkdir -p $(LOGS)
	@seeds=""; if [ "$(NEW_SEEDS)" -gt 0 ]; then \
	   seeds=$$(od -An -N$$((4*$(NEW_SEEDS))) -tu4 /dev/urandom | tr -s ' ' '\n' | grep -v '^$$' | awk '{print $$1 % 2147483647 + 1}' | tr '\n' ' '); fi; \
	 echo "$$seeds" > $(LOGS)/new_seeds.txt; \
	 echo "regress_all: 6 configuracoes em paralelo, seeds novas: $${seeds:-nenhuma}"; \
	 $(MAKE) --no-print-directory -j6 $(addprefix regcfg_,$(CFGS)) NEW_SEED_LIST="$$seeds" || true
	@$(MAKE) --no-print-directory cov_report CFG=union > /dev/null 2>&1 || true
	@rl=$(LOGS)/regress.log; \
	 echo "Regressao UVM nas 6 configuracoes  $$(date)" > $$rl; \
	 echo "seeds novas: $$(cat $(LOGS)/new_seeds.txt)" >> $$rl; \
	 for c in $(CFGS); do echo "" >> $$rl; echo "================ $$c" >> $$rl; cat $(LOGS)/$$c/regress.log >> $$rl 2>/dev/null || echo "sem $(LOGS)/$$c/regress.log" >> $$rl; done; \
	 echo "" >> $$rl; echo "================ uniao das 6 configuracoes" >> $$rl; \
	 $(PYTHON) cov_check.py --code $(LOGS)/cov/union | tee -a $$rl; codeok=$${PIPESTATUS[0]}; \
	 $(PYTHON) cov_check.py --func $(LOGS)/cov/union >> $$rl || true; \
	 np=$$(grep -c ';PASS;' $$rl); nf=$$(grep -c ';FAIL;' $$rl); nr=$$(grep -h ';FAIL;' $$rl | awk -F';' '$$7 != 0' | wc -l); \
	 funcok=$$(grep -cE "Cobertura funcional \(logs/cov/T.*(META ATINGIDA|LACUNAS ACEITAS)" $$rl); \
	 echo "" >> $$rl; \
	 echo "Resumo global: $$np PASS, $$nf FAIL ($$nr com RTL CHECK FAIL); funcional atingida ou com lacunas aceitas em $$funcok de 6 configuracoes; metas de codigo: $$( [ $$codeok -eq 0 ] && echo ATINGIDAS || echo NAO ATINGIDAS)" | tee -a $$rl; \
	 [ "$$nf" -eq 0 ] && [ "$$funcok" -eq 6 ] && [ "$$codeok" -eq 0 ]

regcfg_%:
	@$(MAKE) --no-print-directory regress NODEPS=1 \
	  T=$(patsubst T%,%,$(word 1,$(subst _, ,$*))) PP=$(patsubst PP%,%,$(word 2,$(subst _, ,$*))) \
	  NEW_SEED_LIST="$(NEW_SEED_LIST)" > $(LOGS)/regress_$*.out 2>&1; \
	 rc=$$?; tail -1 $(LOGS)/regress_$*.out; exit $$rc

# ---------------------------------------------------------------- cobertura
# Relatorios (imc_merge.tcl / imc_union.tcl + imc_reports.tcl) em logs/cov/<CFG>/
cov_report:
	@mkdir -p $(LOGS)/cov/$(CFG)
ifeq ($(CFG),union)
	imc -nocopyright -exec imc_union.tcl -logfile $(LOGS)/cov/union/imc.log > /dev/null
else
	CFG=$(CFG) imc -nocopyright -exec imc_merge.tcl -logfile $(LOGS)/cov/$(CFG)/imc.log > /dev/null
endif
	@echo "relatorios de cobertura em $(LOGS)/cov/$(CFG)/ (base do IMC: cov_merged/$(CFG))"

# Abre o IMC (interface grafica) com a base da uniao (padrao) ou de uma configuracao
# (cov_view.sh). MERGE=1 refaz o merge antes. Base inexistente: avisa qual comando
# a gera e para. Funcional: uvm_test_top.env.coverage; codigo: top_tb.u_dut.
# Log da interface: logs/cov/<CFG>/imc_gui.log
cov: CFG_VIEW = $(if $(filter command line environment,$(origin CFG)),$(CFG),union)
cov:
	@bash cov_view.sh "$(CFG_VIEW)" "$(MERGE)"

# ---------------------------------------------------------------- autotestes
# Autotestes do ambiente (WP8, D12): defeitos colocados so no ambiente ou no
# firmware (envcheck.list), cada um tem de ser acusado pela checagem certa.
# Saida: logs/envcheck/envcheck.log e os logs de cada caso (versionados)
envcheck: fw fwcheck
	@bash envcheck.sh

# SD242 secao 6: sem caminho para dentro do DUT fora do top_tb/mm_if, sem
# force no ambiente, sem endereco 0x4xxx_xxxx nas constraints (CEN-05, D2)
envlint:
	@ok=1; \
	 if grep -rn "u_dut" ../verif/agents ../verif/env ../verif/tests; then echo "envlint: caminho para dentro do DUT fora do top_tb/mm_if"; ok=0; fi; \
	 if grep -rnE "^[^/]*\bforce\b" ../verif; then echo "envlint: force no ambiente"; ok=0; fi; \
	 if grep -nE "32'h4[0-9a-fA-F_]{3,}" ../verif/agents/mm_agent/mm_job_item.sv; then echo "envlint: endereco 0x4xxx_xxxx no item"; ok=0; fi; \
	 if [ $$ok -eq 1 ]; then echo "envlint: OK (sem u_dut fora do top_tb/mm_if, sem force, sem 0x4xxx_xxxx no item)"; else exit 1; fi

# Teste negativo da demonstracao: com INJECT_BUG o mm_smoke_test tem de dar
# TEST FAIL com 4 SB_C (T=4, PP=1, biblioteca propria)
inject_bug:
	@$(MAKE) --no-print-directory compile NODEPS=1 BUG=1 T=4 PP=1 LIBNAME=inject_bug > /dev/null
	@$(MAKE) --no-print-directory run TEST=mm_smoke_test SEED=1 T=4 PP=1 LIBNAME=inject_bug \
	   LOGFILE=$(LOGS)/inject_bug_mm_smoke_test_1.log > /dev/null 2>&1 || true
	@l=$(LOGS)/inject_bug_mm_smoke_test_1.log; nc=$$(grep -c "^UVM_ERROR .*\[SB_C\]" $$l); \
	 if grep -q "==== TEST FAIL" $$l && [ "$$nc" -eq 4 ]; then \
	   echo "inject_bug: OK (TEST FAIL com $$nc SB_C em $$l)"; \
	 else echo "inject_bug: NOK (esperado TEST FAIL com 4 SB_C; obtido $$(grep -h '==== TEST' $$l | head -1), $$nc SB_C)"; exit 1; fi

# ---------------------------------------------------------------- fluxo completo
# clean, fw/golden/fwcheck, envlint, regress_all (6 configuracoes + uniao + metas),
# envcheck, inject_bug e os TBs do sistema na raiz; resumo em logs/full.log.
# OPEN_IMC=1 abre o IMC com a uniao no fim.
full:
	@bash full.sh "$(NEW_SEEDS)" "$(OPEN_IMC)"

# Mantem os logs versionados usados na apresentacao e no fechamento das lacunas
KEEP_LOGS := $(LOGS)/regress.log $(LOGS)/inject_bug_mm_smoke_test_1.log $(LOGS)/full.log
clean:
	rm -rf xcelium.d work cov_work cov_merged waves.shm *.log *.history *.key .simvision
	find $(LOGS) -type f $(foreach k,$(KEEP_LOGS),! -path '$(k)') ! -path '$(LOGS)/envcheck/*' \
	     ! -path '$(LOGS)/cov/*summary*' ! -path '$(LOGS)/*/regress.log' -delete 2>/dev/null || true
