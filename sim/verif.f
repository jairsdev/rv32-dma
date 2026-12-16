// Lista de arquivos da simulacao UVM (caminhos relativos a sim/)
-incdir ../rtl/common
-incdir ../verif/agents/mm_agent
-incdir ../verif/env
-incdir ../verif/tests
-incdir ../verif/top
// RTL (mesma ordem de rtl/top/top.f)
../rtl/cpu/alu.v
../rtl/cpu/alu_controller.v
../rtl/cpu/imm_gen.v
../rtl/cpu/reg_bank.v
../rtl/cpu/controller.v
../rtl/cpu/rv32i_cpu.v
../rtl/cpu/imem.v
../rtl/top/cpu_axi_adapter.v
../rtl/top/axi_xbar.v
../rtl/top/axi_mem_ctrl.v
../rtl/top/sram_controller_onchip.v
../rtl/third_party/interface_amba/axi_address_decoder.v
../rtl/third_party/interface_amba/axi_transaction_manager.v
../rtl/third_party/interface_amba/axi_narrow_read_align.v
../rtl/dma/dma_cmd_queue.v
../rtl/dma/dma_burst_split.v
../rtl/dma/dma_tile_span.v
../rtl/dma/dma_c_fifo.v
../rtl/dma/dma_regs_axi_if.v
../rtl/dma/dma_regs.v
../rtl/dma/dma_ctrl.v
../rtl/dma/dma_bank_ctrl.v
../rtl/dma/dma_load.v
../rtl/dma/dma_compute.v
../rtl/dma/dma_store.v
../rtl/dma/dma_rd_engine.v
../rtl/dma/dma_wr_engine.v
../rtl/dma/dma_assert.v
../rtl/dma/dma.v
../rtl/accel/pe.v
../rtl/accel/accel.v
../rtl/top/top.v
// Codigo de teste reaproveitado (plano 7.11): stall sob MM_STALL e checkers AXI do top_tb
../tb/common/axi_rand_stall.v
../tb/common/axi_checker.v
// Verificacao: pacotes na ordem de dependencia
../sw/mailbox_pkg.sv
../verif/agents/mm_agent/mm_if.sv
../verif/agents/mm_agent/mm_agent_pkg.sv
../verif/env/mm_env_pkg.sv
../verif/tests/mm_test_pkg.sv
../verif/top/top_tb.sv
