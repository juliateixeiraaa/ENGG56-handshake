# Verificação das esperas na entrada e na saída — ondas do T4

Tarefa: **Cenários de espera: IN_VALID inativo e OUT_READY inativo** · conferida em 02/12/2026
Base: `main` em `7be9920` (merge do PR #10) · Simulador: Icarus Verilog 12 · Ondas: GTKWave

## Como reproduzir

```bash
make -f Makefile.simulation sim                                   # gera Simulacao/tb_handshake_top.vcd
gtkwave Simulacao/tb_handshake_top.vcd scripts/t4_entrada.gtkw    # esperas na entrada (IN_VALID inativo)
gtkwave Simulacao/tb_handshake_top.vcd scripts/t4_saida.gtkw      # esperas na saída (OUT_READY inativo)
```

Os dois `.gtkw` usam os mesmos sinais do `scripts/ondas.gtkw`. O `t4_entrada.gtkw` começa em 1700 ns e o `t4_saida.gtkw` em 4540 ns, com os marcadores nos pontos das tabelas abaixo.

## Resultado

- **`TODOS OS TESTES PASSARAM`**, sem warnings.
- No T4 (CLK_A = 10,0 ns, CLK_B = 14,3 ns), a fonte deixa `IN_VALID` inativo por até 4 ciclos de CLK_A antes de cada palavra, e o circuito externo deixa `OUT_READY` ativo em 35% dos ciclos de CLK_B. As 16 palavras saem na ordem e com o conteúdo certo.
- Na saída, `DATA_OUT` e `OUT_VALID` ficam estáveis em todas as 42 bordas de CLK_B com `OUT_VALID = 1` e `OUT_READY = 0`. Conferi isso no VCD, por fora do monitor do testbench, e não há nenhuma violação.
- Prints: [`img/t4_entrada.png`](img/t4_entrada.png) e [`img/t4_saida.png`](img/t4_saida.png)

### Entrada: `IN_VALID` inativo

![T4: esperas na entrada](img/t4_entrada.png)

_T4, entrada. Marcador vermelho: `IN_READY` sobe com a liberação de `reset_sender_n` (1722,3 ns). Marcador A: 1ª captura (1812,3 ns). Marcador B: 16ª captura (2172,3 ns); `IN_READY` cai na mesma borda. Marcador C: 1º REQ (2192,3 ns). Entre as capturas, `IN_VALID` fica em 0 com `IN_READY = 1` e `DATA_IN = xxxx`._

| Tempo (ns) | Marcador | Evento |
|---|---|---|
| 1676,65 | | `RESET_N` cai (início do T4) |
| 1722,3 | vermelho | `reset_sender_n` e `IN_READY` sobem (2ª borda de CLK_A depois de `RESET_N` subir) |
| 1812,3 | A | 1ª captura (`d2aa`) |
| 2172,3 | B | 16ª captura (`2280`); o Sender vai para `S_LOAD` e `IN_READY` cai |
| 2192,3 | C | `req` sobe, 2 ciclos de CLK_A depois da 16ª captura (`S_LOAD` → `S_REQ` → `req` registrado) |

O que as ondas mostram:

- **Bordas de CLK_A com `IN_READY = 1` e `IN_VALID = 0`: 29.** Ciclos ociosos antes de cada captura: 8, 4, 1, 1, 0, 0, 0, 3, 2, 0, 1, 2, 2, 2, 2, 1. O 8 da 1ª palavra inclui as 4 bordas de CLK_A e as 4 de CLK_B que o testbench espera depois do reset. Entre palavras, a maior espera é de 4 ciclos, o limite do `drive_inputs(4)`.
- **Em todas essas bordas, `IN_READY` continua em 1 e `wr_cnt` não muda.** O `wr_cnt` muda exatamente 16 vezes, uma por captura.
- **Fora das capturas, o testbench põe `DATA_IN = xxxx`** (em vermelho no print). Nenhum `x` chega à memória: as 16 palavras de saída batem com as de entrada.
- **No T4 a fonte desce o `IN_VALID` depois da 16ª palavra.** O caso `IN_VALID = 1` com `IN_READY = 0` (palavra extra ignorada) fica com o T2 e com o S2 do `tb_sender`.

### Saída: `OUT_READY` inativo

![T4: esperas na saída](img/t4_saida.png)

_T4, saída. Marcador vermelho: `RX_DONE` e `OUT_VALID` sobem na mesma borda de CLK_B (4560,95 ns). Marcador A: palavra 0 aceita (4589,55 ns). Marcador B: palavra 5 aceita (4861,25 ns); `DATA_OUT` passa a `96ce`. Marcador C: palavra 6 aceita (5004,25 ns), depois de 9 ciclos com `OUT_READY = 0`, a maior espera do T4._

| Tempo (ns) | Marcador | Evento |
|---|---|---|
| 4560,95 | vermelho | 16º ACK cai; `RX_DONE` e `OUT_VALID` sobem na mesma borda; `DATA_OUT = d2aa` (palavra 0) |
| 4589,55 | A | palavra 0 aceita, depois de 1 ciclo de espera |
| 4861,25 | B | palavra 5 aceita; `DATA_OUT = 96ce`, `rd_cnt = 6` |
| 4875,55 a 4989,95 | | 9 bordas com `OUT_VALID = 1` e `OUT_READY = 0`: `DATA_OUT` fica em `96ce` e `rd_cnt` em 6 |
| 5004,25 | C | palavra 6 aceita; `DATA_OUT` passa a `7ae8` |
| 5390,35 | | palavra 15 aceita; `OUT_DONE` sobe e `OUT_VALID` cai |

O que as ondas mostram:

- **16 transferências e 42 bordas de espera** (`OUT_VALID = 1`, `OUT_READY = 0`). `OUT_READY` ficou ativo em 16 das 58 bordas com `OUT_VALID = 1` (27,6%). Ciclos de espera antes de cada palavra: 1, 5, 6, 0, 2, 1, 9, 0, 0, 1, 2, 4, 2, 5, 2, 2.
- **Em todas as 42 bordas de espera, `OUT_VALID` continua em 1 e `DATA_OUT` não muda.** O `rd_cnt` só avança nas 16 transferências.
- **O circuito externo só começa a mexer no `OUT_READY` depois de `RX_DONE`** (`consume_outputs` espera `RX_DONE`). O caso `OUT_READY = 1` antes de `RX_DONE` fica com o T2 e com o R2 do `tb_receiver`.

## Checagens automáticas que cobrem as esperas

Monitores do `tb_handshake_top`, sempre ligados:

- `DATA_OUT` e `OUT_VALID` estáveis enquanto `OUT_VALID = 1` e `OUT_READY = 0` (critério de pronto da tarefa);
- ordem e conteúdo de cada transferência de saída;
- ordem e conteúdo de cada captura de entrada, e nenhuma captura extra.

Os mesmos casos aparecem nos testbenches unitários: `IN_VALID` com esperas no S3, S3b, S4 e S5 do `tb_sender`, e `OUT_READY` ativo 60%, 35% e 20% no R4, R5 e R6 do `tb_receiver`.

## Conclusões

- Com `IN_VALID` inativo, o Sender espera sem perder nem duplicar palavras: `IN_READY` fica em 1 e só há captura com `IN_VALID && IN_READY`.
- Com `OUT_READY` inativo, a saída segura a palavra: `DATA_OUT` e `OUT_VALID` ficam estáveis até a transferência, mesmo em esperas de 9 ciclos.
- As esperas nas duas pontas não interferem no handshake entre os domínios: os 16 handshakes acontecem entre a 16ª captura e o `RX_DONE`, e as palavras chegam na ordem.
