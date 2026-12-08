# Síntese física (OpenROAD): Nangate45 e Sky130HD

Tarefa: **OpenROAD Nangate45: floorplan → place → CTS → GRT → route → finish** · rodada oficial de 03/12/2026, registrada em 06/12/2026
Ferramenta: imagem Docker oficial do ORFS (`openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253`, Yosys 0.68+post), com o SDC do PR #13. A VM ASIC estava inacessível; a imagem é mais nova que a da VM, então área, slack e número de células podem sair um pouco diferentes lá. Júlia e Amanda aprovaram esta rodada como a oficial (card no Notion, 03/12).

## Como reproduzir

```bash
docker run --rm -it -u $(id -u):$(id -g) -v "$PWD":/work -w /work \
  openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253 bash
# dentro do container:
source /OpenROAD-flow-scripts/env.sh
export ORFS_DIR=/OpenROAD-flow-scripts
make -f Makefile.physical both          # finish nas duas plataformas
make -f Makefile.physical sta_cdc       # e PLATFORM=sky130hd
make -f Makefile.physical sync_place    # e PLATFORM=sky130hd
make -f Makefile.physical compare       # -> docs/comparacao_plataformas.md
```

## O que está no repositório

| Caminho | Conteúdo |
|---|---|
| `SinteseFisica/reports/<plataforma>/handshake/base/` | relatórios de cada etapa (`2_floorplan_final.rpt` … `6_finish.rpt`), `cdc_sta.rpt` e as imagens `final_*.webp` / `cts_*.webp` do layout |
| `SinteseFisica/logs/<plataforma>/handshake/base/` | logs e métricas (`*.json`) de cada etapa |
| `SinteseFisica/results/<plataforma>/handshake/base/6_final.gds` | layout final |
| `SinteseLogica/cdc_<plataforma>.txt` | os 3 cruzamentos de domínio encontrados na netlist (iguais nas duas plataformas: 1 `req` + 256 `tx_data` de CLK_A→CLK_B e 1 `ack` de CLK_B→CLK_A) |
| `docs/comparacao_plataformas.md` | tabela gerada por `make -f Makefile.physical compare` |

O resto de `results/` (`.odb`, `.def`, `.spef`, netlists intermediárias) fica fora pelo `.gitignore`; é regenerado pelo fluxo.

## Resultados (Nangate45)

| Nangate45 | Valor |
|---|---|
| Área das células (µm²) | 4884,3 |
| Área do die / core (µm²) | 12891,3 / 11797,6 |
| Utilização | 41,4 % |
| Células (sem fill/tap) | 1962 (563 flip-flops) |
| WNS / TNS setup (ns) | +2,810 / 0 |
| Pior slack hold (ns) | +0,003 |
| DRC / antena | 0 / 0 |
| Potência total | 1,44 mW |
| Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B | 1,19 / 2,21 ns |
| Árvore de clock (CTS) | 85 buffers (44 em CLK_A + 41 em CLK_B) + 53 cargas de balanceamento (`clkload*`) |

Na árvore de clock, os números vêm do `CTS-0018` do `4_1_cts.log`. As contagens `class:clock_buffer` / `clock_inverter` do `6_report.json` (118 + 20) classificam pelo tipo de célula e misturam os buffers da árvore com as `clkload*`, cargas que o CTS acrescenta para balancear o atraso e que têm só a entrada ligada. Na Sky130HD: 55 buffers (29 + 26) + 46 cargas.

O período mínimo vem do `report_clock_min_period` do ORFS (período − pior slack de setup de cada clock). Não é a fmax da lógica interna, porque o pior caminho de cada clock pode ser uma saída, e aí entra o `set_output_delay` de 20 % do período:

| Clock | Nangate45: caminho que limita | Sky130HD: caminho que limita |
|---|---|---|
| CLK_A | `u_rst_sync_a.rst_ff[1]` → AND2 → saída `IN_READY` (4,0 − 2,81 = 1,19 ns) | interno, `u_sender.tx_cnt[0]` → `u_sender.tx_data[4]` (10,0 − 6,43 = 3,57 ns) |
| CLK_B | `u_receiver.rd_cnt[1]` → saída `DATA_OUT[10]` (5,7 − 3,49 = 2,21 ns) | `u_receiver.rd_cnt[0]` → saída `DATA_OUT[14]` (14,3 − 7,96 = 6,34 ns) |

As duas plataformas lado a lado estão em [`comparacao_plataformas.md`](comparacao_plataformas.md).

## Checklist da primeira rodada

- **Períodos lidos do `config.mk`:** sim. A Sky130HD rodou com 10,0 / 14,3 ns, valores que só existem no `config.mk` (o SDC tem 4,0 / 5,7 como padrão).
- **Comparação com o Exemplo:** DRC 0, antena 0, TNS 0 e `6_final.gds` gerado, como na rodada de referência do contador.
- **Recovery/removal dos resets sincronizados:** o `6_finish.rpt` tem as checagens de recovery e removal contra CLK_A e CLK_B, e o timing fecha. No CTS, o reparo de hold começou pelo pino de reset de `u_req_sync.sync_ff[0]` (−0,205 ns) e foi corrigido com buffers.
- **FF1 e FF2 de cada sincronizador próximos e sem lógica entre eles:** conferido no DEF final com `make -f Makefile.physical sync_place` (`scripts/sync_placement.py`), em vez de pela GUI. Resultado abaixo.

### Posição dos sincronizadores no layout

Nangate45 (die de 113,5 µm de lado, linha de 1,4 µm):

| Cadeia | FF1 (x, y µm) | FF2 (x, y µm) | Distância Manhattan (µm) | FF1.Q → FF2.D |
|---|---|---|---|---|
| REQ → CLK_B | (67,45; 11,20) | (72,01; 12,60) | 5,96 | via `hold104` (BUF_X1); fanout 1 |
| ACK → CLK_A | (54,15; 15,40) | (54,53; 16,80) | 1,78 | via `hold105` (BUF_X1); fanout 1 |
| reset CLK_A | (51,11; 14,00) | (49,02; 15,40) | 3,49 | via `hold106` (BUF_X1); fanout 1 |
| reset CLK_B | (60,99; 12,60) | (64,79; 12,60) | 3,80 | via `hold103` (BUF_X1); fanout 1 |

Sky130HD (die de 252,3 µm de lado, linha de 2,72 µm):

| Cadeia | FF1 (x, y µm) | FF2 (x, y µm) | Distância Manhattan (µm) | FF1.Q → FF2.D |
|---|---|---|---|---|
| REQ → CLK_B | (134,32; 187,68) | (143,52; 187,68) | 9,20 | direto; fanout 1 |
| ACK → CLK_A | (126,04; 206,72) | (129,72; 204,00) | 6,40 | direto; fanout 1 |
| reset CLK_A | (114,54; 59,84) | (117,30; 62,56) | 5,48 | direto; fanout 1 |
| reset CLK_B | (121,44; 97,92) | (126,96; 95,20) | 8,24 | direto; fanout 1 |

Em cada cadeia, o FF2 ficou a no máximo ~2 linhas e poucos µm do FF1 (menos de 6 % do lado do die), e a saída do FF1 vai só para o FF2: nenhuma porta lógica entre eles. Na Nangate45 o reparo de hold pôs um `BUF_X1` em cada uma das quatro cadeias (0,02 ns, ver `6_finish.rpt` e `cdc_sta.rpt`). Esse buffer não muda a função (continua sendo um fio com atraso) e quase não consome o tempo de resolução da metaestabilidade: no caminho `u_ack_sync.sync_ff[0] → sync_ff[1]` sobram 3,744 ns de slack num período de 4,0 ns.

### Pontos de atenção

- O pior slack de hold da Nangate45 é +0,003 ns: fecha, mas com pouca folga. Uma rodada na VM (versão mais antiga do ORFS) pode dar um valor um pouco diferente.
- O pior caminho do grupo `asynchronous` da Nangate45 é um removal com +0,01 ns de folga (`u_rst_sync_b.rst_ff[1]` → pino de reset de `u_receiver.state[2]`, contra CLK_B). Também fecha, com pouca margem, e vale o mesmo cuidado numa rodada na VM.
