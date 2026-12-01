# Verificação do reset no meio do handshake — ondas do T3

Tarefa: **Cenários de RESET (inclusive no meio da transferência) e relações de fase/frequência** · conferida em 01/12/2026
Base: `main` em `2656671` (merge do PR #8) · Simulador: Icarus Verilog 12 · Ondas: GTKWave

## Como reproduzir

```bash
make -f Makefile.simulation sim                                   # gera Simulacao/tb_handshake_top.vcd
gtkwave Simulacao/tb_handshake_top.vcd scripts/t3_reset.gtkw      # abre na janela do T3, com os marcadores
```

O `scripts/t3_reset.gtkw` usa os mesmos sinais do `scripts/ondas.gtkw`, começando em 1592 ns, com o marcador principal na queda do `RESET_N` e os marcadores A, B e C nos pontos da tabela abaixo.

## Resultado

- **`TODOS OS TESTES PASSARAM`**, sem warnings.
- No T3, o `RESET_N` cai no meio do 5º handshake, com REQ e ACK ativos, fora das bordas de clock. O reset é assíncrono nos dois domínios e a liberação é síncrona, cada domínio com o próprio clock.
- Print: [`img/t3_reset.png`](img/t3_reset.png)

![T3: reset assíncrono no meio do 5º handshake](img/t3_reset.png)

_T3: reset assíncrono no meio do 5º handshake. Marcador A: o 5º ACK sobe (1613,95 ns). Marcador vermelho: `RESET_N` cai (1617,091 ns), fora das bordas de clock. Marcadores B e C: liberação de `reset_sender_n` (2ª borda de CLK_A) e de `reset_receiver_n` (2ª borda de CLK_B)._

### Linha do tempo (CLK_A = 4,0 ns, CLK_B = 5,7 ns)

| Tempo (ns) | Marcador | Evento |
|---|---|---|
| 1595,3 | | Sender em `S_REQ` com a 5ª palavra (`tx_data = 0010`) |
| 1599,3 | | `req` sobe |
| 1608,25 | | `req_s` sobe (REQ sincronizado em CLK_B) |
| 1613,95 | A | `ack` sobe na borda de CLK_B; Receiver vai para `S_WAIT_REQ_LOW` |
| 1617,091 | vermelho | `RESET_N` cai: 3,141 ns depois do ACK, 1,79 ns depois de uma borda de CLK_A e 2,56 ns antes de uma de CLK_B |
| 1657,101 | | `RESET_N` sobe |
| 1663,3 | B | `reset_sender_n` sobe (2ª borda de CLK_A) e `IN_READY` sobe junto |
| 1665,25 | C | `reset_receiver_n` sobe (2ª borda de CLK_B) |

### O que acontece em 1617,091 ns (reset assíncrono)

No instante do reset, REQ e ACK estão os dois em 1 (fase 2 do handshake), e o Sender ainda não viu o ACK (`ack_s = 0`). Sem esperar borda de clock:

- `reset_sender_n` e `reset_receiver_n` vão a 0;
- `req`, `ack` e `req_s` vão a 0;
- o Sender volta para `S_CAPTURE` e o Receiver para `S_WAIT_REQ`;
- `tx_data`, `tx_cnt` e `rx_cnt` zeram.

`IN_READY`, `RX_DONE`, `OUT_VALID` e `OUT_DONE` ficam em 0 durante todo o reset.

## Conclusões

- O reset no meio do handshake leva os dois domínios ao estado inicial de forma assíncrona, sem depender de borda de clock, mesmo com REQ e ACK ativos.
- A liberação é síncrona e independente em cada domínio: `reset_sender_n` na 2ª borda de CLK_A e `reset_receiver_n` na 2ª borda de CLK_B, pelos `reset_sync` de 2 estágios.
- O T3 não refaz a transferência depois do reset, só confere que o `RX_DONE` continua em 0. A transferência completa depois de um novo reset é coberta pelos cenários T4, T5 e T6, todos com 16/16 OK (ver [`verificacao_tb_topo.md`](verificacao_tb_topo.md)).
