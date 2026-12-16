set T          [expr {[info exists ::env(ARRAY_SIZE)] ? $::env(ARRAY_SIZE) : 4}]
set PP         [expr {[info exists ::env(PINGPONG)]   ? $::env(PINGPONG)   : 1}]
set CLK_PERIOD [expr {[info exists ::env(CLK_PERIOD)] ? $::env(CLK_PERIOD) : 10.0}]
set EFFORT     [expr {[info exists ::env(EFFORT)]     ? $::env(EFFORT)     : "medium"}]
set LIB_DIR    [expr {[info exists ::env(LIB_DIR)]    ? $::env(LIB_DIR)    : "../BD_Sintese/LIB"}]
set LIB_NAME   [expr {[info exists ::env(LIB_NAME)]   ? $::env(LIB_NAME)   : "slow_vdd1v0_basicCells.lib"}]
set OUT_DIR    [expr {[info exists ::env(OUT_DIR)]    ? $::env(OUT_DIR)    : "reports/t${T}_pp${PP}"}]

file mkdir $OUT_DIR

set_db init_lib_search_path $LIB_DIR
set_db init_hdl_search_path {../rtl/common ../rtl/cpu ../rtl/dma ../rtl/accel ../rtl/top ../rtl/third_party/interface_amba .}
set_db information_level 2
catch { set_db max_cpus_per_server 4 }

read_libs $LIB_NAME

set rtl_files {
    ../rtl/cpu/alu.v
    ../rtl/cpu/alu_controller.v
    ../rtl/cpu/imm_gen.v
    ../rtl/cpu/reg_bank.v
    ../rtl/cpu/controller.v
    ../rtl/cpu/rv32i_cpu.v
    ../rtl/top/cpu_axi_adapter.v
    ../rtl/top/axi_xbar.v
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
    ../rtl/dma/dma.v
    ../rtl/accel/pe.v
    ../rtl/accel/accel.v
    top_synth.v
}

read_hdl -v2001 $rtl_files
elaborate top_synth -parameters [list [list ARRAY_SIZE $T] [list PINGPONG $PP]]
check_design -unresolved

read_sdc constraints.sdc

set_db syn_generic_effort $EFFORT
set_db syn_map_effort     $EFFORT
set_db syn_opt_effort     $EFFORT

syn_generic
syn_map
syn_opt

report_area   > "${OUT_DIR}/report_area.rpt"
report_gates  > "${OUT_DIR}/report_gates.rpt"
report_timing > "${OUT_DIR}/report_timing.rpt"
report_timing -nworst 5 > "${OUT_DIR}/report_timing_top5.rpt"
report_power  > "${OUT_DIR}/report_power.rpt"
report_qor    > "${OUT_DIR}/report_qor.rpt"

write_hdl > "${OUT_DIR}/top_synth_netlist.v"
write_sdc > "${OUT_DIR}/top_synth.sdc"

puts "=== SYNTH DONE: T=${T} PP=${PP} CLK=${CLK_PERIOD}ns -> ${OUT_DIR} ==="
quit
