# Comparação entre plataformas

| Métrica | nangate45 | sky130hd |
|---|---|---|
| Área das células (µm²) | 4883,8 | 24384,6 |
| Área do die / core (µm²) | 12884,5 / 11777,1 | 63675,5 / 61370,1 |
| Utilização | 41,5 % | 39,7 % |
| Células após síntese (Yosys) | 1908 | 1015 |
| Células no layout (sem fill/tap) | 1958 (563 flip-flops) | 1126 (563 flip-flops) |
| WNS / TNS setup (ns) | 2,807 / 0 | 6,323 / 0 |
| Pior slack de hold (ns) | 0,001 | 0,247 |
| Pior slack de removal do reset (ns) | 0,011 | 0,182 |
| DRC / antena | 0 / 0 | 0 / 0 |
| Potência total (mW) | 1,45 | 3,91 |
| Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B (ns) | 1,19 / 2,31 | 3,68 / 6,33 |
| Relatório | SinteseFisica/reports/nangate45/handshake/base/6_finish.rpt | SinteseFisica/reports/sky130hd/handshake/base/6_finish.rpt |

> Valores extraídos automaticamente de `logs/<plataforma>/handshake/base/6_report.json` e `5_2_route.json`; confira nos relatórios do ORFS.
