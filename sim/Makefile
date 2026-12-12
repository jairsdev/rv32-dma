# Ambiente UVM do sistema completo (docs/uvm/plano_verificacao_uvm.md, secao 14)
# Uso (de dentro de sim/ ou com make -C sim):
#   make compile [T=4 PP=1 BUG=1 ENV_CHECK=1]
#   make run TEST=mm_smoke_test SEED=1 [COV=1] [NUM_JOBS=50] [PLUSARGS="+JOB_TIMEOUT=50000"]
#   make wave TEST=mm_smoke_test [SEED=1]   (make shm: so grava waves.shm)
#   make regress
#   make clean

TEST     ?= mm_smoke_test
SEED     ?= 1
T        ?= 4
PP       ?= 1
BUG      ?= 0
ENV_CHECK ?= 0
COV      ?= 0
NUM_JOBS ?=
VERB     ?= UVM_MEDIUM
PLUSARGS ?=

FW_HEX   := ../build/fw/firmware.hex
GOLDEN   := ../build/vec/golden
PYTHON   ?= python3
LOGS     := logs
UVM_OPTS := -uvm -uvmhome CDNS-1.2
DEFS     := -define DMA_ASSERT -define T=$(T) -define PP=$(PP)
ifeq ($(BUG),1)
  DEFS   += -define INJECT_BUG
endif
ifeq ($(ENV_CHECK),1)
  DEFS   += -define MM_ENV_CHECK
endif

COMP_OPTS := -q -sv $(UVM_OPTS) -f verif.f $(DEFS) -top top_tb \
             -timescale 1ns/1ps -access +r -coverage functional -covoverwrite \
             -nowarn CUVIHR

RUN_OPTS := -q -R +UVM_TESTNAME=$(TEST) -svseed $(SEED) +SEED=$(SEED) \
            +FW_HEX=$(FW_HEX) +UVM_VERBOSITY=$(VERB)
ifneq ($(NUM_JOBS),)
  RUN_OPTS += +NUM_JOBS=$(NUM_JOBS)
endif
RUN_OPTS += $(PLUSARGS)
ifeq ($(COV),1)
  RUN_OPTS += +COV -covoverwrite -covworkdir cov_work -covscope scope -covtest $(TEST)_$(SEED)
else
  RUN_OPTS += -covoverwrite -covworkdir cov_work -covscope scratch -covtest $(TEST)_$(SEED)
endif

.PHONY: all compile run shm wave regress clean fw golden fwcheck

all: compile run

fw:
	$(MAKE) -C .. fw

$(LOGS):
	mkdir -p $(LOGS)

# Vetores do model/golden.py para o mm_golden_test (um diretorio por linha do golden.list)
golden:
	@tr -d '\r' < golden.list | grep -v '^\s*#' | grep -v '^\s*$$' | while read d m k n args; do \
	  $(PYTHON) ../model/golden.py $$args --out-dir $(GOLDEN)/$$d > /dev/null || exit 1; \
	done
	@echo "vetores do golden.py em $(GOLDEN)"

# Firmwares com defeito para as checagens do proprio ambiente (plano 13.2)
fwcheck:
	$(PYTHON) fwcheck.py ../build/fwcheck

compile: fw golden | $(LOGS)
	xrun -elaborate $(COMP_OPTS) -l $(LOGS)/compile.log

run: | $(LOGS)
	xrun $(RUN_OPTS) -l $(LOGS)/$(TEST)_$(SEED).log
	@grep -h "==== TEST" $(LOGS)/$(TEST)_$(SEED).log || echo "==== TEST FAIL ====  $(TEST)  seed=$(SEED)  (sem veredito no log)"

# Mesmo run, gravando as formas de onda em waves.shm (sem abrir a interface)
shm: | $(LOGS)
	rm -rf waves.shm
	xrun $(RUN_OPTS) +SHM -l $(LOGS)/$(TEST)_$(SEED)_wave.log
	@grep -h "==== TEST" $(LOGS)/$(TEST)_$(SEED)_wave.log || true

# shm + SimVision com os sinais da demonstracao (waves.tcl)
wave: shm
	simvision waves.shm -input waves.tcl &

# Roda o regress.list com cobertura, junta no IMC e resume em logs/regress.log
regress: compile
	@rm -rf cov_work
	@echo "Regressao UVM  T=$(T) PP=$(PP)  $$(date)" > $(LOGS)/regress.log
	@echo "teste;seed;veredito;UVM_ERROR;UVM_FATAL;jobs" >> $(LOGS)/regress.log
	@tr -d '\r' < regress.list | grep -v '^\s*#' | grep -v '^\s*$$' | while IFS=';' read t s n; do \
	  extra=""; [ -n "$$n" ] && extra="NUM_JOBS=$$n"; \
	  $(MAKE) --no-print-directory run TEST=$$t SEED=$$s COV=1 $$extra > /dev/null 2>&1; \
	  v=$$(grep -h "==== TEST" $(LOGS)/$${t}_$${s}.log | head -1); \
	  [ -z "$$v" ] && v="==== TEST FAIL ==== $$t seed=$$s (sem veredito)"; \
	  echo "$$v"; \
	  echo "$$t;$$s;$$(echo $$v | awk '{print $$3}');$$(echo $$v | sed -n 's/.*UVM_ERROR=\([0-9]*\).*/\1/p');$$(echo $$v | sed -n 's/.*UVM_FATAL=\([0-9]*\).*/\1/p');$$(echo $$v | sed -n 's/.*jobs=\([0-9]*\).*/\1/p')" >> $(LOGS)/regress.log; \
	done
	@echo "" >> $(LOGS)/regress.log
	@echo "Cobertura funcional (IMC, merge de todos os runs):" >> $(LOGS)/regress.log
	imc -nocopyright -exec imc_merge.tcl -logfile $(LOGS)/imc.log > /dev/null 2>&1 || true
	@grep -E "^\| \| \|--coverage" $(LOGS)/imc_report.txt | awk '{print "  total: " $$5 " dos bins " $$6 ", media " $$4}' >> $(LOGS)/regress.log || true
	@grep -E "^(cg_|\|--)" $(LOGS)/imc_covergroups.txt | cut -c1-62 >> $(LOGS)/regress.log || true
	@echo "" >> $(LOGS)/regress.log
	@echo "Bins descobertos:" >> $(LOGS)/regress.log
	@grep -E "^(cg_|\|--|\| \|--)" $(LOGS)/imc_uncovered.txt | cut -c1-62 >> $(LOGS)/regress.log || true
	@grep -q -E "^\| \|--" $(LOGS)/imc_uncovered.txt || echo "  nenhum" >> $(LOGS)/regress.log
	@echo "" >> $(LOGS)/regress.log
	@echo "Resumo: $$(grep -c ';PASS;' $(LOGS)/regress.log) PASS, $$(grep -c ';FAIL;' $(LOGS)/regress.log) FAIL" | tee -a $(LOGS)/regress.log

# Mantem os logs versionados (regress.log e o do INJECT_BUG), usados na apresentacao
KEEP_LOGS := $(LOGS)/regress.log $(LOGS)/inject_bug_mm_smoke_test_1.log
clean:
	rm -rf xcelium.d cov_work waves.shm *.log *.history *.key .simvision
	rm -f $(filter-out $(KEEP_LOGS),$(wildcard $(LOGS)/*))
