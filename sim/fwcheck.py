#!/usr/bin/env python3
"""Firmwares com defeito para as checagens do proprio ambiente UVM (plano, secao 13.2).

Gera, a partir do sw/firmware.s, em <saida>/ (padrao ../build/fwcheck):
  fw_no_end.hex   nunca escreve MB_END: o driver tem de dar uvm_fatal de timeout
  fw_write_c.hex  escreve 0x55 em C[0][0] antes do fim do job: o scoreboard tem de dar SB_C

Uso: python3 fwcheck.py [saida]
"""
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
SW = os.path.join(HERE, "..", "sw")

END_LINE = "        sw   s3, MB_END(s0)             # END: ultima escrita do job\n"
IDLE_LINES = "        li   t0, ST_IDLE\n        sw   t0, MB_STATE(s0)\n"
WRITE_C = ("        # (checagem 13.2: o firmware escreve uma palavra em C[0][0])\n"
           "        lw   t0, MB_ADDR_C(s0)\n"
           "        li   t1, 0x55\n"
           "        sw   t1, 0(t0)\n")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, "..", "build", "fwcheck")
    os.makedirs(out, exist_ok=True)
    shutil.copy(os.path.join(SW, "mailbox.inc"), out)
    with open(os.path.join(SW, "firmware.s"), encoding="utf-8") as f:
        src = f.read()
    if END_LINE not in src or IDLE_LINES not in src:
        sys.exit("fwcheck.py: o sw/firmware.s mudou; atualize os trechos procurados aqui")
    variants = {
        "fw_no_end": src.replace(END_LINE, "        # (checagem 13.2: MB_END removido)\n"),
        "fw_write_c": src.replace(IDLE_LINES, WRITE_C + IDLE_LINES),
    }
    for name, text in variants.items():
        s_path = os.path.join(out, name + ".s")
        with open(s_path, "w", encoding="utf-8") as f:
            f.write(text)
        subprocess.check_call([sys.executable, os.path.join(SW, "rvasm.py"), s_path,
                               "-o", os.path.join(out, name + ".hex")])
        print(f"{name}.hex em {out}")


if __name__ == "__main__":
    main()
