# Layout — prints das etapas da síntese física com legenda

Tarefa: **OpenROAD na 2ª plataforma (Sky130HD)**, prints legendados do layout · feita em 07/12/2026, prints refeitos em 11/12/2026
Base: rodada oficial de 10/12, com a FSM refatorada (imagem Docker do ORFS `openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253`, ver [`sintese_fisica.md`](sintese_fisica.md)) · Vista: GUI do OpenROAD em modo offscreen

Este documento reúne os prints pedidos na seção 5.2 do relatório (floorplan, placement, CTS e roteamento), nas duas plataformas, e um print extra com a posição dos sincronizadores. Os prints ficam em `docs/img/`.

## Como reproduzir

Os `.odb` de cada etapa não estão no repositório (`.gitignore`), então é preciso rodar o fluxo antes:

```bash
docker run --rm -it -u $(id -u):$(id -g) -v "$PWD":/work -w /work \
  openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253 bash
# dentro do container:
source /OpenROAD-flow-scripts/env.sh
export ORFS_DIR=/OpenROAD-flow-scripts
make -f Makefile.physical both                  # gera os .odb das duas plataformas
export QT_QPA_PLATFORM=offscreen                # GUI sem tela
img() {  # plataforma .odb vista [recorte em µm]
  RES_DIR=SinteseFisica/results/$1/handshake/base ODB=$2 VIEW=$3 AREA="$4" \
  OUT=docs/img/layout_$1_$3.png openroad -no_splash -gui -exit scripts/layout_images.tcl
}
for p in nangate45 sky130hd; do
  img $p 2_floorplan.odb floorplan
  img $p 3_place.odb     placement
  img $p 6_final.odb     clocks
  img $p 6_final.odb     routing
done
img nangate45 6_final.odb sync "44 8 82 20"
img sky130hd  6_final.odb sync
```

O `scripts/layout_images.tcl` usa as mesmas configurações de vista do `save_images.tcl` do ORFS (o que gera os `final_*.webp`), mas salva uma etapa por vez e destaca os domínios de clock e os sincronizadores. Depois, as imagens foram reduzidas para 64 cores (`magick <png> -dither None -colors 64 PNG8:<png>`), só para diminuir o tamanho dos arquivos.

## Índice

| Item da seção 5.2 | Nangate45 | Sky130HD | Etapa (`.odb`) |
|---|---|---|---|
| floorplan | [`layout_nangate45_floorplan.png`](img/layout_nangate45_floorplan.png) | [`layout_sky130hd_floorplan.png`](img/layout_sky130hd_floorplan.png) | `2_floorplan.odb` |
| placement | [`layout_nangate45_placement.png`](img/layout_nangate45_placement.png) | [`layout_sky130hd_placement.png`](img/layout_sky130hd_placement.png) | `3_place.odb` |
| CTS (árvores de clock) | [`layout_nangate45_clocks.png`](img/layout_nangate45_clocks.png) | [`layout_sky130hd_clocks.png`](img/layout_sky130hd_clocks.png) | `6_final.odb` |
| roteamento | [`layout_nangate45_routing.png`](img/layout_nangate45_routing.png) | [`layout_sky130hd_routing.png`](img/layout_sky130hd_routing.png) | `6_final.odb` |
| sincronizadores (extra) | [`layout_nangate45_sync.png`](img/layout_nangate45_sync.png) | [`layout_sky130hd_sync.png`](img/layout_sky130hd_sync.png) | `6_final.odb` |

As árvores de clock aparecem no layout final porque é nele que os fios de clock já estão roteados; os buffers são os mesmos inseridos no CTS. Nas imagens, o contorno externo é o die e o interno é o core. Os pinos seguem o `io_constraints.tcl`: domínio A (`CLK_A`, `DATA_IN`, `IN_VALID`, `IN_READY`) na esquerda, domínio B (`CLK_B`, `DATA_OUT`, `OUT_*`, `RX_DONE`) na direita e `RESET_N` embaixo.

## Floorplan

![Nangate45: floorplan](img/layout_nangate45_floorplan.png)

_Nangate45, floorplan. Die de 113,5 µm de lado e core de 108,6 µm (`CORE_UTILIZATION` 40 %, razão de aspecto 1). As linhas horizontais finas são os trilhos de alimentação em metal1, nas bordas das 77 linhas de células (1,4 µm de altura). As faixas verticais (metal4, passo de 56 µm) e horizontais largas (metal7, passo de 30 µm) formam a malha de VDD/VSS._

![Sky130HD: floorplan](img/layout_sky130hd_floorplan.png)

_Sky130HD, floorplan. Die de 252,3 µm de lado e core de 247,7 µm (`CORE_UTILIZATION` 35 %). Trilhos em met1 nas 91 linhas de células (2,72 µm), malha em met4 (verticais) e met5 (horizontais), com passo de cerca de 27 µm. Os traços cinza curtos e regulares são as tapcells (ligação do poço e do substrato), exigidas nessa tecnologia._

## Placement

![Nangate45: placement](img/layout_nangate45_placement.png)

_Nangate45, placement (antes do CTS). Com `PLACE_DENSITY` 0,60, as células se espalham na largura toda do core, mas sobra uma faixa livre em cima e embaixo. Os pinos do domínio A estão na esquerda, os do domínio B na direita e `RESET_N` embaixo._

![Sky130HD: placement](img/layout_sky130hd_placement.png)

_Sky130HD, placement. Com `PLACE_DENSITY` 0,55, as células ocupam uma faixa no meio do core, com sobra livre em cima e embaixo. O Sender (domínio A) fica à esquerda, perto dos pinos de entrada, e o Receiver (domínio B) à direita, perto dos pinos de saída (a divisão aparece nas árvores de clock, abaixo)._

## CTS — árvores de clock

![Nangate45: árvores de clock](img/layout_nangate45_clocks.png)

_Nangate45, árvores de clock roteadas. Em amarelo/verde-claro, a árvore de `CLK_A`, que entra pela esquerda; em vermelho, a de `CLK_B`, que entra pela direita. Os tons variam com a camada de metal. Cada árvore ocupa uma metade do layout: a do domínio A cobre o Sender e a do domínio B cobre o Receiver. São 84 buffers na árvore (44 em CLK_A e 40 em CLK_B) e mais 55 cargas de balanceamento (ver [`sintese_fisica.md`](sintese_fisica.md))._

![Sky130HD: árvores de clock](img/layout_sky130hd_clocks.png)

_Sky130HD, árvores de clock roteadas, com as mesmas cores. `CLK_A` (amarelo) cobre o bloco do Sender e `CLK_B` (vermelho) o do Receiver. São 54 buffers na árvore (29 + 25) e mais 40 cargas de balanceamento (24 + 16)._

## Roteamento

![Nangate45: roteamento](img/layout_nangate45_routing.png)

_Nangate45, layout final roteado, sem a malha de alimentação e sem as fill cells. Cada cor é uma camada de metal. DRC 0 e antena 0._

![Sky130HD: roteamento](img/layout_sky130hd_routing.png)

_Sky130HD, layout final roteado, sem a malha de alimentação e sem as fill cells. As linhas tracejadas verticais são as colunas de tapcells. DRC 0 e antena 0._

## Sincronizadores (extra)

![Nangate45: sincronizadores](img/layout_nangate45_sync.png)

_Nangate45, recorte de x = 44–82 µm e y = 8–20 µm do layout final. FF1 e FF2 de cada cadeia: `u_req_sync` em amarelo, `u_ack_sync` em vermelho, `u_rst_sync_a` em verde e `u_rst_sync_b` em magenta. Os quatro `BUF_X1` de hold, em verde-escuro, ficam a poucos µm do FF2 da sua cadeia: `hold102` (`u_req_sync`), `hold105` (`u_ack_sync`), `hold104` (`u_rst_sync_a`) e `hold103` (`u_rst_sync_b`). Nas cadeias de reset, o destaque inclui também a célula de constante 1 (`LOGIC1_X1`) que alimenta o D do FF1. Distâncias entre FF1 e FF2 de 3,7 a 6,8 µm (ver [`sintese_fisica.md`](sintese_fisica.md))._

![Sky130HD: sincronizadores](img/layout_sky130hd_sync.png)

_Sky130HD, layout final inteiro, com as mesmas cores. FF1 e FF2 de cada cadeia ficaram a no máximo 2 linhas de distância (4,6 a 13,3 µm), ligados direto, sem buffer. Nas cadeias de reset, o destaque inclui a célula de constante 1 (`conb_1`)._

Nas duas plataformas, os sincronizadores ficaram perto do meio do layout na horizontal, na fronteira entre a região do Sender e a do Receiver, onde REQ e ACK cruzam de domínio, e na direção do pino `RESET_N`, no centro da borda de baixo (x = 55 µm na Nangate45, 125 µm na Sky130HD). Na Nangate45, os quatro ficaram juntos entre x ≈ 51 e 80 µm, a menos de 19 µm da borda de baixo. Na Sky130HD, também ficaram juntos (x ≈ 120–145 µm): os de reset mais abaixo (y ≈ 43–49 µm) e os de REQ e ACK logo acima (y ≈ 57–65 µm).
