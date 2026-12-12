# Síntese física (OpenROAD): Nangate45 e Sky130HD

Tarefa: **OpenROAD nas duas plataformas: floorplan → place → CTS → GRT → route → finish** · rodada de 10/12/2026 sobre a branch `refatora-fsm` (c58dab2, FSMs refatoradas), resultados no PR #20
Ferramenta: a mesma imagem Docker oficial do ORFS da rodada de 03/12 (`openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253`, Yosys 0.68+post), com o SDC do PR #13 sem mudanças. A VM ASIC estava inacessível; a imagem é mais nova que a da VM, então área, slack e número de células podem sair um pouco diferentes lá.

Esta rodada substitui a de 03/12 (RTL da `main` 07e77d6, aprovada pelo grupo como oficial naquele dia). A refatoração não mudou o comportamento: as simulações da `main` e da `refatora-fsm` são idênticas, e a netlist continua com 563 flip-flops e os mesmos 3 cruzamentos de domínio. Em relação a 03/12, área e slack de setup mudam menos de 2 %; o pior slack mínimo do ORFS (`timing__hold__ws`, que junta hold e removal do reset) muda mais (Nangate45: +0,003 → +0,001 ns; Sky130HD: +0,248 → +0,182 ns). As diferenças vêm da síntese (1912 → 1908 células na Nangate45 e 1010 → 1015 na Sky130HD) e, depois dela, de placement, CTS e reparo de timing diferentes.

O LEC dá `IDENTICAL` depois do resizer (`4_rsz_lec_check.log`) e no layout final (`6_final_lec_check.log`). Ele compara netlists da mesma rodada (antes × depois do resizer no `4_rsz`, e síntese × layout final no `6_final`), então mostra que o layout não mudou a função da netlist sintetizada; não compara o RTL refatorado com o anterior.

## Como reproduzir

```bash
docker run --rm -it -u $(id -u):$(id -g) -v "$PWD":/work -w /work \
  openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253 bash
# dentro do container:
source /OpenROAD-flow-scripts/env.sh
export ORFS_DIR=/OpenROAD-flow-scripts
make -f Makefile.physical both          # finish nas duas plataformas
make -f Makefile.physical sta_cdc       # e PLATFORM=sky130hd
make -f Makefile.physical sta_signoff   # e PLATFORM=sky130hd
make -f Makefile.physical sync_place    # e PLATFORM=sky130hd
make -f Makefile.physical compare       # -> docs/comparacao_plataformas.md
```

## O que está no repositório

| Caminho | Conteúdo |
|---|---|
| `SinteseFisica/reports/<plataforma>/handshake/base/` | relatórios de cada etapa (`2_floorplan_final.rpt` … `6_finish.rpt`), `cdc_sta.rpt`, `sta_signoff.rpt` e as imagens `final_*.webp` / `cts_*.webp` do layout |
| `SinteseFisica/logs/<plataforma>/handshake/base/` | logs e métricas (`*.json`) de cada etapa |
| `SinteseFisica/results/<plataforma>/handshake/base/6_final.gds` | layout final |
| `SinteseLogica/cdc_<plataforma>.txt` | os 3 cruzamentos de domínio encontrados na netlist (iguais nas duas plataformas: 1 `req` + 256 `tx_data` de CLK_A→CLK_B e 1 `ack` de CLK_B→CLK_A) |
| `docs/comparacao_plataformas.md` | tabela gerada por `make -f Makefile.physical compare` |

O resto de `results/` (`.odb`, `.def`, `.spef`, netlists intermediárias) fica fora pelo `.gitignore`; é regenerado pelo fluxo.

## Resultados (Nangate45)

| Nangate45 | Valor |
|---|---|
| Área das células (µm²) | 4883,8 |
| Área do die / core (µm²) | 12884,5 / 11777,1 |
| Utilização | 41,5 % |
| Células (sem fill/tap) | 1958 (563 flip-flops) |
| WNS / TNS setup (ns) | +2,807 / 0 |
| Pior slack de hold (ns) | +0,001 |
| Pior slack de removal do reset (ns) | +0,011 |
| DRC / antena | 0 / 0 |
| Potência total | 1,45 mW |
| Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B | 1,19 / 2,31 ns |
| Skew de clock, CLK_A / CLK_B | 0,003 / 0,003 ns |
| Árvore de clock (CTS) | 84 buffers (44 em CLK_A + 40 em CLK_B) + 55 cargas de balanceamento (`clkload*`) |

Na árvore de clock, os buffers vêm do `CTS-0018` e as cargas do `CTS-0207` (“Dummy loads inserted”) do `4_1_cts.log`. As contagens `class:clock_buffer` / `clock_inverter` do `6_report.json` (129 + 10) classificam pelo tipo de célula e misturam os buffers da árvore com as `clkload*`, cargas que o CTS acrescenta para balancear o atraso e que têm só a entrada ligada. Na Sky130HD: 54 buffers (29 + 25) + 40 cargas (24 + 16), skew de 0,013 / 0,006 ns. O skew é a diferença entre a latência de clock da origem e a do destino no pior caminho; o `setup skew` do `report_clock_skew` (0,103 / 0,113 ns) também soma os 0,100 ns de `set_clock_uncertainty` do SDC.

Os números da Sky130HD estão em [`comparacao_plataformas.md`](comparacao_plataformas.md): 24384,6 µm² de células, die de 63675,5 µm², utilização de 39,7 %, 1126 células, WNS +6,323 ns, hold +0,247 ns, removal do reset +0,182 ns e 3,91 mW.

O período mínimo vem do `report_clock_min_period` do ORFS (período − pior slack de setup de cada clock). Não é a fmax da lógica interna, porque o pior caminho de cada clock pode ser uma saída, e aí entra o `set_output_delay` de 20 % do período:

| Clock | Nangate45: caminho que limita | Sky130HD: caminho que limita |
|---|---|---|
| CLK_A | `u_rst_sync_a.rst_ff[1]` → AND2 → saída `IN_READY` (4,0 − 2,81 = 1,19 ns) | o mesmo caminho: `u_rst_sync_a.rst_ff[1]` → buffer (fanout 33) → AND2 → saída `IN_READY` (10,0 − 6,32 = 3,68 ns) |
| CLK_B | `u_receiver.rd_cnt[1]` → 4 buffers de fanout → 4 `MUX2_X1` → saída `DATA_OUT[10]` (5,7 − 3,39 = 2,31 ns) | `u_receiver.rd_cnt[0]` → 2 buffers de fanout → 2 `mux4` → saída `DATA_OUT[12]` (14,3 − 7,97 = 6,33 ns) |

Nos dois clocks o limite é uma saída combinacional. `IN_READY` é o reset sincronizado do domínio A combinado com o estado do Sender, e `DATA_OUT` é a leitura da memória pelo mux 16:1 endereçado por `rd_cnt`. No `DATA_OUT`, quase metade do atraso está nos buffers que distribuem `rd_cnt` para os muxes de leitura (fanout de até 41 por buffer) (0,52 de 1,07 ns na Nangate45 e 1,24 de 3,37 ns na Sky130HD). Na rodada de 03/12, o CLK_A da Sky130HD era limitado por um caminho interno (`tx_cnt[0]` → `tx_data[4]`, 3,57 ns); com a refatoração, o caminho interno ganhou folga e a saída `IN_READY` passou a ser a pior. O pior caminho interno registrador → registrador fica com 3,18 ns de slack no CLK_A da Nangate45 (`u_sender.tx_cnt[0]` → `u_sender.tx_data[10]`).

Sem os caminhos de E/S, o período mínimo da lógica interna (`report_clock_min_period` sem `-include_port_paths`, seção 6 do `sta_signoff.rpt`) é 0,82 / 0,78 ns na Nangate45 e 2,67 / 2,36 ns na Sky130HD (CLK_A / CLK_B).

As duas plataformas lado a lado estão em [`comparacao_plataformas.md`](comparacao_plataformas.md).

## Checklist da rodada

- **Períodos lidos do `config.mk`:** sim. A Sky130HD rodou com 10,0 / 14,3 ns, valores que só existem no `config.mk` (o SDC tem 4,0 / 5,7 como padrão).
- **LEC:** `IDENTICAL` depois do resizer e no layout final, nas duas plataformas (netlist sintetizada × netlist do layout, na mesma rodada).
- **Comparação com o Exemplo:** DRC 0, antena 0, TNS 0 e `6_final.gds` gerado, como na rodada de referência do contador.
- **Recovery/removal dos resets sincronizados:** o `6_finish.rpt` tem as checagens de recovery e removal contra CLK_A e CLK_B, e o timing fecha. Na Nangate45, o pior removal (+0,01 ns, `u_rst_sync_b.rst_ff[1]` → reset de `u_receiver.u_req_sync.sync_ff[1]`) passa por uma cadeia de 11 buffers de hold (`hold81`–`hold91`) que o reparo de hold inseriu.
- **STA de signoff** (`make -f Makefile.physical sta_signoff`, `sta_signoff.rpt`): `check_setup -verbose` só aponta `RESET_N` sem `set_input_delay`, que é intencional (`set_false_path`); nenhuma violação de slew, capacitância ou fanout (pior folga de slew 0,07 ns na Nangate45 e 0,28 ns na Sky130HD); setup, hold e E/S batem com o `6_finish.rpt`.
- **FF1 e FF2 de cada sincronizador próximos e sem lógica entre eles:** conferido no DEF final com `make -f Makefile.physical sync_place` (`scripts/sync_placement.py`), em vez de pela GUI. Resultado abaixo.

### Posição dos sincronizadores no layout

Nangate45 (die de 113,5 µm de lado, linha de 1,4 µm):

| Cadeia | FF1 (x, y µm) | FF2 (x, y µm) | Distância Manhattan (µm) | FF1.Q → FF2.D |
|---|---|---|---|---|
| REQ → CLK_B | (67,45; 14,00) | (74,29; 14,00) | 6,84 | via `hold102` (BUF_X1); fanout 1 |
| ACK → CLK_A | (51,11; 14,00) | (53,39; 15,40) | 3,68 | via `hold105` (BUF_X1); fanout 1 |
| reset CLK_A | (57,76; 12,60) | (61,56; 12,60) | 3,80 | via `hold104` (BUF_X1); fanout 1 |
| reset CLK_B | (62,13; 11,20) | (66,69; 11,20) | 4,56 | via `hold103` (BUF_X1); fanout 1 |

Sky130HD (die de 252,3 µm de lado, linha de 2,72 µm):

| Cadeia | FF1 (x, y µm) | FF2 (x, y µm) | Distância Manhattan (µm) | FF1.Q → FF2.D |
|---|---|---|---|---|
| REQ → CLK_B | (135,70; 57,12) | (144,90; 59,84) | 11,92 | direto; fanout 1 |
| ACK → CLK_A | (131,10; 65,28) | (138,46; 62,56) | 10,08 | direto; fanout 1 |
| reset CLK_A | (120,06; 43,52) | (127,88; 48,96) | 13,26 | direto; fanout 1 |
| reset CLK_B | (138,92; 46,24) | (140,76; 48,96) | 4,56 | direto; fanout 1 |

Em cada cadeia, o FF2 ficou a no máximo 2 linhas e 13,3 µm do FF1 (cerca de 6 % do lado do die, no máximo), e a saída do FF1 vai só para o FF2: nenhuma porta lógica entre eles. Na Nangate45 o reparo de hold pôs um `BUF_X1` em cada uma das quatro cadeias (0,02 ns, ver `6_finish.rpt` e `cdc_sta.rpt`). Esse buffer não muda a função (continua sendo um fio com atraso) e quase não consome o tempo de resolução da metaestabilidade: no caminho `u_ack_sync.sync_ff[0] → sync_ff[1]` sobram 3,745 ns de slack num período de 4,0 ns (9,440 ns em 10,0 ns na Sky130HD).

### Pontos de atenção

- O pior slack de hold da Nangate45 é +0,001 ns (`u_sender.tx_cnt[3]` → `u_sender.state[3]`, CLK_A): fecha, mas com pouca folga. Uma rodada na VM (versão mais antiga do ORFS) pode dar um valor um pouco diferente.
- O pior caminho do grupo `asynchronous` da Nangate45 é um removal com +0,011 ns de folga (`u_rst_sync_b.rst_ff[1]` → reset de `u_receiver.u_req_sync.sync_ff[1]`, contra CLK_B). Também fecha, com pouca margem, e vale o mesmo cuidado numa rodada na VM.
