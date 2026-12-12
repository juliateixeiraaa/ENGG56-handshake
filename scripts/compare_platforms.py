#!/usr/bin/env python3
"""Gera uma tabela Markdown comparando os resultados do ORFS entre plataformas.

Uso: python3 scripts/compare_platforms.py <WORK_HOME> <DESIGN_NICKNAME> <plat1> [plat2 ...]

Lê as métricas que o ORFS grava em logs/<plat>/<nick>/base/6_report.json e
5_2_route.json (formato estável entre versões). Se o JSON não existir, cai
nas expressões regulares sobre o 6_finish.rpt. Valor não encontrado aparece
como "?" e deve ser preenchido à mão a partir dos relatórios.

O hold e o removal do reset saem dos caminhos de tipo min do sta_signoff.rpt
(ou do 6_finish.rpt, se ele não existir), separados pelo Path Group: o
finish__timing__hold__ws do 6_report.json junta os dois.
"""
import json
import re
import sys
from pathlib import Path


def find(pattern, text, group=1, flags=re.IGNORECASE | re.MULTILINE):
    m = re.search(pattern, text, flags)
    return m.group(group) if m else "?"


def read(path):
    try:
        return Path(path).read_text(errors="ignore")
    except OSError:
        return ""


def load_json(path):
    # json.load fica com a última ocorrência de chaves repetidas, que no
    # 6_report.json é a versão sem fill/tap (área e contagem de stdcell).
    try:
        return json.loads(read(path))
    except ValueError:
        return {}


def min_slacks(text):
    """Pior slack dos caminhos min: (hold nos grupos de clock, removal no grupo asynchronous)."""
    hold, removal = None, None
    for grp, slack in re.findall(r"^Path Group: ([^\n]+?)\s*\nPath Type: min\s*\n.*?^\s*(-?[\d.]+)\s+slack",
                                 text, re.MULTILINE | re.DOTALL):
        v = float(slack)
        if grp == "asynchronous":
            removal = v if removal is None else min(removal, v)
        elif grp != "path delay":
            hold = v if hold is None else min(hold, v)
    return hold, removal


def fmt(value, scale=1.0, digits=2, suffix=""):
    if value is None:
        return "?"
    return f"{value * scale:.{digits}f}".replace(".", ",") + suffix


def metrics(work, nick, plat):
    rep = Path(work) / "reports" / plat / nick / "base"
    log = Path(work) / "logs" / plat / nick / "base"
    fin = read(rep / "6_finish.rpt")
    hold, removal = min_slacks(read(rep / "sta_signoff.rpt") or fin)
    synth = read(rep / "synth_stat.txt")
    js = load_json(log / "6_report.json")
    rt = load_json(log / "5_2_route.json")
    g = js.get

    def period(clk):
        f = g(f"finish__timing__fmax__clock:{clk}")
        return fmt(1e9 / f) if f else "?"

    cells = g("finish__design__instance__count__stdcell")
    taps = g("finish__design__instance__count__class:tap_cell", 0)
    regs = g("finish__design__instance__count__class:sequential_cell")
    drc = rt.get("detailedroute__route__drc_errors")
    ant = rt.get("detailedroute__antenna__violating__nets")
    return {
        "Área das células (µm²)": fmt(g("finish__design__instance__area__stdcell"), digits=1)
        if js else find(r"Design area\s+([\d.]+)\s*u\^2", fin),
        "Área do die / core (µm²)": f"{fmt(g('finish__design__die__area'), digits=1)} / "
        f"{fmt(g('finish__design__core__area'), digits=1)}",
        "Utilização": fmt(g("finish__design__instance__utilization__stdcell"), 100, 1, " %")
        if js else find(r"Design area\s+[\d.]+\s*u\^2\s+([\d.]+)%", fin),
        "Células após síntese (Yosys)": find(r"^\s*(\d+)\s+\S+\s+\d+\s+\S+\s+cells\s*$", synth)
        if "cells" in synth else find(r"Number of cells:\s*(\d+)", synth),
        "Células no layout (sem fill/tap)": f"{cells - taps} ({regs} flip-flops)"
        if cells is not None else "?",
        "WNS / TNS setup (ns)": f"{fmt(g('finish__timing__setup__ws'), digits=3)} / "
        f"{fmt(g('finish__timing__setup__tns'), digits=0)}"
        if js else find(r"^wns\s+(?:max\s+)?(-?[\d.]+)", fin),
        "Pior slack de hold (ns)": fmt(hold, digits=3),
        "Pior slack de removal do reset (ns)": fmt(removal, digits=3),
        "DRC / antena": f"{drc if drc is not None else '?'} / {ant if ant is not None else '?'}",
        "Potência total (mW)": fmt(g("finish__power__total"), 1e3)
        if js else find(r"^Total\s+\S+\s+\S+\s+\S+\s+(\S+)", fin),
        "Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B (ns)": f"{period('CLK_A')} / {period('CLK_B')}",
        "Relatório": str(rep / "6_finish.rpt") if fin else "(não encontrado)",
    }


def main():
    if len(sys.argv) < 4:
        print(__doc__)
        sys.exit(1)
    work, nick, plats = sys.argv[1], sys.argv[2], sys.argv[3:]
    data = {p: metrics(work, nick, p) for p in plats}
    keys = list(next(iter(data.values())).keys())

    print("# Comparação entre plataformas\n")
    print("| Métrica | " + " | ".join(plats) + " |")
    print("|---|" + "---|" * len(plats))
    for k in keys:
        print(f"| {k} | " + " | ".join(data[p][k] for p in plats) + " |")
    print("\n> Valores extraídos automaticamente de `logs/<plataforma>/"
          f"{nick}/base/6_report.json` e `5_2_route.json`; confira nos relatórios do ORFS.")


if __name__ == "__main__":
    main()
