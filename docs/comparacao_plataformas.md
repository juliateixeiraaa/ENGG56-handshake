# Comparação entre plataformas

| Métrica | nangate45 | sky130hd |
|---|---|---|
| Área das células (µm²) | 4884,3 | 24418,4 |
| Área do die / core (µm²) | 12891,3 / 11797,6 | 63665,4 / 61370,1 |
| Utilização | 41,4 % | 39,8 % |
| Células após síntese (Yosys) | 1912 | 1010 |
| Células no layout (sem fill/tap) | 1962 (563 flip-flops) | 1120 (563 flip-flops) |
| WNS / TNS setup (ns) | 2,810 / 0 | 6,428 / 0 |
| Pior slack hold (ns) | 0,003 | 0,248 |
| DRC / antena | 0 / 0 | 0 / 0 |
| Potência total (mW) | 1,44 | 3,99 |
| Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B (ns) | 1,19 / 2,21 | 3,57 / 6,34 |
| Relatório | SinteseFisica/reports/nangate45/handshake/base/6_finish.rpt | SinteseFisica/reports/sky130hd/handshake/base/6_finish.rpt |

> Valores extraídos automaticamente de `logs/<plataforma>/handshake/base/6_report.json` e `5_2_route.json`; confira nos relatórios do ORFS.
