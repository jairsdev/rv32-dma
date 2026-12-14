#!/usr/bin/env python3
"""Confere a cobertura contra as metas do plano de verificacao (secoes 12.8 e 12.9).

Le os relatorios em texto que o imc_reports.tcl grava em logs/cov/<CFG>/:
  code_summary.txt    bloco, expressao, estados e transicoes de FSM e toggle,
                      acumulados em top_tb.u_dut (rtl/third_party fora, cov_code.ccf)
  code_uncovered.txt  itens de codigo nao cobertos (para as lacunas aceitas)
  func_summary.txt    covergroups acumulados (uvm_test_top.env.coverage)
  func_uncovered.txt  bins nao cobertos (para as lacunas aceitas)

Metas (U12/D6, sobre a uniao das 6 configuracoes):
  bloco >= 95 %, expressao >= 90 %, estados de FSM = 100 %, transicoes de FSM >= 90 %;
  toggle so reportado.
Cobertura funcional: 100 % dos bins em cada configuracao.

Lacunas aceitas (cov_accepted.txt, U29): uma meta de expressao ou funcional nao
atingida passa no portao so se tudo o que falta estiver na lista, com no maximo
o numero de termos aceito em cada expressao. Qualquer item novo derruba o portao.

Uso:
  python3 cov_check.py --code logs/cov/union    metas de codigo
  python3 cov_check.py --func logs/cov/T4_PP1   100 % funcional
Imprime uma linha por metrica:
  META ATINGIDA
  META NAO ATINGIDA - LACUNAS ACEITAS (cov_accepted.txt)   (passa no portao)
  META NAO ATINGIDA                                         (falha)
e sai com codigo 0 se o portao passa, 1 se nao, 2 se faltar relatorio.
"""
import os
import re
import sys

CODE_GOALS = [            # (coluna do relatorio, nome no plano, meta em %; None = so reportado)
    ("Block", "bloco", 95.0),
    ("Expression", "expressao", 90.0),
    ("State", "estados de FSM", 100.0),
    ("Transition", "transicoes de FSM", 90.0),
    ("Toggle", "toggle", None),
]

CELL = re.compile(r"(\d+(?:\.\d+)?)%\s+\((\d+)/(\d+)(?:/\d+)?\)")
ACCEPTED = os.path.join(os.path.dirname(os.path.abspath(__file__)), "cov_accepted.txt")
OK_ACC = "META NAO ATINGIDA - LACUNAS ACEITAS (cov_accepted.txt)"


def norm(s):
    return " ".join(s.split())


def read_table(path, row_name):
    """Devolve {coluna: (cobertos, total)} da linha row_name de um relatorio -summary -cumulative."""
    if not os.path.isfile(path):
        return None
    with open(path, encoding="utf-8", errors="replace") as f:
        lines = f.read().splitlines()
    header = None
    for ln in lines:
        if ln.startswith("name "):
            header = [h.replace("*", "") for h in re.findall(r"(\w+\*?) Covered", ln)]
            continue
        body = ln.lstrip("| -")            # tira a arvore "| |--" do inicio
        if header and body.split() and body.split()[0] == row_name:
            # uma celula por coluna, separadas por 2+ espacos ("n/a" quando vazia)
            parts = re.split(r"\s{2,}", body[len(row_name):].strip())
            out = {}
            for col, p in zip(header, parts):
                m = CELL.search(p)
                if m:
                    out[col] = (int(m.group(2)), int(m.group(3)))
            return out
    return {}


def read_accepted(scope):
    """Lacunas aceitas para o escopo: ({(inst, linha, expr): termos}, {bin: motivo})."""
    expr, func = {}, {}
    if not os.path.isfile(ACCEPTED):
        return expr, func
    with open(ACCEPTED, encoding="utf-8", errors="replace") as f:
        for ln in f:
            ln = ln.strip()
            if not ln or ln.startswith("#"):
                continue
            p = ln.split(";")
            if p[0] == "expr" and len(p) >= 7 and p[1] == scope:
                expr[(p[2], p[3], norm(p[4]))] = int(p[5])
            elif p[0] == "func" and len(p) >= 4 and p[1] == scope:
                func[p[2]] = p[3]
    return expr, func


def uncovered_exprs(path):
    """Expressoes nao cobertas do code_uncovered.txt: {(inst, linha, expr): termos que faltam}."""
    out = {}
    if not os.path.isfile(path):
        return None
    inst, sect = None, False
    row = re.compile(r"^\d+\.\d+\s+\|\s+[\d.]+%\s+\((\d+)/(\d+)\)\s+\|\s+(\d+)\s+\|\s+(.*?)\s*$")
    with open(path, encoding="utf-8", errors="replace") as f:
        for ln in f:
            if ln.startswith("Uncovered Expression Detail"):
                sect = True
            elif ln.startswith("Uncovered ") and "Expression" not in ln:
                sect = False
            if not sect:
                continue
            if ln.startswith("Instance name:"):
                inst = ln.split(":", 1)[1].strip()
                continue
            m = row.match(ln)
            if m and inst:
                c, t, line, e = int(m.group(1)), int(m.group(2)), m.group(3), norm(m.group(4))
                out[(inst, line, e)] = t - c
    return out


def uncovered_bins(path):
    """Bins nao cobertos do func_uncovered.txt: lista de 'grupo.ponto.bin'."""
    out = []
    if not os.path.isfile(path):
        return None
    grp = cp = None
    with open(path, encoding="utf-8", errors="replace") as f:
        for ln in f:
            if re.match(r"^cg_\w+\s", ln):
                grp, cp = ln.split()[0], None
            elif re.match(r"^\|--\S", ln):
                cp = ln[3:].split()[0]
            elif re.match(r"^\| \|--\S", ln) and grp and cp:
                out.append(f"{grp}.{cp}.{ln[5:].split()[0]}")
    return out


def check_code(d):
    scope = os.path.basename(os.path.normpath(d))
    tab = read_table(os.path.join(d, "code_summary.txt"), "top_tb.u_dut")
    if tab is None:
        print(f"cov_check: falta {d}/code_summary.txt")
        return 2
    acc_expr, _ = read_accepted(scope)
    ok = True
    print(f"Cobertura de codigo em top_tb.u_dut ({d}), metas da decisao D6:")
    for col, nome, meta in CODE_GOALS:
        if col not in tab:
            print(f"  {nome:20s} sem dados no relatorio                  META NAO ATINGIDA")
            ok = ok and meta is None
            continue
        c, t = tab[col]
        p = 100.0 * c / t if t else 100.0
        if meta is None:
            print(f"  {nome:20s} {p:7.2f}% ({c}/{t})   so reportado")
            continue
        if p + 1e-9 >= meta:
            print(f"  {nome:20s} {p:7.2f}% ({c}/{t})   meta >= {meta:g}%   META ATINGIDA")
            continue
        status, extra = "META NAO ATINGIDA", []
        if col == "Expression" and acc_expr:
            unc = uncovered_exprs(os.path.join(d, "code_uncovered.txt"))
            if unc is None:
                extra.append(f"falta {d}/code_uncovered.txt")
            else:
                for k, n in sorted(unc.items()):
                    if k not in acc_expr:
                        extra.append(f"nao aceito: {k[0]} linha {k[1]}: {k[2]} ({n} termo(s))")
                    elif n > acc_expr[k]:
                        extra.append(f"pior que o aceito: {k[0]} linha {k[1]}: {k[2]} ({n} > {acc_expr[k]})")
                if not extra:
                    status = OK_ACC
        if status != OK_ACC:
            ok = False
        print(f"  {nome:20s} {p:7.2f}% ({c}/{t})   meta >= {meta:g}%   {status}")
        for e in extra:
            print(f"      {e}")
    return 0 if ok else 1


def check_func(d):
    scope = os.path.basename(os.path.normpath(d))
    path = os.path.join(d, "func_summary.txt")
    if not os.path.isfile(path):
        print(f"cov_check: falta {path}")
        return 2
    tab = read_table(path, "coverage")
    if not tab or "CoverGroup" not in tab:
        print(f"cov_check: sem a linha 'coverage' em {path}")
        return 2
    c, t = tab["CoverGroup"]
    p = 100.0 * c / t if t else 100.0
    if c == t and t > 0:
        print(f"Cobertura funcional ({d}): {p:.2f}% ({c}/{t} bins)   meta = 100%   META ATINGIDA")
        return 0
    _, acc_func = read_accepted(scope)
    bins = uncovered_bins(os.path.join(d, "func_uncovered.txt"))
    extra = []
    if bins is None:
        extra.append(f"falta {d}/func_uncovered.txt")
    else:
        extra = [f"nao aceito: {b}" for b in bins if b not in acc_func]
        if len(bins) != t - c:
            extra.append(f"{t - c} bins descobertos no resumo e {len(bins)} na lista de descobertos")
    status = OK_ACC if (bins and not extra) else "META NAO ATINGIDA"
    print(f"Cobertura funcional ({d}): {p:.2f}% ({c}/{t} bins)   meta = 100%   {status}")
    for e in extra:
        print(f"      {e}")
    return 0 if status == OK_ACC else 1


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("--code", "--func"):
        sys.exit(__doc__)
    rc = check_code(sys.argv[2]) if sys.argv[1] == "--code" else check_func(sys.argv[2])
    sys.exit(rc)


if __name__ == "__main__":
    main()
