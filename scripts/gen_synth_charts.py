import os
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

OUT_DIR = os.path.join(os.path.dirname(__file__), "..", "docs", "img")
os.makedirs(OUT_DIR, exist_ok=True)

plt.rcParams.update({
    "font.family": "DejaVu Sans",
    "font.size": 10,
    "axes.titlesize": 11,
    "axes.labelsize": 10,
    "axes.grid": True,
    "grid.alpha": 0.3,
    "grid.linestyle": "--",
})

configs = ["T=2 (4 PEs)", "T=4 (16 PEs)", "T=8 (64 PEs)"]
x = np.arange(len(configs))

# Dados reais do Cadence Genus 25.13 (slow_vdd1v0_basicCells.lib, PVT_0P9V_125C)
seq_area  = np.array([22276.512, 32089.176, 72233.136]) / 1e3   # x10^3 um^2
comb_area = np.array([16903.760, 27009.176, 67400.402]) / 1e3   # logic + inv + buf
tot_area  = seq_area + comb_area
area_rel  = tot_area / tot_area[0]

fmax_mhz  = np.array([114.81, 116.48, 115.24])
power_mw  = np.array([1.314, 2.090, 5.313])

# Figura 1: Area (Sequencial vs Combinacional) e Fmax + Potencia
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10.5, 4.2), dpi=300)

b1 = ax1.bar(x, seq_area, width=0.52, label="Sequencial (FFs)", color="#2b5c8f")
b2 = ax1.bar(x, comb_area, width=0.52, bottom=seq_area, label="Combinacional", color="#7aa6c2")
ax1.set_xticks(x)
ax1.set_xticklabels(configs)
ax1.set_ylabel("Área de células ($\\times 10^3\\ \\mu\\mathrm{m}^2$)")
ax1.set_title("Área sintetizada (GPDK045, 45 nm)")
ax1.set_ylim(0, 165)
ax1.legend(loc="upper left", frameon=True)

def fmt_br(val, dec=1):
    return f"{val:.{dec}f}".replace(".", ",")

for i, (tot, rel) in enumerate(zip(tot_area, area_rel)):
    ax1.text(i, tot + 3.2, f"{fmt_br(tot, 1)}k\n({fmt_br(rel, 2)}x)", ha="center", va="bottom", fontsize=9, fontweight="bold")

color_f = "#1f6f50"
color_p = "#c4512d"
l1 = ax2.plot(x, fmax_mhz, marker="o", linewidth=2.2, markersize=7, color=color_f, label="$F_{\\max}$ (MHz)")
ax2.set_xticks(x)
ax2.set_xticklabels(configs)
ax2.set_ylabel("$F_{\\max}$ estimada (MHz)", color=color_f)
ax2.tick_params(axis="y", labelcolor=color_f)
ax2.set_ylim(95, 130)
ax2.set_title("Frequência máxima e potência (@ 100 MHz)")
for i, v in enumerate(fmax_mhz):
    ax2.text(i, v + 1.5, f"{fmt_br(v, 1)} MHz", ha="center", va="bottom", fontsize=8.5, color=color_f, fontweight="bold")

ax2b = ax2.twinx()
l2 = ax2b.bar(x + 0.0, power_mw, width=0.34, alpha=0.28, color=color_p, label="Potência total (mW)")
ax2b.set_ylabel("Potência total (mW)", color=color_p)
ax2b.tick_params(axis="y", labelcolor=color_p)
ax2b.set_ylim(0, 7.2)
ax2b.grid(False)
for i, v in enumerate(power_mw):
    ax2b.text(i, v + 0.18, f"{fmt_br(v, 2)} mW", ha="center", va="bottom", fontsize=8.5, color=color_p)

lines = l1 + [l2]
labels = [h.get_label() for h in lines]
ax2.legend(lines, labels, loc="upper left", frameon=True)

fig.tight_layout()
fig.savefig(os.path.join(OUT_DIR, "synth_area_fmax.png"), bbox_inches="tight")
plt.close(fig)

# Figura 2: Tempo real de execucao (us) e Trade-off Speedup vs Area
# Ciclos reais: 6x5x7 e 3x64x3 do TB-TOP (top.v + firmware, wfi, PP=1); 16x16x16 do TB-DMA (axi_mem_ctrl, PP=1)
cyc_6x5x7    = np.array([799, 313, 166], dtype=float)
cyc_3x64x3   = np.array([2711, 617, 621], dtype=float)
cyc_16x16x16 = np.array([9306, 2136, 848], dtype=float)

t_6x5x7    = cyc_6x5x7 / fmax_mhz      # us (ciclos / MHz = us)
t_3x64x3   = cyc_3x64x3 / fmax_mhz
t_16x16x16 = cyc_16x16x16 / fmax_mhz

sp_6x5x7    = t_6x5x7[0] / t_6x5x7
sp_3x64x3   = t_3x64x3[0] / t_3x64x3
sp_16x16x16 = t_16x16x16[0] / t_16x16x16

fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10.5, 4.2), dpi=300)

w = 0.25
ax1.bar(x - w, t_6x5x7,    width=w, label="6x5x7 (TB-TOP)", color="#2b5c8f")
ax1.bar(x,     t_3x64x3,   width=w, label="3x64x3 (TB-TOP)", color="#d48a29")
ax1.bar(x + w, t_16x16x16, width=w, label="16x16x16 (TB-DMA)", color="#3a8a5c")
ax1.set_yscale("log")
ax1.set_xticks(x)
ax1.set_xticklabels(configs)
ax1.set_ylabel("Tempo de execução em $F_{\\max}$ ($\\mu$s, escala log)")
ax1.set_title("Latência real por matriz de teste (PP=1)")
ax1.set_ylim(0.8, 180)
ax1.legend(loc="upper right", frameon=True, fontsize=8.5)

for xi, vals, off in [(x, t_6x5x7, -w), (x, t_3x64x3, 0), (x, t_16x16x16, w)]:
    for i, v in enumerate(vals):
        ax1.text(xi[i] + off, v * 1.12, fmt_br(v, 1), ha="center", va="bottom", fontsize=7.5)

ax2.plot(area_rel, sp_6x5x7,    marker="o", linewidth=2, label="6x5x7", color="#2b5c8f")
ax2.plot(area_rel, sp_3x64x3,   marker="s", linewidth=2, label="3x64x3", color="#d48a29")
ax2.plot(area_rel, sp_16x16x16, marker="^", linewidth=2, label="16x16x16", color="#3a8a5c")
ax2.plot([1.0, 3.8], [1.0, 3.8], linestyle=":", color="#666666", label="Speedup = Área (1:1)")
ax2.set_xlabel("Área relativa ao T=2")
ax2.set_ylabel("Speedup em tempo real (vs. T=2)")
ax2.set_title("Compromisso Speedup vs. Custo em Área")
ax2.set_xlim(0.85, 3.9)
ax2.set_ylim(0.5, 12.2)
ax2.legend(loc="upper left", frameon=True, fontsize=8.5)

for i, lbl in enumerate(["T=2", "T=4", "T=8"]):
    ax2.annotate(lbl, (area_rel[i], sp_16x16x16[i]), textcoords="offset points", xytext=(0, 7), ha="center", fontsize=8.5, fontweight="bold")

fig.tight_layout()
fig.savefig(os.path.join(OUT_DIR, "synth_tradeoff_latency.png"), bbox_inches="tight")
plt.close(fig)

print("Charts generated successfully in", os.path.abspath(OUT_DIR))
