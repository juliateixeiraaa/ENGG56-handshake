#!/usr/bin/env python3
"""Confere, no DEF final, se FF1 e FF2 de cada sincronizador ficaram próximos
e se a saída do FF1 vai direto (ou só por um buffer) para o FF2.

Uso: python3 scripts/sync_placement.py <6_final.def>

Substitui a inspeção visual na GUI (etapa 6 do checklist do OpenROAD).
"""
import re
import sys

CHAINS = [
    ("u_receiver.u_req_sync", "sync_ff", "REQ -> CLK_B"),
    ("u_sender.u_ack_sync", "sync_ff", "ACK -> CLK_A"),
    ("u_rst_sync_a", "rst_ff", "reset CLK_A"),
    ("u_rst_sync_b", "rst_ff", "reset CLK_B"),
]


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        sys.exit(1)
    text = open(sys.argv[1]).read()
    dbu = int(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))
    die = re.search(r"DIEAREA \( (\d+) (\d+) \) \( (\d+) (\d+) \)", text)
    die_w = (int(die.group(3)) - int(die.group(1))) / dbu
    row_h = None
    m = re.search(r"^SITE\s|^ROW \S+ \S+ \d+ (\d+).*\n^ROW \S+ \S+ \d+ (\d+)", text, re.M)
    if m and m.group(2):
        row_h = abs(int(m.group(2)) - int(m.group(1))) / dbu

    comps = {}
    for name, cell, x, y in re.findall(
        r"^\s+- (\S+) (\S+) .*?PLACED \( (-?\d+) (-?\d+) \)", text, re.M
    ):
        comps[name.replace("\\", "")] = (cell, int(x) / dbu, int(y) / dbu)

    nets_txt = text[text.index("\nNETS"):]
    nets = []
    for blk in re.split(r"\n\s+- ", nets_txt)[1:]:
        conns = re.findall(r"\( (\S+) (\S+) \)", blk.split(" + ")[0] + " ")
        nets.append([(c.replace("\\", ""), p) for c, p in conns])

    def find_comp(prefix):
        return next(n for n in comps if n.startswith(prefix) and comps[n][0].startswith(("DFF", "sky130_fd_sc_hd__df")))

    def driven_by(inst, pin):
        for net in nets:
            if (inst, pin) in net:
                return net
        return []

    print(f"Die: {die_w:.2f} µm de lado" + (f", altura de linha {row_h:.2f} µm" if row_h else ""))
    print()
    print("| Cadeia | FF1 (x, y µm) | FF2 (x, y µm) | Distância Manhattan (µm) | FF1.Q → FF2.D |")
    print("|---|---|---|---|---|")
    ok = True
    for mod, reg, label in CHAINS:
        ff1 = find_comp(f"{mod}.{reg}[0]")
        ff2 = find_comp(f"{mod}.{reg}[1]")
        _, x1, y1 = comps[ff1]
        _, x2, y2 = comps[ff2]
        dist = abs(x1 - x2) + abs(y1 - y2)
        # caminho FF1.Q -> FF2.D: direto ou através de buffers de 1 entrada
        q_pins = ("Q",)
        net = next((n for p in q_pins for n in [driven_by(ff1, p)] if n), [])
        path, hops = "?", []
        for _ in range(4):
            sinks = [(c, p) for c, p in net if c != ff1 and (c, p) not in hops]
            if (ff2, "D") in net:
                path = "direto" if not hops else "via " + ", ".join(
                    f"{c} ({comps[c][0]})" for c, _ in hops)
                break
            if len(sinks) == 1 and sinks[0][0] in comps and not comps[sinks[0][0]][0].startswith("DFF"):
                hops.append(sinks[0])
                out = next((n for n in nets if any(c == sinks[0][0] and p in ("Z", "X") for c, p in n)), [])
                net = out
            else:
                break
        fanout = len([1 for c, p in driven_by(ff1, "Q") if c != ff1])
        if path == "?" or fanout != 1:
            ok = False
        print(f"| {label} | ({x1:.2f}, {y1:.2f}) | ({x2:.2f}, {y2:.2f}) | {dist:.2f} | {path}; fanout de FF1.Q = {fanout} |")
    print()
    print("Resultado:", "OK, cada FF1 alimenta só o seu FF2" if ok else "conferir à mão")


if __name__ == "__main__":
    main()
