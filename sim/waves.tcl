# Sinais da demonstracao (plano UVM, secao 15, passo 5), na ordem de uma operacao.
# Uso: make wave TEST=mm_smoke_test   (abre: simvision waves.shm -input waves.tcl)

database require waves -search ./waves.shm
window new WaveWindow -name "Operacao completa"
waveform using "Operacao completa"

# Relogio, reset e saidas do topo
waveform add -cdivider "Topo"
waveform add -signals {
    waves::top_tb.clk
    waves::top_tb.u_dut.rst_n
    waves::top_tb.u_dut.irq
    waves::top_tb.u_dut.halt
}

# 1. Configuracao pela CPU (escritas em 0x4000_0008 ... 0x4000_0000)
waveform add -cdivider "1. CPU configura o DMA"
waveform add -signals {
    waves::top_tb.u_dut.u_cpu.u_controller.state
    waves::top_tb.u_dut.u_cpu.d_valid
    waves::top_tb.u_dut.u_cpu.d_ready
    waves::top_tb.u_dut.u_cpu.d_addr
    waves::top_tb.u_dut.u_cpu.d_wdata
    waves::top_tb.u_dut.u_cpu.d_wstrb
    waves::top_tb.u_dut.u_dma.u_regs.irq_en_q
    waves::top_tb.u_dut.u_dma.u_regs.start_q
}

# 2. Leituras do DMA (A e B)
waveform add -cdivider "2. DMA le A e B"
waveform add -signals {
    waves::top_tb.u_dut.u_dma.m_arvalid
    waves::top_tb.u_dut.u_dma.m_araddr
    waves::top_tb.u_dut.u_dma.m_arlen
    waves::top_tb.u_dut.u_dma.m_rvalid
    waves::top_tb.u_dut.u_dma.m_rlast
}

# 3. Processamento no systolic array
waveform add -cdivider "3. Systolic array calcula"
waveform add -signals {
    waves::top_tb.u_dut.u_accel.tile_start
    waves::top_tb.u_dut.u_accel.tile_bank
    waves::top_tb.u_dut.u_accel.first_k
    waves::top_tb.u_dut.u_accel.last_k
    waves::top_tb.u_dut.u_accel.acc_active
    waves::top_tb.u_dut.u_accel.tile_done
    waves::top_tb.u_dut.u_accel.gen_pe_row[0].gen_pe_col[0].u_pe.acc_out
}

# 4. Escrita de C
waveform add -cdivider "4. DMA grava C"
waveform add -signals {
    waves::top_tb.u_dut.u_dma.m_awvalid
    waves::top_tb.u_dut.u_dma.m_awaddr
    waves::top_tb.u_dut.u_dma.m_wvalid
    waves::top_tb.u_dut.u_dma.m_wdata
    waves::top_tb.u_dut.u_dma.m_bvalid
    waves::top_tb.u_dut.u_dma.c_release
}

# 5. Sinalizacao de termino (irq, registradores de estado e escrita em MB_END = 0x1000_007C)
waveform add -cdivider "5. Fim: done, irq, CPU sai do wfi"
waveform add -signals {
    waves::top_tb.u_dut.u_dma.u_regs.done_q
    waves::top_tb.u_dut.u_dma.u_regs.error_q
    waves::top_tb.u_dut.u_dma.u_regs.err_code_q
}

# acumulador do PE (0,0) em decimal com sinal
waveform format [waveform find -name acc_out] -radix %d

# o job do mm_smoke_test (6x5x7) vai de ~0,1 us (DOORBELL) a ~8 us (MB_END)
waveform xview limits 0 8500ns
