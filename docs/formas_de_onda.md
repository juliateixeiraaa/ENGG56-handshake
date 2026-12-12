# Formas de onda — prints do GTKWave com legenda

Tarefa: **Capturar formas de onda: entrada, handshake REQ/ACK e leitura externa** · conferida em 02/12/2026
Base: `main` em `dcf4a55` (merge do PR #11) · Simulador: Icarus Verilog 12 · Ondas: GTKWave

Este documento reúne os prints das formas de onda do `tb_handshake_top`, um por aspecto pedido na seção 3.7 do relatório. Os prints ficam em `docs/img/`; na entrega final (12/12) eles vão para o Drive com as mesmas legendas.

## Como reproduzir

```bash
make -f Makefile.simulation sim                                    # gera Simulacao/tb_handshake_top.vcd
gtkwave Simulacao/tb_handshake_top.vcd scripts/<arquivo>.gtkw      # abre na janela de cada print
```

Todos os `.gtkw` usam os mesmos sinais do `scripts/ondas.gtkw`, só mudam a janela de tempo e os marcadores. Nas legendas, o marcador principal aparece como linha vermelha e os marcadores A–D como linhas tracejadas.

## Índice

| Item da seção 3.7 | Print | Cenário | `.gtkw` |
|---|---|---|---|
| liberação do reset | [`t1_reset.png`](img/t1_reset.png) | T1 | `scripts/t1_reset.gtkw` |
| (a) captura na entrada | [`t2_fluxo.png`](img/t2_fluxo.png) e [`t4_entrada.png`](img/t4_entrada.png) | T2 e T4 | `scripts/t2_fluxo.gtkw`, `scripts/t4_entrada.gtkw` |
| (b) handshake REQ/ACK com os sincronizadores | [`t2_handshake.png`](img/t2_handshake.png) | T2 | `scripts/t2_handshake.gtkw` |
| (c) leitura com `OUT_READY` inativo | [`t4_saida.png`](img/t4_saida.png) | T4 | `scripts/t4_saida.gtkw` |
| (d) `RX_DONE` e `OUT_DONE` | [`t2_fluxo.png`](img/t2_fluxo.png) e [`t4_saida.png`](img/t4_saida.png) | T2 e T4 | `scripts/t2_fluxo.gtkw`, `scripts/t4_saida.gtkw` |
| (e) reset no meio da transferência | [`t3_reset.png`](img/t3_reset.png) | T3 | `scripts/t3_reset.gtkw` |

Os prints do T3 e do T4 já estavam documentados em [`verificacao_reset_t3.md`](verificacao_reset_t3.md) e [`verificacao_esperas_t4.md`](verificacao_esperas_t4.md); aqui ficam só as legendas. Os três prints novos (T1 e T2) estão detalhados abaixo.

## T1 — liberação do reset em cada domínio (0 → 75 ns)

![T1: reset inicial e liberação síncrona](img/t1_reset.png)

_T1, reset inicial (CLK_A = 4,0 ns, CLK_B = 5,7 ns). Marcador C: `RESET_N` cai (0,5 ns) e os dois resets internos caem junto, sem esperar borda. Marcador vermelho: `RESET_N` sobe (23,91 ns), fora das bordas de clock. Marcador A: `reset_sender_n` e `IN_READY` sobem na 2ª borda de CLK_A (31,3 ns). Marcador B: `reset_receiver_n` sobe na 2ª borda de CLK_B (35,05 ns)._

| Tempo (ns) | Marcador | Evento |
|---|---|---|
| 0,5 | C | `RESET_N` cai; `reset_sender_n` e `reset_receiver_n` caem na mesma hora (assertion assíncrona) |
| 23,91 | vermelho | `RESET_N` sobe |
| 27,3 / 31,3 | A | 1ª e 2ª bordas de CLK_A: `reset_sender_n` sobe na 2ª; `IN_READY` sobe junto |
| 29,35 / 35,05 | B | 1ª e 2ª bordas de CLK_B: `reset_receiver_n` sobe na 2ª |
| 59,3 | | 1ª captura (`a500`) |

Antes do reset, `DATA_OUT` aparece como `xxxx`: a memória do Receiver não tem reset, e `DATA_OUT` só vale alguma coisa com `OUT_VALID = 1`.

## T2 — handshake REQ/ACK de 4 fases (110 → 235 ns)

![T2: primeiro handshake REQ/ACK](img/t2_handshake.png)

_T2, 1º handshake (palavra `a500`). Marcador A: `tx_data` recebe a palavra em `S_LOAD` (123,3 ns). Marcador vermelho: `req` sobe 1 ciclo de CLK_A depois (127,3 ns). Marcador B: `ack` sobe (143,35 ns), depois de `req` passar pelos 2 FFs (`req_s` em 137,65 ns); na mesma borda o Receiver grava a palavra. Marcador C: `req` cai (159,3 ns), depois de `ack` passar pelos 2 FFs (`ack_s` em 151,3 ns). Marcador D: `ack` cai (171,85 ns). O 2º handshake começa com `tx_data = a501` em 187,3 ns._

| Tempo (ns) | Marcador | Fase | Evento |
|---|---|---|---|
| 119,3 | | | 16ª captura; Sender vai para `S_LOAD` e `IN_READY` cai |
| 123,3 | A | | `tx_data = a500` (bundled-data: dado estável antes de `req`) |
| 127,3 | vermelho | 1 | `req` sobe |
| 137,65 | | | `req_s` sobe (2ª borda de CLK_B depois de `req`) |
| 143,35 | B | 2 | `ack` sobe; `mem[0] ← a500`; Receiver em `S_WAIT_REQ_LOW` |
| 151,3 | | | `ack_s` sobe (2ª borda de CLK_A depois de `ack`) |
| 159,3 | C | 3 | `req` cai |
| 166,15 | | | `req_s` cai |
| 171,85 | D | 4 | `ack` cai; `rx_cnt = 1` |
| 179,3 | | | `ack_s` cai |
| 183,3 | | | Sender vê `ack_s = 0`: `tx_cnt = 1` e volta para `S_LOAD` |
| 187,3 | | | `tx_data = a501` (só muda com `req = ack = 0`) |
| 191,3 | | | `req` sobe (2º handshake) |

O 1º handshake leva 64 ns, de `req` subir até o `req` da palavra seguinte. `DATA_OUT` mostra `a500` a partir de 143,35 ns porque é `mem[rd_cnt]`, mas `OUT_VALID` só sobe com o `RX_DONE`.

## T2 — captura, transferência e leitura externa (0 → 1235 ns)

![T2: fluxo completo sem esperas](img/t2_fluxo.png)

_T1 e T2 inteiros. Marcador A: 1ª captura (59,3 ns). Marcador B: 16ª captura (119,3 ns); as 16 palavras entram em 16 bordas seguidas de CLK_A. Marcador C: 1º `req` (127,3 ns); seguem 16 handshakes (`tx_data` de `a500` a `a50f`). Marcador vermelho: `RX_DONE` e `OUT_VALID` sobem na mesma borda (1078,15 ns). Marcador D: 16ª palavra aceita e `OUT_DONE` sobe (1175,05 ns). Depois, `IN_VALID = 1` com `DEAD` é ignorado (`IN_READY = 0`)._

| Tempo (ns) | Marcador | Evento |
|---|---|---|
| 59,3 → 119,3 | A → B | 16 capturas em 16 bordas seguidas de CLK_A (`IN_VALID = IN_READY = 1`) |
| 127,3 → 1078,15 | C → vermelho | 16 handshakes REQ/ACK |
| 1078,15 | vermelho | 16º `ack` cai; `RX_DONE` e `OUT_VALID` sobem |
| 1089,55 → 1175,05 | | 16 palavras aceitas em 16 bordas seguidas de CLK_B (`OUT_READY = 1`) |
| 1175,05 | D | `OUT_DONE` sobe e `OUT_VALID` cai |
| 1197,85 → 1235,3 | | `IN_VALID = 1` com `DATA_IN = dead` em todas as bordas de CLK_A, sem captura (`IN_READY = 0`, `wr_cnt` parado) |
| 1235,3 | | `RESET_N` cai (início do T3) |

## Legendas dos prints já documentados

- **[`t3_reset.png`](img/t3_reset.png)** — _T3: reset assíncrono no meio do 5º handshake. Marcador A: o 5º ACK sobe (1613,95 ns). Marcador vermelho: `RESET_N` cai (1617,091 ns), fora das bordas de clock. Marcadores B e C: liberação de `reset_sender_n` (2ª borda de CLK_A) e de `reset_receiver_n` (2ª borda de CLK_B)._
- **[`t4_entrada.png`](img/t4_entrada.png)** — _T4, entrada. Marcador vermelho: `IN_READY` sobe com a liberação de `reset_sender_n` (1722,3 ns). Marcador A: 1ª captura (1812,3 ns). Marcador B: 16ª captura (2172,3 ns); `IN_READY` cai na mesma borda. Marcador C: 1º REQ (2192,3 ns). Entre as capturas, `IN_VALID` fica em 0 com `IN_READY = 1` e `DATA_IN = xxxx`._
- **[`t4_saida.png`](img/t4_saida.png)** — _T4, saída. Marcador vermelho: `RX_DONE` e `OUT_VALID` sobem na mesma borda de CLK_B (4560,95 ns). Marcador A: palavra 0 aceita (4589,55 ns). Marcador B: palavra 5 aceita (4861,25 ns); `DATA_OUT` passa a `96ce`. Marcador C: palavra 6 aceita (5004,25 ns), depois de 9 ciclos com `OUT_READY = 0`, a maior espera do T4._
