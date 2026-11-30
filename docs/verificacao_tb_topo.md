# Verificação do sistema — testbench do topo (`tb_handshake_top`)

Tarefa: **Testbench base: dois clocks independentes, 16 palavras, checagem de ordem e conteúdo** · conferida em 29/11/2026
Base: `main` em `3f43308` (merge do PR #7) · Simulador: Icarus Verilog 12

## Como reproduzir

```bash
make -f Makefile.simulation sim    # log em Simulacao/sim.log, ondas em Simulacao/tb_handshake_top.vcd
make -f Makefile.simulation wave   # abre o GTKWave com scripts/ondas.gtkw
```

O alvo `sim` compila com `iverilog -g2012 -Wall` e só retorna sucesso se o log contiver `TODOS OS TESTES PASSARAM`.

## Resultado

- **Compilação sem warnings** (`-Wall`).
- **`TODOS OS TESTES PASSARAM`** — 0 erros. As 16 palavras chegaram em ordem e com o conteúdo certo em todos os cenários com transferência (T2, T4, T5 e T6), ou seja, 64 de 64 palavras conferidas.
- Fim da simulação em ~12,6 µs de tempo simulado (watchdog em 200 µs, não disparou).

### Cenários

| Cenário | CLK_A / CLK_B | Dados | Estímulo | O que exercita | Resultado |
|---|---|---|---|---|---|
| T1 reset inicial | 4,0 / 5,7 ns | — | reset assíncrono, soltura em instante qualquer | valores de reset e liberação síncrona em cada domínio | OK |
| T2 fluxo sem esperas | 4,0 / 5,7 ns | `A500+i` | `IN_VALID` e `OUT_READY` sempre ativos; depois `IN_VALID=1` com `DEAD` por mais 10 ciclos | vazão máxima; 17ª palavra ignorada (`IN_READY=0`) | 16/16 OK |
| T3 reset no meio do handshake | 4,0 / 5,7 ns | walking one | `RESET_N` cai 3,141 ns depois da subida do 5º ACK (`hs_count == 5`), no meio do 5º handshake e fora das bordas de clock | reset assíncrono com REQ/ACK em curso | OK |
| T4 esperas aleatórias | 10,0 / 14,3 ns | aleatórios | até 4 ciclos ociosos em `IN_VALID`; `OUT_READY` ativo 35% dos ciclos | backpressure nas duas pontas | 16/16 OK |
| T5 clocks invertidos | 23,3 / 7,0 ns | aleatórios | até 3 ciclos ociosos; `OUT_READY` 50% | CLK_A lento, CLK_B rápido (razão ~3,3 invertida) | 16/16 OK |
| T6 clocks quase iguais | 10,0 / 10,1 ns | aleatórios | sem esperas | fase relativa escorrega 0,1 ns por ciclo, passando por bordas quase coincidentes | 16/16 OK |

**Clocks independentes:** os dois clocks são gerados por `initial` separados, com fases iniciais diferentes (1,3 ns e 3,7 ns) e períodos não múltiplos entre si. Todos os pares têm mdc = 0,1 ns, então a fase relativa entre as bordas varre muitos valores em vez de repetir poucos alinhamentos. Os pares de T2 e T4 são os mesmos do SDC (Nangate45 e Sky130HD), por rastreabilidade; na simulação RTL só a razão e a fase importam.

### Checagens automáticas

Monitores sempre ligados (contam erro em qualquer cenário):

- **Ordem e conteúdo:** cada transferência de saída (`OUT_VALID && OUT_READY`) é comparada com a palavra esperada naquela posição.
- **Estabilidade da saída:** `DATA_OUT` e `OUT_VALID` não mudam enquanto `OUT_VALID=1` e `OUT_READY=0`.
- **`OUT_VALID` × `RX_DONE`:** `OUT_VALID` nunca ativo antes de `RX_DONE` e sobe na mesma borda de CLK_B (decisão do grupo em 22/11, relatório seção 2.4); `RX_DONE` fica ativo até o reset.
- **`OUT_DONE`:** só depois da 16ª palavra.
- **Handshake de 4 fases:** REQ não sobe com ACK ativo, ACK não sobe sem REQ, REQ não cai antes do ACK, ACK não cai com REQ ativo. Cada subida de ACK conta um handshake (`hs_count`).
- **Bundled-data:** `tx_data` não muda enquanto REQ ou ACK estão ativos.
- **Reset:** `reset_sender_n` e `reset_receiver_n` ativam imediatamente e só sobem na borda do clock do próprio domínio.

Ao fim de cada cenário, `check_counts` confere 16 palavras capturadas, 16 entregues e 16 handshakes.

### O testbench detecta erros? (teste de mutação)

Para confirmar que o PASS não é vazio, foram injetados dois defeitos numa **cópia** do `receiver.sv` (o repo não foi alterado):

| Mutação | Mudança em `data_out` | Resultado do TB |
|---|---|---|
| M1 — conteúdo | `mem[rd_cnt] ^ 16'h0001` (bit 0 invertido) | `FALHA: 64 erro(s)` — ex.: esperado `a500`, recebido `a501` |
| M2 — ordem | `mem[~rd_cnt]` (palavras de trás para frente) | `FALHA: 64 erro(s)` — ex.: esperado `a500`, recebido `a50f` |

Nos dois casos, todas as 64 palavras (16 × T2, T4, T5, T6) foram acusadas.

## Conclusões

- O critério de pronto da tarefa (TB autoverificável que imprime PASS/FAIL) está cumprido, e o TB de fato reprova erros de ordem e de conteúdo.
- O sistema transfere corretamente as 16 palavras com clocks independentes nas razões testadas (≈ 1,4, ≈ 1/3,3 e ≈ 1,01), com e sem backpressure, e se recupera de reset assíncrono no meio do handshake.
- Os testbenches unitários do Sender e do Receiver estão em PRs separados ([#6 — Testbench unitário do Sender](https://github.com/juliateixeiraaa/ENGG56-handshake/pull/6) e [#8 — Testbench unitário do Receiver](https://github.com/juliateixeiraaa/ENGG56-handshake/pull/8)) e não fazem parte desta verificação.

<details>
<summary>Log completo (<code>Simulacao/sim.log</code>, resumido)</summary>

```
==== T1 reset inicial ====
==== T2 fluxo sem esperas ====
[1090000] (T2 fluxo sem esperas) saída  0 OK: a500
...
[1175000] (T2 fluxo sem esperas) saída 15 OK: a50f
==== T3 reset no meio do handshake ====
==== T4 esperas aleatorias (IN_VALID e OUT_READY inativos) ====
... saída  0..15 OK
==== T5 clocks invertidos (CLK_A lento, CLK_B rapido) ====
... saída  0..15 OK
==== T6 clocks quase iguais (CLK_A = 10,0 ns, CLK_B = 10,1 ns) ====
... saída  0..15 OK
==============================================
  TODOS OS TESTES PASSARAM
==============================================
tb_handshake_top.sv:363: $finish called at 12594350 (1ps)
```
</details>
