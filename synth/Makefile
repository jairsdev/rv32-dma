GENUS      ?= genus
T          ?= 4
PP         ?= 1
CLK_PERIOD ?= 10.0
EFFORT     ?= medium
LIB_DIR    ?= ../BD_Sintese/LIB
LIB_NAME   ?= slow_vdd1v0_basicCells.lib

CONFIGS    ?= 2:1 4:1 8:1

.PHONY: run all all_pp clean

# Roda em /tmp (caminho ASCII sem espacos/acentos) para evitar falha do Super-Threading do Genus em caminhos Windows/OneDrive.
run:
	@mkdir -p reports/t$(T)_pp$(PP)
	@STAGE=/tmp/rv32_synth_t$(T)_pp$(PP); \
	rm -rf "$$STAGE" && mkdir -p "$$STAGE/synth" "$$STAGE/lib"; \
	cp -r ../rtl "$$STAGE/rtl"; \
	cp top_synth.v run_genus.tcl constraints.sdc "$$STAGE/synth/"; \
	cp "$(LIB_DIR)/$(LIB_NAME)" "$$STAGE/lib/"; \
	( cd "$$STAGE/synth" && \
	  ARRAY_SIZE=$(T) PINGPONG=$(PP) CLK_PERIOD=$(CLK_PERIOD) EFFORT=$(EFFORT) \
	  LIB_DIR=../lib LIB_NAME=$(LIB_NAME) OUT_DIR=reports/t$(T)_pp$(PP) \
	  $(GENUS) -no_gui -batch -files run_genus.tcl -log reports/t$(T)_pp$(PP)/genus.log ); \
	rc=$$?; \
	cp -r "$$STAGE/synth/reports/t$(T)_pp$(PP)/." "reports/t$(T)_pp$(PP)/" 2>/dev/null || true; \
	rm -rf "$$STAGE"; \
	exit $$rc

all:
	@for cfg in $(CONFIGS); do \
		t=$${cfg%%:*}; pp=$${cfg##*:}; \
		$(MAKE) run T=$$t PP=$$pp CLK_PERIOD=$(CLK_PERIOD) EFFORT=$(EFFORT) || exit 1; \
	done

all_pp:
	@$(MAKE) all CONFIGS="2:0 2:1 4:0 4:1 8:0 8:1"

clean:
	rm -rf reports genus.cmd* genus.log* fv .st_launch_*
