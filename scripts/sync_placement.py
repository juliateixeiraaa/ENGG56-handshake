#!/usr/bin/env python3
"""Confere, no DEF final, se FF1 e FF2 de cada sincronizador ficaram próximos
e se a saída do FF1 vai direto (ou só por um buffer) para o FF2.

Uso: python3 scripts/sync_placement.py <6_final.def>

Substitui a inspeção visual na GUI (etapa 6 do checklist do OpenROAD).
"""
import re
import sys

FF_CELLS = ("DFF", "sky130_fd_sc_hd__df")  # flip-flops da Nangate45 e da Sky130HD
BUF_OUT_PINS = ("Z", "X")                  # saída de buffer na Nangate45 (Z) e na Sky130HD (X)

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
    m = re.search(r"^ROW \S+ \S+ \d+ (\d+).*\n^ROW \S+ \S+ \d+ (\d+)", text, re.M)
    if m:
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

    def is_ff(inst):
        return comps[inst][0].startswith(FF_CELLS)

    def find_comp(prefix):
        return next(n for n in comps if n.startswith(prefix) and is_ff(n))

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
        # caminho FF1.Q -> FF2.D: direto ou através de buffers de 1 entrada.
        # Em cada trecho (FF1.Q e a saída de cada buffer) o único destino tem
        # que ser o próximo elemento da cadeia: fanout 1 do começo ao fim.
        driver, net = ff1, driven_by(ff1, "Q")
        path, hops, fanouts = "?", [], []
        for _ in range(4):
            sinks = [(c, p) for c, p in net if c != driver]
            fanouts.append(len(sinks))
            if sinks == [(ff2, "D")]:
                path = "direto" if not hops else "via " + ", ".join(
                    f"{c} ({comps[c][0]})" for c in hops)
                break
            if len(sinks) == 1 and sinks[0][0] in comps and not is_ff(sinks[0][0]):
                driver = sinks[0][0]
                hops.append(driver)
                net = next((n for n in nets if any(c == driver and p in BUF_OUT_PINS for c, p in n)), [])
            else:
                break
        fanout_ok = all(f == 1 for f in fanouts)
        if path == "?" or not fanout_ok:
            ok = False
        fan_txt = "fanout 1 em todos os trechos" if fanout_ok else f"fanout por trecho = {fanouts}"
        print(f"| {label} | ({x1:.2f}, {y1:.2f}) | ({x2:.2f}, {y2:.2f}) | {dist:.2f} | {path}; {fan_txt} |")
    print()
    print("Resultado:", "OK, cada FF1 alimenta só o seu FF2" if ok else "conferir à mão")


if __name__ == "__main__":
    main()
