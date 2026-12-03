#!/usr/bin/env python3
"""
cdc_scan.py — lista os caminhos flip-flop -> flip-flop que cruzam de domínio
de clock numa netlist achatada (Yosys + biblioteca .lib).

Uso:  python3 scripts/cdc_scan.py <netlist.v> <biblioteca.lib>

Para cada flip-flop, segue para trás a lógica combinacional que alimenta os
pinos de dados e de set/reset assíncrono até achar outros flip-flops ou
portas. Quando o flip-flop de origem tem clock diferente do de destino, o
caminho é um cruzamento (CDC). A saída agrupa os caminhos por registrador do
RTL (índices de bit trocados por [*]).

Serve para conferir que as exceções do handshake.sdc cobrem TODOS os
cruzamentos e só eles (ver docs/sdc_cdc.md).
"""
import re
import sys
from collections import defaultdict


def block_end(text, start):
    """Índice logo depois da '}' que fecha o bloco aberto antes de start."""
    depth, i = 1, start
    while depth and i < len(text):
        depth += (text[i] == "{") - (text[i] == "}")
        i += 1
    return i


def read_liberty(path):
    """Devolve {célula: (pinos de saída, pino de clock ou None)}."""
    text = open(path, encoding="utf-8", errors="replace").read()
    cells = {}
    for m in re.finditer(r'\bcell\s*\(\s*"?([\w$]+)"?\s*\)\s*\{', text):
        body = text[m.end():block_end(text, m.end())]
        outs, clock = set(), None
        for pm in re.finditer(r'(?<![\w_])pin\s*\(\s*"?(\w+)"?\s*\)\s*\{', body):
            pbody = body[pm.end():block_end(body, pm.end())]
            # só os atributos do próprio pino: apaga os grupos internos
            head, prev = pbody, None
            while head != prev:
                prev, head = head, re.sub(r"\{[^{}]*\}", "", head)
            if re.search(r'\bdirection\s*:\s*"?output', head):
                outs.add(pm.group(1))
            if re.search(r'\bclock\s*:\s*"?true', head):
                clock = pm.group(1)
        is_seq = re.search(r"\b(ff|latch)\s*\(", body) is not None
        cells[m.group(1)] = (outs, clock if is_seq else None)
    return cells


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    netlist, lib = sys.argv[1], sys.argv[2]
    libcells = read_liberty(lib)
    src = open(netlist).read()

    inst_re = re.compile(r"^\s+([\w$]+)\s+(\\\S+\s|[\w$]+)\s*\((.*?)\);", re.S | re.M)
    pin_re = re.compile(r"\.(\w+)\(([^()]*)\)")

    cells, driver = [], {}
    for m in inst_re.finditer(src):
        typ = m.group(1)
        if typ not in libcells:
            continue
        name = m.group(2).strip().lstrip("\\")
        pins = {p: n.strip() for p, n in pin_re.findall(m.group(3))}
        outs, _ = libcells[typ]
        idx = len(cells)
        cells.append((typ, name, pins))
        for p, n in pins.items():
            if p in outs:
                driver[n] = idx

    alias = {a.strip(): b.strip() for a, b in
             re.findall(r"assign\s+(\S+(?:\s\[\d+\])?)\s*=\s*(\S+(?:\s\[\d+\])?)\s*;", src)}

    def resolve(n):
        seen = set()
        while n in alias and n not in seen:
            seen.add(n)
            n = alias[n]
        return n

    def clock_pin(idx):
        return libcells[cells[idx][0]][1]

    def clock_of(idx):
        return resolve(cells[idx][2].get(clock_pin(idx), "?"))

    def sources(net, seen):
        net = resolve(net)
        if net in seen:
            return set()
        seen.add(net)
        if net not in driver:
            return set()  # porta de entrada ou constante
        idx = driver[net]
        if clock_pin(idx):
            return {idx}
        typ, _, pins = cells[idx]
        out = set()
        for p, n in pins.items():
            if p not in libcells[typ][0]:
                out |= sources(n, seen)
        return out

    group = lambda s: re.sub(r"\[\d+\]", "[*]", s.split("$")[0])
    cross = defaultdict(lambda: defaultdict(int))
    n_ff = 0
    for idx, (typ, name, pins) in enumerate(cells):
        ck = clock_pin(idx)
        if not ck:
            continue
        n_ff += 1
        dst_clk = clock_of(idx)
        for p, n in pins.items():
            if p == ck or p in libcells[typ][0]:
                continue
            for s in sources(n, set()):
                if clock_of(s) != dst_clk:
                    cross[(clock_of(s), dst_clk)][(group(cells[s][1]), group(name), p)] += 1

    print(f"{n_ff} flip-flops analisados")
    if not cross:
        print("Nenhum caminho entre domínios.")
    for (a, b), paths in sorted(cross.items()):
        print(f"{a} -> {b}: {sum(paths.values())} caminhos")
        for (s, d, p), n in sorted(paths.items()):
            print(f"  {n:4d}x  {s}  ->  {d}  (pino {p})")


if __name__ == "__main__":
    main()
