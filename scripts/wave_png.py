#!/usr/bin/env python3
"""Desenha um VCD como diagrama de tempo em PNG (para o README e os slides).

Uso:
    python scripts/wave_png.py <arquivo.vcd> <saida.png> [--t0 NS] [--t1 NS] [--title TEXTO]

O VCD vem do waves.shm do ambiente UVM (make -C sim shm), exportado com o simvisdbutil:
    simvisdbutil sim/waves.shm -vcd -output build/wave.vcd -signal top_tb.u_dut.irq ...
A ordem e os grupos dos sinais seguem o sim/waves.tcl (plano UVM, secao 15).
"""
import argparse
import re
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

# (grupo, [(nome no VCD, rotulo, formato)])  formato: "bit", "hex" ou "dec" (com sinal)
GROUPS = [
    ("Topo", [("rst_n", "rst_n", "bit"), ("irq", "irq", "bit")]),
    ("1. CPU configura o DMA", [
        ("state", "cpu.state", "dec"), ("d_valid", "cpu.d_valid", "bit"),
        ("d_addr", "cpu.d_addr", "hex"), ("d_wdata", "cpu.d_wdata", "hex"),
        ("irq_en_q", "dma.irq_en_q", "bit"), ("start_q", "dma.start_q", "bit")]),
    ("2. DMA le A e B", [
        ("m_arvalid", "dma.m_arvalid", "bit"), ("m_araddr", "dma.m_araddr", "hex"),
        ("m_rvalid", "dma.m_rvalid", "bit")]),
    ("3. Systolic array calcula", [
        ("tile_start", "accel.tile_start", "bit"), ("first_k", "accel.first_k", "bit"),
        ("last_k", "accel.last_k", "bit"), ("acc_active", "accel.acc_active", "bit"),
        ("tile_done", "accel.tile_done", "bit"), ("acc_out", "pe[0][0].acc", "dec")]),
    ("4. DMA grava C", [
        ("m_awvalid", "dma.m_awvalid", "bit"), ("m_awaddr", "dma.m_awaddr", "hex"),
        ("m_wvalid", "dma.m_wvalid", "bit"), ("m_wdata", "dma.m_wdata", "hex"),
        ("m_bvalid", "dma.m_bvalid", "bit")]),
    ("5. Fim", [("done_q", "dma.done_q", "bit")]),
]

CPU_STATES = {0: "FETCH", 1: "DECODE", 2: "EXEC", 3: "MEM", 4: "WB", 5: "WAIT", 6: "HALT"}


def parse_vcd(path):
    """Devolve {nome: [(tempo_ns, valor_str)]} e a largura de cada sinal."""
    ids, width, scale = {}, {}, 1.0
    data = {}
    t = 0.0
    with open(path, encoding="utf-8", errors="replace") as f:
        text = f.read()
    head, _, body = text.partition("$enddefinitions")
    m = re.search(r"\$timescale\s+(\d+)\s*(\w+)", head)
    if m:
        unit = {"s": 1e9, "ms": 1e6, "us": 1e3, "ns": 1.0, "ps": 1e-3, "fs": 1e-6}[m.group(2)]
        scale = int(m.group(1)) * unit
    for vm in re.finditer(r"\$var\s+\w+\s+(\d+)\s+(\S+)\s+(\S+)", head):
        w, code, name = int(vm.group(1)), vm.group(2), vm.group(3)
        ids.setdefault(code, []).append(name)
        width[name] = w
        data[name] = []
    bus_val = None                       # valor de um "b0101" esperando o id
    for tok in body.split():
        if bus_val is not None:
            for n in ids.get(tok, []):
                data[n].append((t, bus_val))
            bus_val = None
        elif tok.startswith("#"):
            t = int(tok[1:]) * scale
        elif tok[0] in "bB":
            bus_val = tok[1:]
        elif tok[0] in "01xXzZ" and tok[1:] in ids:
            for n in ids[tok[1:]]:
                data[n].append((t, tok[0]))
    return data, width


def as_int(v):
    try:
        return int(v, 2)
    except ValueError:
        return None


def fmt(v, kind, width):
    x = as_int(v)
    if x is None:
        return "x"
    if kind == "hex":
        return f"{x:0{(width + 3) // 4}x}"
    if kind == "dec":
        if width > 1 and x >= 1 << (width - 1):
            x -= 1 << width
        return str(x)
    return str(x)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("vcd")
    ap.add_argument("png")
    ap.add_argument("--t0", type=float, default=0.0)
    ap.add_argument("--t1", type=float, default=None)
    ap.add_argument("--title", default="Operacao completa")
    args = ap.parse_args()

    data, width = parse_vcd(args.vcd)
    t_end = max((ch[-1][0] for ch in data.values() if ch), default=1.0)
    t0, t1 = args.t0, args.t1 if args.t1 is not None else t_end

    rows = []
    for gname, sigs in GROUPS:
        rows.append(("group", gname))
        for name, label, kind in sigs:
            if name not in data:
                print(f"aviso: {name} nao esta no VCD", file=sys.stderr)
                continue
            rows.append(("sig", (name, label, kind)))

    h = 0.42
    fig, ax = plt.subplots(figsize=(22, 0.36 * len(rows) + 1.2), dpi=110)
    y = 0.0
    yticks, ylabels = [], []
    for kind_row, item in rows:
        y -= 1
        if kind_row == "group":
            ax.axhspan(y - 0.5, y + 0.5, color="#eef2f7", zorder=0)
            ax.text(t0, y, "  " + item, va="center", ha="left", fontsize=10, fontweight="bold", color="#1f3b63")
            continue
        name, label, kind = item
        ch = data[name] + [(t1, None)]
        yticks.append(y)
        ylabels.append(label)
        w = width[name]
        for (ta, va), (tb, _) in zip(ch, ch[1:]):
            if tb < t0 or ta > t1:
                continue
            a, b = max(ta, t0), min(tb, t1)
            if kind == "bit" and w == 1:
                lvl = y - h if va == "0" else (y + h if va == "1" else y)
                color = "#c0392b" if va not in ("0", "1") else "#1a5fb4"
                ax.plot([a, b], [lvl, lvl], color=color, lw=1.2)
                ax.plot([a, a], [y - h, y + h], color="#1a5fb4", lw=0.6, alpha=0.5)
            else:
                ax.plot([a, b], [y + h, y + h], color="#26734d", lw=0.9)
                ax.plot([a, b], [y - h, y - h], color="#26734d", lw=0.9)
                ax.plot([a, a], [y - h, y + h], color="#26734d", lw=0.9)
                txt = fmt(va, "dec" if kind == "dec" else "hex", w)
                if name == "state" and as_int(va) in CPU_STATES:
                    txt = CPU_STATES[as_int(va)]
                if (b - a) > (t1 - t0) * 0.006 * max(1, len(txt) / 3):
                    ax.text((a + b) / 2, y, txt, ha="center", va="center", fontsize=6.5, color="#14432b")
    ax.set_yticks(yticks)
    ax.set_yticklabels(ylabels, fontsize=8.5, family="monospace")
    ax.set_xlim(t0, t1)
    ax.set_ylim(y - 0.8, 0.2)
    ax.set_xlabel("tempo (ns)")
    ax.grid(axis="x", color="#dddddd", lw=0.5)
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.set_title(args.title, fontsize=12, loc="left")
    fig.tight_layout()
    fig.savefig(args.png)
    print(f"{args.png}: {len(yticks)} sinais, {t0:.0f} a {t1:.0f} ns")


if __name__ == "__main__":
    main()
