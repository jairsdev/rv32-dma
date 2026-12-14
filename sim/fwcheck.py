#!/usr/bin/env python3
"""Firmwares com defeito para as checagens do proprio ambiente UVM (plano, secao 13.3).

Cada variante muda um trecho do sw/firmware.s para provocar um defeito que uma
checagem especifica do ambiente tem de acusar (make envcheck, envcheck.list).
O sw/firmware.s e o RTL nao mudam: as variantes ficam em <saida>/ (padrao
../build/fwcheck).

  fw_no_end      nunca escreve MB_END                  -> DRV_TIMEOUT (uvm_fatal)
  fw_write_c     escreve 0x55 em C[0][0] no fim do job -> SB_C
  fw_short_m     o DMA recebe DIM_M - 1                -> SB_C_UNWRITTEN (LIM-02)
  fw_write_out   escreve na palavra antes de C         -> SB_MEM (LIM-04)
  fw_shift_c     o DMA recebe ADDR_C + 4               -> SB_MEM e SB_C_UNWRITTEN
  fw_scratch2    F_CONTEND soma 2 no rascunho          -> SB_SCRATCH (LIM-06)
  fw_bad_rb      F_BUSY_WR grava ADDR_A lido + 4       -> SB_BUSY (CEN-08)
  fw_no_w1c_err  o W1C limpa so o DONE                 -> SB_STS nos jobs de erro
  fw_no_halt     troca o ebreak por um laco            -> TEST_HALT (LIM-16)

Uso: python3 fwcheck.py [saida]
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SW = os.path.join(HERE, "..", "sw")

END_LINE = "        sw   s3, MB_END(s0)             # END: ultima escrita do job\n"
# fim do job: MB_STATE = IDLE seguido do END (o mesmo li/sw tambem aparece no _start)
IDLE_LINES = "        li   t0, ST_IDLE\n        sw   t0, MB_STATE(s0)\n" + END_LINE
WRITE_C = ("        # (checagem 13.3: o firmware escreve uma palavra em C[0][0])\n"
           "        lw   t0, MB_ADDR_C(s0)\n"
           "        li   t1, 0x55\n"
           "        sw   t1, 0(t0)\n")
WRITE_OUT = ("        # (checagem 13.3: o firmware escreve na palavra antes de C)\n"
             "        lw   t0, MB_ADDR_C(s0)\n"
             "        li   t1, 0x77\n"
             "        sw   t1, -4(t0)\n")
CFG_M = "        lw   t0, MB_DIM_M(s0)\n        sw   t0, DMA_DIM_M(s1)\n"
CFG_C = "        lw   t0, MB_ADDR_C(s0)\n        sw   t0, DMA_ADDR_C(s1)\n"
SCRATCH_INC = "        addi t2, t2, 1\n"
RB_ADDR = "        lw   t0, DMA_ADDR_A(s1)\n        sw   t0, MB_RB_ADDR_A(s0)       # tem de ser o MB_ADDR_A\n"
W1C = "        li   t0, STATUS_DONE | STATUS_ERROR\n"
EBREAK = "        ebreak\n"


def variants(src):
    def sub(old, new):
        if src.count(old) != 1:
            sys.exit(f"fwcheck.py: o trecho {old!r} aparece {src.count(old)} vezes no sw/firmware.s "
                     "(tem de ser 1); atualize os trechos procurados aqui")
        return src.replace(old, new)

    return {
        "fw_no_end": sub(END_LINE, "        # (checagem 13.3: MB_END removido)\n"),
        "fw_write_c": sub(IDLE_LINES, WRITE_C + IDLE_LINES),
        "fw_short_m": sub(CFG_M, "        lw   t0, MB_DIM_M(s0)\n"
                                 "        addi t0, t0, -1                # (checagem 13.3: DIM_M - 1)\n"
                                 "        sw   t0, DMA_DIM_M(s1)\n"),
        "fw_write_out": sub(IDLE_LINES, WRITE_OUT + IDLE_LINES),
        "fw_shift_c": sub(CFG_C, "        lw   t0, MB_ADDR_C(s0)\n"
                                 "        addi t0, t0, 4                 # (checagem 13.3: ADDR_C + 4)\n"
                                 "        sw   t0, DMA_ADDR_C(s1)\n"),
        "fw_scratch2": sub(SCRATCH_INC, "        addi t2, t2, 2                 # (checagem 13.3: soma 2)\n"),
        "fw_bad_rb": sub(RB_ADDR, "        lw   t0, DMA_ADDR_A(s1)\n"
                                  "        addi t0, t0, 4                 # (checagem 13.3: readback errado)\n"
                                  "        sw   t0, MB_RB_ADDR_A(s0)\n"),
        "fw_no_w1c_err": sub(W1C, "        li   t0, STATUS_DONE            # (checagem 13.3: sem o ERROR)\n"),
        "fw_no_halt": sub(EBREAK, "        j    parado                     # (checagem 13.3: sem ebreak)\n"),
    }


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "build", "fwcheck")
    os.makedirs(out, exist_ok=True)
    shutil.copy(os.path.join(SW, "mailbox.inc"), out)
    with open(os.path.join(SW, "firmware.s"), encoding="utf-8") as f:
        src = f.read()
    for name, text in variants(src).items():
        s_path = os.path.join(out, name + ".s")
        with open(s_path, "w", encoding="utf-8") as f:
            f.write(text)
        subprocess.check_call([sys.executable, os.path.join(SW, "rvasm.py"), s_path,
                               "-o", os.path.join(out, name + ".hex")])
        print(f"{name}.hex em {out}")


if __name__ == "__main__":
    main()
