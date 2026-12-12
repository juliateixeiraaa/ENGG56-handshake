# Relatório Técnico — Sistema de Comunicação com Handshake Assíncrono

**ENGG56 — Projeto de Circuitos Integrados Digitais — 2026.2 — UFBA**
**Prof.:** Wagner L. A. de Oliveira
**Grupo:** Amanda Bastos de Melo Correia, Júlia Teixeira Gonçalves, Maria Clara Andrade Magalhães Paternostro D'Oliveira

---

## 1. Introdução

Este trabalho projeta um circuito digital que transfere um bloco de dados entre
dois domínios de clock assíncronos entre si. O bloco Sender, no domínio CLK_A,
captura 16 palavras de 16 bits por uma interface valid/ready de entrada. Em
seguida, envia as palavras uma a uma ao bloco Receiver, no domínio CLK_B, por um
handshake REQ/ACK de 4 fases com o barramento de dados em *bundled-data*: o
dado fica estável antes de REQ subir e só os sinais de controle passam por
sincronizadores de 2 flip-flops. Depois de receber o bloco inteiro, o Receiver
sinaliza RX_DONE e entrega as palavras por uma interface valid/ready de saída.

O projeto percorre o fluxo completo de um circuito integrado digital: descrição
RTL em SystemVerilog, verificação funcional no Icarus Verilog com testbenches
de cenários, asserções e cobertura, síntese lógica no Yosys e síntese física no
OpenROAD (OpenROAD-flow-scripts), com restrições de temporização próprias para
o cruzamento entre domínios. As sínteses foram feitas em duas plataformas,
Nangate45 e Sky130HD, para comparar os resultados.

A seção 2 descreve a arquitetura, as decisões de projeto e as alternativas de
cruzamento de domínio; a seção 3, a verificação; as seções 4 e 5, as sínteses
lógica e física, com o layout final; a seção 6 discute os
limites da análise estática de temporização nos caminhos de CDC; e as seções 7
e 8 trazem as dificuldades e a conclusão.

## 2. Arquitetura

### 2.1 Diagrama de blocos
![Diagrama de blocos](img/diagrama_blocos.png)

O módulo de topo `handshake_top` instancia quatro blocos. Cada domínio tem seu
sincronizador de reset (`u_rst_sync_a` e `u_rst_sync_b`): RESET_N chega aos dois
de forma assíncrona e é liberado em sincronia com o clock de cada domínio,
gerando `reset_sender_n` e `reset_receiver_n`. O Sender (`u_sender`) guarda as
palavras capturadas em uma memória de 16 × 16 flip-flops e as copia, uma de
cada vez, para o registrador `tx_data`. O Receiver (`u_receiver`) grava cada
palavra recebida na sua própria memória e, ao fim do bloco, a lê na ordem de
chegada para a saída.

Só três sinais cruzam a fronteira entre os domínios. REQ (A → B) e ACK (B → A)
saem de flip-flop e passam por um sincronizador de 2 flip-flops no domínio de
destino (`u_req_sync` no Receiver e `u_ack_sync` no Sender). O barramento
`tx_data` cruza sem sincronizador: o protocolo garante que ele só muda com
REQ = ACK = 0 e que o Receiver só o lê depois de ver REQ sincronizado.

### 2.2 Sinais e parâmetros
Interface do módulo de topo `handshake_top`:

| Sinal | Direção | Largura | Domínio | Descrição |
|---|---|---|---|---|
| CLK_A | entrada | 1 | A | clock do Sender |
| CLK_B | entrada | 1 | B | clock do Receiver |
| RESET_N | entrada | 1 | — | reset externo, ativo em nível baixo |
| DATA_IN | entrada | 16 | A | dado de entrada |
| IN_VALID | entrada | 1 | A | DATA_IN válido |
| IN_READY | saída | 1 | A | Sender pronto para capturar |
| RX_DONE | saída | 1 | B | 16 palavras recebidas (fica em 1 até o reset) |
| OUT_READY | entrada | 1 | B | circuito externo pronto para receber |
| DATA_OUT | saída | 16 | B | dado de saída |
| OUT_VALID | saída | 1 | B | DATA_OUT válido |
| OUT_DONE | saída | 1 | B | 16ª palavra aceita na saída (fica em 1 até o reset) |

Sinais internos entre os blocos:

| Sinal | Origem → destino | Domínio | Largura | Observação |
|---|---|---|---|---|
| `reset_sender_n` | `u_rst_sync_a` → flip-flops do Sender | A | 1 | `reset_sender` do enunciado; assertion assíncrona, deassertion síncrona |
| `reset_receiver_n` | `u_rst_sync_b` → flip-flops do Receiver | B | 1 | `reset_receiver` do enunciado; idem |
| `req` | flip-flop do Sender → `u_req_sync` | A → B | 1 | sai direto de flip-flop |
| `ack` | flip-flop do Receiver → `u_ack_sync` | B → A | 1 | sai direto de flip-flop |
| `tx_data` | flip-flops do Sender → `mem` do Receiver | A → B | 16 | bundled-data, sem sincronizador; só muda com REQ = ACK = 0 |
| `req_s` | saída de `u_req_sync` | B | 1 | REQ sincronizado (2 flip-flops) |
| `ack_s` | saída de `u_ack_sync` | A | 1 | ACK sincronizado (2 flip-flops) |
| `wr_cnt` / `tx_cnt` | Sender | A | 4 | palavra capturada / palavra em transferência |
| `rx_cnt` / `rd_cnt` | Receiver | B | 4 | palavra recebida / palavra entregue na saída |
| `mem` | Sender e Receiver | A / B | 16 × 16 | flip-flops sem reset (só lidos depois de escritos) |

Parâmetros:

| Parâmetro | Valor | Onde | Observação |
|---|---|---|---|
| WIDTH | 16 | RTL | largura da palavra |
| DEPTH | 16 | RTL | palavras por bloco; os contadores têm `$clog2(DEPTH)` = 4 bits |
| SYNC_STAGES | 2 | RTL | flip-flops dos sincronizadores de controle e de reset; mínimo 2 (com menos, `cdc_sync` e `reset_sync` param a elaboração no Yosys e a simulação no Icarus, com mensagem de erro) |
| CLK_A_PERIOD / CLK_B_PERIOD | 4,0 / 5,7 ns (Nangate45); 10,0 / 14,3 ns (Sky130HD) | `config.mk` → `handshake.sdc` | os mesmos pares são usados nos cenários T2 e T4 do testbench |

### 2.3 Máquinas de estados
- **Sender:** CAPTURE → LOAD → REQ → WAIT_ACK_LOW → (LOAD | DONE)
- **Receiver:** WAIT_REQ → WAIT_REQ_LOW → (WAIT_REQ | OUTPUT) → FIM
  (o estado final se chama FIM para não confundir com a saída OUT_DONE)

![FSM do Receiver](img/fsm_receiver.png)

Máquina de Moore com 4 estados, codificados em binário (2 bits) no RTL; a
síntese os recodifica em one-hot (seção 2.4). O diagrama usa os nomes do RTL
(`S_WAIT_REQ`, `S_WAIT_REQ_LOW`, `S_OUTPUT`, `S_FIM`); no texto desta seção o
prefixo `S_` fica de fora. A linha DEFAULT dá o valor das saídas fora dos
estados que as ativam; as ações entre colchetes acontecem na transição.

| | Receiver | Sender |
|---|---|---|
| Entradas da FSM | `req_s` (REQ depois do sincronizador `u_req_sync`), OUT_READY, `rx_cnt == 15`, `rd_cnt == 15` | `ack_s` (ACK depois do sincronizador `u_ack_sync`), IN_VALID, `wr_cnt == 15`, `tx_cnt == 15` |
| Saídas | ACK (para o domínio A), RX_DONE, OUT_VALID, DATA_OUT, OUT_DONE | IN_READY, REQ e `tx_data` (para o domínio B) |
| Registradores | `state` (2 bits), `mem` (16 × 16 bits, sem reset), `rx_cnt` e `rd_cnt` (4 bits), `ack`, `rx_done`, `out_done` | `state` (3 bits), `mem` (16 × 16 bits, sem reset), `wr_cnt` e `tx_cnt` (4 bits), `req`, `tx_data` |
| Parâmetros | WIDTH = 16, DEPTH = 16, SYNC_STAGES = 2 | WIDTH = 16, DEPTH = 16, SYNC_STAGES = 2 |
| Estado inicial | WAIT_REQ (seta de reset, `rst_n = 0`) | CAPTURE (seta de reset, `rst_n = 0`) |

WAIT_REQ espera o REQ sincronizado. Quando `req_s` sobe, a palavra de `rx_data`
é gravada em `mem[rx_cnt]` e a máquina vai para WAIT_REQ_LOW, onde ACK = 1. A
captura acontece na mesma borda em que ACK sobe: o dado já estava estável havia
pelo menos T_A + 2·T_B (seção 5.1), porque o Sender o carregou um ciclo de
CLK_A antes de subir REQ e o REQ levou duas bordas de CLK_B para passar pelo
sincronizador. Em WAIT_REQ_LOW o Receiver espera `req_s` cair (fase 4 do
handshake). Ao cair, ACK volta a 0 e `rx_cnt` avança; se essa era a 16ª palavra,
RX_DONE sobe e a máquina vai para OUTPUT, senão volta para WAIT_REQ.

Em OUTPUT, OUT_VALID = 1 e DATA_OUT = `mem[rd_cnt]`. Cada ciclo com OUT_READY = 1
entrega uma palavra e avança `rd_cnt`; com OUT_READY = 0 a máquina fica parada e
DATA_OUT não muda. Depois da 16ª palavra aceita, OUT_DONE sobe e a máquina vai
para FIM, onde fica até o reset.

OUT_VALID é decodificado do estado e DATA_OUT é a leitura combinacional de
`mem[rd_cnt]`: os dois ficam no domínio B e não cruzam domínio, então um glitch
neles só aparece entre bordas de CLK_B. ACK, RX_DONE e OUT_DONE saem de
flip-flop. O ACK é registrado porque cruza para o domínio A: o decodificador
gera `set_ack` na transição WAIT_REQ → WAIT_REQ_LOW e `clr_ack` na saída desse
estado, e o flip-flop muda na mesma borda em que o estado muda. Por isso, no
diagrama, ACK = 1 aparece exatamente nos ciclos em WAIT_REQ_LOW. RX_DONE e
OUT_DONE ficam em 1 até o reset. A espera de RX_DONE antes da saída é tratada
na seção 2.4 (RX_DONE e OUT_VALID sobem na mesma borda).

![FSM do Sender](img/fsm_sender.png)

Máquina de Moore com 5 estados, codificados em binário (3 bits) no RTL e em
one-hot na síntese (seção 2.4). A leitura do diagrama segue a mesma convenção
do Receiver. Em CAPTURE, o Sender aceita uma palavra a cada ciclo com
IN_VALID = 1 e a grava em `mem[wr_cnt]`; a 16ª palavra leva a LOAD. LOAD copia
`mem[tx_cnt]` para `tx_data` e passa sempre a REQ. REQ espera o ACK
sincronizado (`ack_s`) subir e WAIT_ACK_LOW espera ele cair; ao cair, `tx_cnt`
avança e a máquina volta a LOAD para a próxima palavra ou, depois da 16ª, vai
para DONE, onde fica até o reset.

IN_READY é decodificado do estado (e forçado a 0 durante o reset). REQ sai de
flip-flop, como o ACK do Receiver, porque cruza para o domínio B: o decodificador
gera `set_req` em REQ e `clr_req` em WAIT_ACK_LOW, e o flip-flop muda na borda
seguinte. Assim `tx_data`, carregado na borda que sai de LOAD, já está estável um
ciclo de CLK_A antes de REQ subir, e só volta a mudar no próximo LOAD,
quando REQ = 0 e o ACK já caiu. Como REQ muda um ciclo depois do estado, o
diagrama mostra `set_req` e `clr_req` nos estados, e não REQ.

### 2.4 Decisões de projeto
- **Polaridade do reset:** RESET_N ativo baixo; assertion assíncrona e deassertion síncrona por domínio (`reset_sync`).
- **Sincronizadores:** 2 flip-flops para `req` (no Receiver) e `ack` (no Sender).
- **Bundled-data:** `tx_data` registrado em LOAD; `req` sobe 1 ciclo de CLK_A depois; captura no Receiver só após `req` sincronizado. `tx_data` só muda com `req = ack = 0`.
- **Sinais de CDC saem de flip-flops** (sem lógica combinacional) para evitar glitches.
- **Armazenamento:** registradores (16 × 16 bits em cada bloco), sem reset nos dados.
- **Codificação dos estados:** pelo critério da aula 2, a codificação binária
  serve até 4 estados e a one-hot é indicada de 4 a 32. O Sender tem 5 estados,
  na faixa do one-hot; o Receiver tem 4, no limite em que as duas servem (o
  exemplo do slide 40 da aula 2 usa binária com 4 estados). O RTL
  declara os estados como `enum` binário (3 e 2 bits) e deixa a codificação final
  para a síntese: o `fsm_recode` do Yosys (codificação `auto`) recodificou as duas máquinas em one-hot, o que está de
  acordo com o critério. O custo é pequeno: 7 flip-flops de estado em vez de 5,
  porque o Yosys removeu o bit do estado final de cada máquina (`S_DONE` e `S_FIM`),
  de que nenhuma saída depende. Em troca, os sinais ativos em um único estado vêm
  direto de um bit de estado, sem decodificação: na netlist, `set_req`, `load_tx`
  e `clr_req` no Sender e OUT_VALID no Receiver são as saídas desses flip-flops
  (seção 4.2).
- **RX_DONE × OUT_VALID na mesma borda de CLK_B:** a seção 9 do enunciado diz que
  "A interface externa de saída só começa a disponibilizar palavras após RX_DONE
  indicar a recepção integral do bloco." A dúvida do grupo era se esse "após" exige
  pelo menos um ciclo de CLK_B entre RX_DONE e OUT_VALID. No Receiver, a transição
  para OUTPUT e a subida de RX_DONE acontecem na mesma borda, e OUT_VALID é uma
  saída de Moore do estado OUTPUT; logo nenhuma palavra é oferecida antes de
  RX_DONE = 1. O testbench confirma, em todos os cenários, que OUT_VALID nunca sobe
  antes de RX_DONE e que sobe na mesma borda. Acrescentar um estado de espera de
  1 ciclo antes de OUTPUT foi considerado e descartado: atrasaria a saída sem mudar
  a funcionalidade.

### 2.5 Cruzamento de domínios e alternativas (aula 14)
A aula 14 ("Synchronous / Asynchronous Design Solutions") apresenta as soluções
clássicas para levar sinais de um domínio de clock a outro. Esta seção mostra
onde o projeto se encaixa entre elas e o que as outras mudariam.

**Níveis × pulsos.** Para um sinal de 1 bit, o sincronizador de 2 flip-flops
basta quando os clocks não são muito diferentes (slide 3): ele só impede que a
metaestabilidade se propague. Se o sinal for um pulso, aparecem dois problemas.
Do domínio rápido para o lento, um pulso de um ciclo pode cair entre duas bordas
do clock lento e nunca ser visto (slides 2 e 4); a correção é um esticador de
pulso com (T_lento / T_rápido) + 1 flip-flops, que depende da razão entre os
clocks e não serve para todos os casos (slides 5 a 7). Do domínio lento para o
rápido, o pulso aparece repetido por vários ciclos e precisa de um detector de
borda para virar um pulso único (slides 8 a 11).

No projeto, REQ e ACK são **níveis**: cada um fica parado até o outro lado
responder, e essa resposta só chega depois de o sinal passar pelo sincronizador
do destino. Assim, nenhum dos dois pode ser perdido, qualquer que seja a razão
entre os clocks, e o projeto não precisa de esticador. O papel do detector de
borda fica com as FSMs, que já estão no domínio de destino: o Receiver passa de
`S_WAIT_REQ` para `S_WAIT_REQ_LOW` quando vê `req_s = 1` e volta quando vê
`req_s = 0`, e o Sender faz o mesmo com `ack_s`. O testbench exercita razões
nos dois sentidos: CLK_B 1,4 vez mais lento (T2), CLK_A 3,3 vezes mais lento
(T5) e clocks quase iguais (T6).

**Handshake de 4 fases.** É o protocolo pedido no enunciado e o dos slides 12
e 13, com REQ no papel de VALID e o dado em `tx_data`:

| Fase | Slides 12 e 13 | No projeto |
|---|---|---|
| 1 | o emissor põe DATA e ativa VALID | `S_LOAD` carrega `tx_data`; no ciclo seguinte, `S_REQ` ativa REQ |
| 2 | o receptor vê VALID sincronizado, toma DATA e ativa ACK | em `S_WAIT_REQ`, `req_s = 1` grava `mem[rx_cnt]` e ativa ACK |
| 3 | o emissor vê ACK sincronizado e desativa VALID | `ack_s = 1` leva o Sender a `S_WAIT_ACK_LOW`, que desativa REQ |
| 4 | o receptor vê VALID desativado e desativa ACK | em `S_WAIT_REQ_LOW`, `req_s = 0` desativa ACK e avança `rx_cnt` |

Cada palavra atravessa os sincronizadores quatro vezes (REQ sobe, ACK sobe, REQ
cai, ACK cai). No T2 (CLK_A = 4,0 ns, CLK_B = 5,7 ns), isso dá cerca de 15
ciclos de CLK_A, ou 60 ns, por palavra.

**Alternativa 1: handshake de 2 fases** (slides 14 e 15). VALID e ACK não
voltam a zero: o emissor põe DATA e inverte VALID, o receptor vê a mudança
sincronizada, toma DATA e inverte ACK, e o emissor vê a mudança de ACK. Cada
palavra atravessa os sincronizadores duas vezes em vez de quatro, o que corta a
latência por palavra para perto da metade. O custo é detectar mudança em vez de
nível: cada lado guarda o último valor sincronizado e compara com o atual (um
flip-flop e uma porta XOR), e os estados de espera do retorno a zero
(`S_WAIT_ACK_LOW` e `S_WAIT_REQ_LOW`) saem das FSMs. O enunciado pede 4 fases, e
com 16 palavras por bloco a latência não é requisito do projeto.

**Alternativa 2: FIFO assíncrona com ponteiros em Gray** (slides 16 a 19 e 51 a
77). A FIFO resolve a diferença de taxa entre emissor e receptor sem handshake
por palavra (slide 18): a memória é escrita no clock de escrita e lida no de
leitura, e só os ponteiros cruzam de domínio, para gerar as flags de cheia e
vazia (slides 52 a 55). Um ponteiro binário de vários bits não pode passar
direto por sincronizadores de 2 flip-flops, porque os bits mudam juntos e podem
ser capturados em ciclos diferentes (slide 56). Por isso os ponteiros são
convertidos para código Gray, em que valores sucessivos diferem em um só bit,
sincronizados e comparados no outro domínio (slides 57 a 61). Com uma FIFO de 16
palavras, a escrita e a leitura poderiam acontecer ao mesmo tempo, a uma palavra
por ciclo do clock mais lento depois da latência dos sincronizadores, e o
projeto teria uma memória de 16 × 16 no lugar das duas atuais (256 flip-flops a
menos na memória, em troca dos ponteiros em Gray e de seus sincronizadores). O
enunciado, porém, pede o bloco inteiro no Receiver antes de RX_DONE e a
transferência por REQ/ACK, então a FIFO não foi usada.

As três soluções evitam o mesmo erro: sincronizar bit a bit um barramento de
vários bits (slide 56). Na FIFO, o dado atravessa pela memória e só os ponteiros
em Gray são sincronizados; nos handshakes de 2 e de 4 fases, o dado atravessa
sem sincronizador (*bundled-data*, `tx_data` no projeto) e só REQ e ACK, de 1 bit
cada, passam pelos 2 flip-flops. Em todos os casos, o protocolo garante que o
dado está parado quando o outro domínio o lê.

## 3. Verificação funcional

O testbench do topo (`SystemVerilog/tb_handshake_top.sv`) é autochecável: gera
os estímulos, compara cada palavra entregue com a esperada, verifica o protocolo
com 37 asserções imediatas e mede a cobertura funcional. Os sete cenários
(T1–T7) passam com a semente padrão e com outras 41 sementes testadas, e a
cobertura fecha em 29 de 29 itens.

### 3.1 Ambiente
Simulação no Icarus Verilog 12 (`iverilog -g2012 -Wall`, sem warnings) e ondas
no GTKWave:

```bash
make -f Makefile.simulation sim            # T1–T7: log em Simulacao/sim.log, ondas em Simulacao/tb_handshake_top.vcd
make -f Makefile.simulation sim SEED=7     # mesma simulação com outra semente
make -f Makefile.simulation sim_sender     # testbench unitário do Sender
make -f Makefile.simulation sim_receiver   # testbench unitário do Receiver
```

O log termina com `TODOS OS TESTES PASSARAM (seed = N)` ou com
`FALHA: K erro(s) (seed = N)`, e o alvo `sim` retorna erro quando a primeira
frase não aparece.

Os períodos de cada cenário foram escolhidos com mdc(T_A, T_B) = 0,1 ns, para
que a fase relativa entre as bordas de CLK_A e CLK_B passe por muitos valores
distintos antes de se repetir. Em simulação RTL não há atrasos, então só a
razão e a fase entre os clocks importam. Os pares de T2 e T4 coincidem com os do
SDC (Nangate45 e Sky130HD) por rastreabilidade, não por exigência de temporização.

| Cenário | CLK_A (ns) | CLK_B (ns) | Razão | Fases distintas | Repete a cada |
|---|---|---|---|---|---|
| T1, T2, T3 | 4,0 | 5,7 | 40:57 | 40 | 228 ns |
| T4 e T7 | 10,0 | 14,3 | 100:143 | 100 | 1430 ns |
| T5 | 23,3 | 7,0 | 233:70 | 70 | 1631 ns |
| T6 | 10,0 | 10,1 | 100:101 | 100 | 1010 ns |

Fases iniciais: os clocks começam com atrasos diferentes (`#1.3` para CLK_A e
`#3.7` para CLK_B no testbench). Com os períodos de T1, a primeira borda de
subida de CLK_A ocorre em 3,3 ns e a de CLK_B em 6,55 ns. Nas trocas de período
entre cenários, os clocks continuam rodando, então a fase não é reiniciada.

### 3.2 Arquitetura do testbench

![Mapa do testbench](img/mapa_tb.png)

_Figura 3.1 — Mapa do testbench: papéis da arquitetura autochecável e o trecho
de `tb_handshake_top.sv` que faz cada um._

O testbench segue a arquitetura autochecável da aula de testbenches (gerador,
driver, monitor, checker, modelo de referência e scoreboard) e usa um actor,
como na metodologia Brazil-IP, para fazer o papel do circuito externo na saída.
Como o projeto é pequeno, alguns papéis ficam agrupados, o que a aula admite: o
checker fica dentro dos monitores, e o modelo de referência é a própria lista
de palavras geradas.

| Papel | No `tb_handshake_top.sv` | O que faz |
|---|---|---|
| Gerador | `gen_words()`, `rnd()` | cria as 16 palavras de cada cenário, dirigidas (`A500`+i, walking one) ou aleatórias, e sorteia as esperas na entrada e na saída |
| Driver | `drive_inputs(max_gap)` | converte cada palavra em IN_VALID e DATA_IN e os mantém até a captura (IN_VALID e IN_READY em 1 na borda de CLK_A) |
| Actor | `consume_outputs(ready_pct)` | faz o papel do circuito que recebe os dados: espera RX_DONE e dirige OUT_READY, ativo em `ready_pct` % dos ciclos |
| Monitor de entrada | `always @(posedge CLK_A)` | registra cada palavra aceita na entrada (`in_count`) |
| Monitor de saída | `always @(posedge CLK_B)` | registra cada palavra aceita na saída (`out_count`) e acompanha OUT_VALID, DATA_OUT, RX_DONE e OUT_DONE |
| Modelo de referência | `words[0:15]` | resultado esperado: a palavra i da saída é a palavra i da entrada. O sistema não transforma os dados, então o modelo é a lista gerada |
| Checker e scoreboard | comparações nos monitores e `check_counts()` | compara DATA_IN e DATA_OUT com `words[]`, na ordem; ao fim de cada transferência confere 16 capturas, 16 handshakes e 16 entregas. Como as palavras não podem sair fora de ordem, basta um índice de cada lado, sem fila |
| Clock e reset | dois `initial` com `forever`, `apply_reset()`, `reset_now()` | gera CLK_A e CLK_B independentes, com período trocado por cenário; ativa RESET_N de forma assíncrona e o solta fora das bordas de clock |
| Asserções | `assert (...) else fail(...)` | verificam o protocolo o tempo todo (seção 3.4) |
| Cobertura funcional | `cover_hit()`, `cover_report()` | contam estados, transições, resets e esperas (seção 3.6) |
| Sequência de cenários | `initial` principal | roda T1 a T7 e termina com `finish_sim()`, que imprime a cobertura e o resultado |

**Sem corrida entre TB e DUV.** O driver e o actor escrevem IN_VALID, DATA_IN e
OUT_READY sempre com atribuição não bloqueante (`<=`). Quando a escrita cai numa
borda ativa, a atualização só acontece na região NBA, então o DUV, que amostra
na mesma borda, vê o valor anterior. Os monitores também leem na borda ativa e
veem os mesmos valores que o DUV amostra. A cobertura de estados lê `state` na
borda de descida, no meio do ciclo, quando ele já está estável.

**Caixa-branca.** As asserções do handshake e a cobertura leem sinais internos
(`dut.req`, `dut.ack`, `dut.tx_data`, `dut.u_sender.state` e
`dut.u_receiver.state`). Por isso o TB do topo roda só no RTL.

**Testbenches unitários.** `tb_sender.sv` e `tb_receiver.sv` testam cada bloco
sozinho, com 6 cenários cada (S1–S6 e R1–R6, descritos no README). Neles o
outro lado do handshake é um actor: no `tb_sender`, um modelo do Receiver que
sincroniza REQ e responde ACK depois de esperas aleatórias; no `tb_receiver`, um
modelo do Sender que dirige REQ e `tx_data`, com valores aleatórios em
`tx_data` fora da janela do handshake. Os dois têm modo netlist (`-DNETLIST`).

### 3.3 Cenários

Resultados com a semente padrão (`Simulacao/sim.log`, seed = 0). Todas as
asserções da seção 3.4 ficam ligadas em todos os cenários.

| Cenário | Clocks A / B (ns) | Estímulo | O que verifica | Resultado |
|---|---|---|---|---|
| T1 | 4,0 / 5,7 | RESET_N cai em 0,5 ns e sobe em 23,91 ns | valores de reset; liberação de `reset_sender_n` e `reset_receiver_n` na borda do próprio clock; IN_READY = 1 depois | passou: os resets internos caem junto com RESET_N e sobem na 2ª borda de cada domínio |
| T2 | 4,0 / 5,7 | palavras `A500`+i sem esperas; OUT_READY = 1 em todos os ciclos depois de RX_DONE; no fim, IN_VALID = 1 com DATA_IN = `dead` | ordem e conteúdo; 16 capturas, 16 handshakes e 16 entregas; IN_VALID extra ignorado | passou: 16/16 palavras na ordem; `dead` não foi capturada |
| T3 | 4,0 / 5,7 | walking one; RESET_N cai 3,141 ns depois do 5º ACK | valores de reset aplicados na hora; RX_DONE = 0 depois do reset | passou: reset com o Sender em `S_REQ` e o Receiver em `S_WAIT_REQ_LOW`; o T4 recomeça do zero |
| T4 | 10,0 / 14,3 | palavras aleatórias; até 4 ciclos com IN_VALID = 0 antes de cada palavra; OUT_READY = 1 em 35 % dos ciclos | esperas nas duas interfaces; DATA_OUT e OUT_VALID parados enquanto OUT_READY = 0 | passou: 16/16, com 21 ciclos de espera na entrada e 42 na saída |
| T5 | 23,3 / 7,0 | palavras aleatórias; até 3 ciclos de espera; OUT_READY = 1 em 50 % dos ciclos | clocks invertidos (CLK_A lento) | passou: 16/16, com 24 ciclos de espera na entrada e 16 na saída |
| T6 | 10,0 / 10,1 | palavras aleatórias, sem esperas | bordas quase coincidentes: a fase escorrega 0,1 ns por ciclo | passou: 16/16 |
| T7 | 10,0 / 14,3 | palavras `A500`+i; 7 resets, cada um 0,3 ns depois de uma borda de clock, com a FSM no estado alvo | reset em cada estado das duas FSMs e retomada depois dele | passou: reset nos 5 estados do Sender e nos 4 do Receiver; 16/16 palavras no último envio |

T1 a T6 são os cenários pedidos no enunciado (reset, transferência, esperas na
entrada e na saída, relação de fase não fixa). O T7 foi acrescentado para fechar
a cobertura de reset (seção 3.6) e fica depois do T6 para não mudar as ondas de
T1–T6. No T7, o reset entra antes da borda seguinte porque `S_LOAD` dura só 1
ciclo de CLK_A.

### 3.4 Asserções

As checagens são asserções imediatas, `assert (expressão) else fail(mensagem)`,
avaliadas quando a execução chega nelas: em blocos `always` disparados por uma
borda de clock, pela borda ou mudança de um sinal, e dentro das tasks. O Icarus
Verilog 12 não aceita asserções concorrentes (`assert property` dá erro de
sintaxe). Por isso as propriedades temporais foram escritas como asserções
imediatas amostradas na borda certa, guardando o valor do ciclo anterior quando
é preciso (`prev_valid`, `prev_data`, `prev_rxdone`, `prev_outdone`). A coluna
SVA mostra a propriedade equivalente na notação da aula. Nas linhas do
handshake, `req` e `ack` são de domínios diferentes; no TB, o evento de
amostragem é a própria borda do sinal.

| Grupo | Propriedade | Amostrada em | SVA equivalente |
|---|---|---|---|
| Entrada | a palavra aceita é a esperada; não há 17ª captura | `posedge CLK_A` | — |
| Saída | DATA_OUT na ordem e com o conteúdo esperados; não há 17ª entrega | `posedge CLK_B` | — |
| Saída | OUT_VALID e DATA_OUT parados enquanto OUT_READY = 0 | `posedge CLK_B` | `OUT_VALID && !OUT_READY \|=> OUT_VALID && $stable(DATA_OUT)` |
| Saída | OUT_VALID só com RX_DONE = 1 | `posedge CLK_B` | `OUT_VALID \|-> RX_DONE` |
| Saída | OUT_VALID sobe na mesma borda que RX_DONE | `posedge CLK_B` | `$rose(RX_DONE) \|-> OUT_VALID` |
| Saída | RX_DONE não cai sem reset | `posedge CLK_B` | `RX_DONE \|=> RX_DONE` |
| Saída | OUT_DONE só sobe depois da 16ª palavra | `posedge CLK_B` | `$rose(OUT_DONE) \|-> out_count == 16` |
| Handshake (interno) | REQ sobe só com ACK = 0; ACK sobe só com REQ = 1; REQ cai só com ACK = 1; ACK cai só com REQ = 0 | bordas de `req` e `ack` | `$rose(req) \|-> !ack`, `$rose(ack) \|-> req`, `$fell(req) \|-> ack`, `$fell(ack) \|-> !req` |
| Handshake (interno) | `tx_data` não muda com REQ ou ACK ativo (bundled-data) | cada mudança de `tx_data` | `req \|\| ack \|-> $stable(tx_data)` |
| Reset | `reset_sender_n` e `reset_receiver_n` sobem só na borda do próprio clock | subida de cada reset interno | — |
| Reset | 0,01 ns depois de RESET_N cair: resets internos, IN_READY, RX_DONE, OUT_VALID, OUT_DONE, REQ e ACK em 0 | `check_reset_values()` | — |
| Reset | depois da liberação: resets internos e IN_READY em 1 | `apply_reset()` | — |
| Fim da transferência | 16 capturas, 16 handshakes e 16 entregas; depois da 16ª palavra, OUT_DONE = 1, OUT_VALID = 0 e RX_DONE = 1 | `check_counts()`, `consume_outputs()` | — |
| Cobertura | nenhuma transição fora do diagrama das FSMs | cada mudança de estado | `illegal_bins` |

Ao todo são 37 comandos `assert`. Quando um falha, `fail()` conta o erro e o
reporta com `$error`, junto com o instante e o cenário; cada mensagem é única e
identifica a asserção. Com um erro persistente, a simulação para depois de 20
erros, e um watchdog encerra em 200 µs se algum cenário travar. Nos dois casos o
log termina com a tabela de cobertura e a linha `FALHA`.

**Vacuidade.** Uma asserção cujo antecedente nunca ocorre passa sem testar nada.
A tabela de cobertura (seção 3.6) mostra que os antecedentes foram exercitados:
por exemplo, os 61 ciclos com OUT_VALID = 1 e OUT_READY = 0 exercitaram a
asserção de estabilidade da saída, e os 13 resets contados exercitaram as de
reset.

**As asserções detectam erros de verdade.** Para conferir, plantamos 16 erros no
RTL, um de cada vez, e rodamos o testbench com a semente padrão. Ele detectou 15:

| Erro plantado | Primeira mensagem do log |
|---|---|
| Receiver: ACK cai sem esperar REQ cair | ACK caiu com REQ ainda ativo |
| Receiver: `rd_cnt` não avança | saída 1: esperado a501, recebido a500 |
| Receiver: ignora OUT_READY | saída 0: esperado a500, recebido a501 |
| Receiver: RX_DONE uma palavra antes | saída 15: esperado a50f, recebido xxxx |
| Receiver: OUT_DONE uma palavra antes | OUT_DONE ativo antes da 16a palavra |
| Receiver: bit 0 do dado invertido na escrita | saída 0: esperado a500, recebido a501 |
| Receiver: DATA_OUT lê a palavra seguinte | saída 0: esperado a500, recebido a501 |
| Receiver: RX_DONE não fica em 1 | OUT_VALID ativo antes de RX_DONE |
| Receiver: entrada do sincronizador de REQ presa em 0 | timeout da simulação |
| Sender: pula `S_REQ` | item de cobertura não previsto (S_LOAD -> S_WAIT_ACK_LOW) |
| Sender: `tx_data` recarregado com a palavra seguinte durante o REQ | saída 0: esperado a500, recebido a501 |
| Sender: IN_READY ativo depois de 16 palavras | palavra extra capturada na entrada: dead |
| Sender: não espera ACK subir | REQ caiu antes do ACK |
| Sender: não espera ACK cair | tx_data mudou durante o handshake |
| Sender: `wr_cnt` pula palavras | timeout da simulação |
| `reset_sync`: libera com 1 flip-flop em vez de 2 | não detectado |

O erro não detectado continua liberando o reset na borda do clock, só que uma
borda antes. O testbench confere que a liberação acontece em uma borda, mas não
em qual. Fica como limitação; o print do T1 (Figura 3.2) mostra a liberação na
2ª borda.

### 3.5 Semente

O testbench lê `+seed=N` (padrão 0) e imprime a semente na primeira linha do
`sim.log` e na linha do resultado. Todas as escolhas aleatórias (palavras de T4
a T6, esperas na entrada e OUT_READY na saída) usam essa semente, então qualquer
falha se repete rodando de novo com a semente do log (`make -f
Makefile.simulation sim SEED=N`).

A função `rnd(max)` sorteia um inteiro em [0, max] com a mesma conta do
`$urandom_range` do Icarus, mas com a semente do TB. Com seed = 0 ela reproduz a
sequência da versão do TB sem semente, por isso as ondas de T1–T6 documentadas
antes continuam valendo (VCD comparado sinal a sinal). O Icarus atualiza a
variável passada a `$urandom(rng)` a cada chamada; no padrão SystemVerilog o
argumento só define a semente, então esse ponto é específico do simulador.

As sementes de 0 a 40 e a 4000000000 passam, todas com cobertura de 29 de 29. O
`sim.log` da seed 0 sai igual byte a byte em máquinas diferentes (sha256
`25bf92f4…`).

### 3.6 Cobertura funcional

O Icarus não implementa `covergroup`, então a cobertura é medida por contadores
no próprio testbench (`cover_hit()`), separados por cenário. Os itens vêm do
plano de verificação:

- **ciclos em cada estado:** amostrados na borda de descida do clock de cada FSM, fora do reset;
- **transições:** contadas a cada mudança de estado fora do reset; uma transição que não está no diagrama da seção 2.3 é erro;
- **estado quando o reset chega:** estado de cada FSM no instante em que o reset interno ativa;
- **esperas:** ciclos com IN_VALID = 0 entre a 1ª e a 16ª palavra, e ciclos com OUT_VALID = 1 e OUT_READY = 0.

Tabela do `sim.log` (seed = 0):

| Item | T1 | T2 | T3 | T4 | T5 | T6 | T7 | Total |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| **Sender: ciclos em cada estado** | | | | | | | | |
| `S_CAPTURE` | 7 | 15 | 26 | 45 | 44 | 21 | 148 | 306 |
| `S_LOAD` | 0 | 16 | 5 | 16 | 16 | 16 | 35 | 104 |
| `S_REQ` | 0 | 110 | 32 | 108 | 64 | 97 | 231 | 642 |
| `S_WAIT_ACK_LOW` | 0 | 116 | 29 | 117 | 64 | 96 | 229 | 651 |
| `S_DONE` | 0 | 37 | 0 | 85 | 8 | 19 | 28 | 177 |
| **Sender: transições** | | | | | | | | |
| `S_CAPTURE` → `S_LOAD` | 0 | 1 | 1 | 1 | 1 | 1 | 6 | 11 |
| `S_LOAD` → `S_REQ` | 0 | 16 | 5 | 16 | 16 | 16 | 35 | 104 |
| `S_REQ` → `S_WAIT_ACK_LOW` | 0 | 16 | 4 | 16 | 16 | 16 | 33 | 101 |
| `S_WAIT_ACK_LOW` → `S_LOAD` | 0 | 15 | 4 | 15 | 15 | 15 | 30 | 94 |
| `S_WAIT_ACK_LOW` → `S_DONE` | 0 | 1 | 0 | 1 | 1 | 1 | 1 | 5 |
| **Sender: estado quando o reset chega (\*)** | | | | | | | | |
| `S_CAPTURE` | 0 | 0 | 0 | 1 | 0 | 0 | 1 | 2 |
| `S_LOAD` | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 1 |
| `S_REQ` | 0 | 0 | 1 | 0 | 0 | 0 | 2 | 3 |
| `S_WAIT_ACK_LOW` | 0 | 0 | 0 | 0 | 0 | 0 | 2 | 2 |
| `S_DONE` | 0 | 0 | 1 | 0 | 1 | 1 | 2 | 5 |
| **Receiver: ciclos em cada estado** | | | | | | | | |
| `S_WAIT_REQ` | 4 | 99 | 44 | 118 | 410 | 130 | 285 | 1090 |
| `S_WAIT_REQ_LOW` | 0 | 80 | 21 | 80 | 212 | 95 | 162 | 650 |
| `S_OUTPUT` | 0 | 17 | 0 | 58 | 32 | 17 | 17 | 141 |
| `S_FIM` | 0 | 11 | 0 | 3 | 3 | 4 | 4 | 25 |
| **Receiver: transições** | | | | | | | | |
| `S_WAIT_REQ` → `S_WAIT_REQ_LOW` | 0 | 16 | 5 | 16 | 16 | 16 | 34 | 103 |
| `S_WAIT_REQ_LOW` → `S_WAIT_REQ` | 0 | 15 | 4 | 15 | 15 | 15 | 30 | 94 |
| `S_WAIT_REQ_LOW` → `S_OUTPUT` | 0 | 1 | 0 | 1 | 1 | 1 | 2 | 6 |
| `S_OUTPUT` → `S_FIM` | 0 | 1 | 0 | 1 | 1 | 1 | 1 | 5 |
| **Receiver: estado quando o reset chega (\*)** | | | | | | | | |
| `S_WAIT_REQ` | 0 | 0 | 0 | 1 | 0 | 0 | 3 | 4 |
| `S_WAIT_REQ_LOW` | 0 | 0 | 1 | 0 | 0 | 0 | 2 | 3 |
| `S_OUTPUT` | 0 | 0 | 0 | 0 | 0 | 0 | 1 | 1 |
| `S_FIM` | 0 | 0 | 1 | 0 | 1 | 1 | 2 | 5 |
| **Esperas** | | | | | | | | |
| IN_VALID = 0 entre palavras (ciclos de CLK_A) | 0 | 0 | 0 | 21 | 24 | 0 | 0 | 45 |
| OUT_READY = 0 com OUT_VALID = 1 (ciclos de CLK_B) | 0 | 1 | 0 | 42 | 16 | 1 | 1 | 61 |

Itens cobertos: **29 de 29**, com todas as sementes testadas.

O único ciclo de espera na saída em T2, T6 e T7 é o primeiro com OUT_VALID = 1:
nessa borda o actor acabou de ver RX_DONE e ainda não ativou OUT_READY.

(\*) O reset conta na coluna do cenário que o aplica. No reset do início de um
cenário, o estado é o que o cenário anterior deixou: o `S_DONE` no início de T3
vem do fim de T2, por exemplo. O primeiro reset de T1 não entra na tabela,
porque antes dele as FSMs ainda não têm estado definido.

A tabela também mostra o papel de cada cenário: T3 e T7 cobrem o reset fora dos
estados de repouso, T4 e T5 cobrem as esperas, e o T7 é o único que dá reset em
`S_LOAD`, `S_WAIT_ACK_LOW` e `S_OUTPUT`. Cobertura de código (linhas, desvios,
toggles) não foi medida, porque o Icarus não a oferece. Como na aula, 100 % de
cobertura funcional não prova ausência de erros: só diz que os pontos do plano
foram exercitados.

### 3.7 Formas de onda

Prints do GTKWave do `Simulacao/tb_handshake_top.vcd` (seed = 0). Nas legendas,
o marcador principal é a linha vermelha e os marcadores A–D são as linhas
tracejadas. Para reabrir cada print com os marcadores:
`gtkwave Simulacao/tb_handshake_top.vcd scripts/<nome>.gtkw`.

| Item pedido | Figura |
|---|---|
| liberação do reset | 3.2 (T1) |
| (a) captura na entrada | 3.4 (T2, sem esperas) e 3.6 (T4, com esperas) |
| (b) ciclo completo REQ/ACK com os sincronizadores | 3.3 (T2) |
| (c) leitura com OUT_READY inativo | 3.7 (T4) |
| (d) RX_DONE e OUT_DONE | 3.4 (T2) e 3.7 (T4) |
| (e) reset no meio da transferência | 3.5 (T3) |

![T1: reset inicial e liberação síncrona](img/t1_reset.png)

_Figura 3.2 — T1, reset inicial e liberação síncrona (0 a 75 ns; CLK_A = 4,0 ns,
CLK_B = 5,7 ns). Marcador C: RESET_N cai (0,5 ns), e os dois resets internos caem
junto, sem esperar borda. Marcador vermelho: RESET_N sobe (23,91 ns), fora das
bordas de clock. Marcador A: `reset_sender_n` e IN_READY sobem na 2ª borda de
CLK_A (31,3 ns). Marcador B: `reset_receiver_n` sobe na 2ª borda de CLK_B
(35,05 ns). DATA_OUT aparece como `xxxx` porque a memória do Receiver não tem
reset; o valor só importa com OUT_VALID = 1._

![T2: handshake REQ/ACK de 4 fases](img/t2_handshake.png)

_Figura 3.3 — T2, primeiro handshake REQ/ACK de 4 fases (110 a 235 ns), palavra
`a500`. Marcador A: `tx_data` recebe a palavra em `S_LOAD` (123,3 ns), antes de
`req` subir (bundled-data). Marcador vermelho: fase 1, `req` sobe (127,3 ns).
Marcador B: fase 2, `ack` sobe (143,35 ns), depois de `req` passar pelos 2
flip-flops (`req_s` em 137,65 ns); na mesma borda o Receiver grava a palavra.
Marcador C: fase 3, `req` cai (159,3 ns), depois de `ack` passar pelos 2
flip-flops (`ack_s` em 151,3 ns). Marcador D: fase 4, `ack` cai (171,85 ns). O 2º
handshake começa com `tx_data = a501` em 187,3 ns._

![T2: captura, transferência e leitura sem esperas](img/t2_fluxo.png)

_Figura 3.4 — T2, captura, transferência e leitura sem esperas (0 a 1235 ns).
Marcadores A e B: 1ª e 16ª capturas (59,3 e 119,3 ns), em 16 bordas seguidas de
CLK_A. Marcador C: 1º `req` (127,3 ns); seguem 16 handshakes (`tx_data` de `a500`
a `a50f`). Marcador vermelho: RX_DONE e OUT_VALID sobem na mesma borda de CLK_B
(1078,15 ns). Marcador D: 16ª palavra aceita; OUT_DONE sobe e OUT_VALID cai
(1175,05 ns). Depois disso, IN_VALID = 1 com DATA_IN = `dead` é ignorado
(IN_READY = 0)._

![T3: reset no meio do handshake](img/t3_reset.png)

_Figura 3.5 — T3, reset assíncrono no meio do 5º handshake. Marcador A: o 5º
`ack` sobe (1613,95 ns). Marcador vermelho: RESET_N cai (1617,091 ns), fora das
bordas de clock; `req`, `ack`, `tx_data`, contadores e estados zeram na hora.
Marcadores B e C: liberação de `reset_sender_n` na 2ª borda de CLK_A (1663,3 ns)
e de `reset_receiver_n` na 2ª borda de CLK_B (1665,25 ns)._

![T4: entrada com IN_VALID inativo](img/t4_entrada.png)

_Figura 3.6 — T4, entrada com IN_VALID inativo (CLK_A = 10,0 ns, CLK_B =
14,3 ns). Marcador vermelho: IN_READY sobe com a liberação de `reset_sender_n`
(1722,3 ns). Marcador A: 1ª captura (1812,3 ns). Marcador B: 16ª captura
(2172,3 ns); IN_READY cai na mesma borda. Marcador C: 1º `req` (2192,3 ns). Entre
as capturas, IN_VALID fica em 0 com IN_READY = 1 e DATA_IN = `xxxx`, e nada é
gravado._

![T4: saída com OUT_READY inativo](img/t4_saida.png)

_Figura 3.7 — T4, saída com OUT_READY inativo. Marcador vermelho: RX_DONE e
OUT_VALID sobem na mesma borda de CLK_B (4560,95 ns). Marcador A: palavra 0
aceita (4589,55 ns). Marcador B: palavra 5 aceita (4861,25 ns); DATA_OUT passa a
`96ce`. Marcador C: palavra 6 aceita (5004,25 ns), depois de 9 ciclos com
OUT_READY = 0, a maior espera do T4; nesse intervalo DATA_OUT e OUT_VALID ficam
parados, o que o testbench confere por asserção._

## 4. Síntese lógica (Yosys)

### 4.1 Relatório de células
Síntese independente (`make -f Makefile.synth stat`, netlist achatada), Yosys 0.68+post da imagem do ORFS usada na rodada oficial. Relatórios em `SinteseLogica/yosys_stat_<plataforma>.txt` e netlists mapeadas em `SinteseLogica/handshake_top_nangate45_mapped.v` e `handshake_top_sky130hd_mapped.v`. Detalhes e comandos em [`sintese_yosys.md`](sintese_yosys.md).

| Recurso | Nangate45 | Sky130HD | Comentário |
|---|---|---|---|
| Células | 1756 | 1089 | sem os 6 marcadores de hierarquia (`$scopeinfo`) que o `yosys_stat_*.txt` lista junto com as células (1762 e 1095) |
| Flip-flops (total) | 563 | 563 | 2×256 (memórias) + 16 (`tx_data`) + 4×4 (contadores) + 7 (estados) + 8 (sincronizadores) + 4 (`req`, `ack`, `rx_done`, `out_done`) |
| Flip-flops com reset | 51 | 51 | 49 com reset e 2 com set assíncrono (bit do estado inicial de cada FSM, one-hot) |
| Flip-flops sem reset | 512 | 512 | memórias; na Sky130HD já com enable (`edfxtp_1`) |
| Multiplexadores | 567 `MUX2_X1` | 128 (74 `mux2i_1` + 54 `mux4_2`) | na Nangate45, 512 são o enable de escrita das memórias |
| Área total (µm²) | 4361,1 | 20977,6 | 59 % e 79 % em flip-flops |

### 4.2 Análise da netlist
- **Memórias:** 512 flip-flops sem reset. Na Nangate45, sem flip-flop com enable, cada bit tem um `MUX2_X1` que realimenta o valor fora da escrita; na Sky130HD o enable fica dentro do flip-flop. Os muxes de leitura 16:1 (`mem[tx_cnt]` e `mem[rd_cnt]`, 16 bits cada) viram portas AOI/OAI na síntese independente e `MUX2`/`mux4` na do ORFS.
- **Contadores:** quatro contadores de 4 bits com reset assíncrono; na síntese do ORFS aparecem como 14 meio-somadores (`HA_X1`).
- **FSMs:** o Yosys reconheceu as duas máquinas e as transições extraídas batem com os diagramas da seção 2.3. Ele recodificou as FSMs de binário para **one-hot** (5 e 4 bits) e removeu o bit do estado final (`S_DONE`, `S_FIM`), do qual não se sai e de que nenhuma saída depende: ficam 4 flip-flops no Sender e 3 no Receiver. O bit do estado inicial usa flip-flop com set assíncrono. Na netlist, o fio que sai de cada bit leva o nome do sinal que ele gera: `set_req` (S_REQ), `load_tx` (S_LOAD) e `clr_req` (S_WAIT_ACK_LOW) no Sender e `OUT_VALID` (S_OUTPUT) no Receiver; esses sinais não passam por nenhuma porta de decodificação.
- **Sincronizadores:** `u_req_sync`, `u_ack_sync`, `u_rst_sync_a` e `u_rst_sync_b` são cadeias de 2 flip-flops do mesmo domínio, com o Q do primeiro direto no D do segundo, sem lógica entre eles (esquemáticos em `docs/img/cdc_sync_mapped_nangate45.svg` e `docs/img/reset_sync_mapped_nangate45.svg`).
- **Independente × ORFS (Nangate45):** os mesmos 563 flip-flops; o ORFS chega a 1908 células e 4796,8 µm² (contra 1756 e 4361,1 µm²) porque preserva os muxes de leitura (921 `MUX2_X1`) e os somadores e já insere 175 buffers de fanout (`BUF_*` e `CLKBUF_X1`). Na Sky130HD a síntese independente usou células `lpflow_*`, que o ORFS proíbe; os números finais vêm do ORFS.

## 5. Síntese física (OpenROAD)

### 5.1 Restrições (SDC)
| Item | Nangate45 | Sky130HD |
|---|---|---|
| Período CLK_A (ns) | 4,0 | 10,0 |
| Período CLK_B (ns) | 5,7 | 14,3 |
| Atraso de E/S | 20% do período | 20% do período |
| Orçamento `req`/`ack` (`set_max_delay`) | 4,0 ns | 10,0 ns |
| Orçamento `tx_data` (`set_max_delay`) | 4,0 ns | 10,0 ns |
| Janela do handshake para `tx_data` (T_A + 2·T_B) | 15,4 ns | 38,6 ns |

**Exceções de temporização adotadas** (justificativa completa em [`sdc_cdc.md`](sdc_cdc.md)):
1. `set_false_path -from RESET_N`: entrada assíncrona; deassertion re-sincronizada. Os caminhos reset_sync → flip-flops continuam analisados (recovery/removal).
2. `set_max_delay -ignore_clock_latency` **só** nos sincronizadores: `u_sender.req → u_receiver.u_req_sync` e `u_receiver.ack → u_sender.u_ack_sync`, com orçamento igual ao menor período.
3. `set_max_delay -ignore_clock_latency` no barramento `u_sender.tx_data → u_receiver.mem` (bundled-data), com orçamento igual ao menor período, bem abaixo da janela de T_A + 2·T_B que o handshake garante antes da captura.
4. `set_false_path -hold` só nesses três caminhos: não há relação de fase, e o protocolo mantém `tx_data` estável até a captura.
5. **Não** foi usado `set_clock_groups -asynchronous` nem exceção de clock para clock: eles pegariam qualquer caminho entre os domínios, inclusive um cruzamento criado por engano. A netlist tem exatamente esses três cruzamentos (`make -f Makefile.synth cdc`); qualquer outro fica com a análise padrão e aparece como violação.

**Comparação com o `set_false_path` da aula 13.** A aula 13 (Synopsys, "Timing:
Multiple Clocks") parte de que o Design Compiler trata todos os clocks como
síncronos: ele monta um período-base comum e analisa a pior combinação de
bordas de lançamento e captura (slide 10-20). Entre clocks de fontes diferentes,
o slide 10-23 põe a metaestabilidade na conta do projetista (sincronizador de 2
flip-flops, FIFO de duas portas) e manda desligar a análise nos caminhos que
cruzam a fronteira, para a ferramenta não gastar esforço tentando "fechar
timing" neles. O exemplo do slide 10-25 faz isso de clock para clock:

```tcl
set_false_path -from [get_clocks CLKA] -to [get_clocks CLKB]
set_false_path -from [get_clocks CLKB] -to [get_clocks CLKA]
```

O ponto de partida é o mesmo aqui. Sem exceção, o OpenSTA também trata CLK_A e
CLK_B como síncronos: com 4,0 e 5,7 ns, a menor distância entre uma borda de
CLK_A e uma de CLK_B é o mdc dos períodos, 0,1 ns, e o setup dos cruzamentos
seria checado contra esse número, que não corresponde a nada físico. A
diferença está em como a análise é desligada. O SDC do projeto não usa o
`set_false_path` de clock para clock da aula, por três motivos:

1. **O barramento precisa de limite.** `tx_data` cruza sem sincronizador e o
   protocolo só funciona se ele chegar a `mem` antes da captura, ou seja, dentro
   da janela de T_A + 2·T_B. Com `set_false_path`, o caminho sai da análise e
   o placer e o roteador ficam livres para deixá-lo longo. Com `set_max_delay`
   ele continua analisado, com um orçamento (o menor período) bem abaixo da janela.
2. **Um cruzamento novo não pode sumir.** A exceção de clock para clock vale
   para qualquer caminho entre os domínios, inclusive um criado por engano no
   RTL. Aqui cada exceção nomeia origem e destino na netlist; o teste negativo
   de [`sdc_cdc.md`](sdc_cdc.md) (FSM do Receiver lendo `req` sem
   sincronizar) gera um caminho `u_sender.req → u_receiver.state` que fica com
   a relação de 0,1 ns e aparece como violação.
3. **O fio do controle continua curto.** O `set_max_delay` em `req` e `ack`
   mantém o 1º flip-flop de cada sincronizador perto da origem e a latência do
   handshake previsível; com `set_false_path`, nada impede que ele fique longe.

O `set_false_path` continua sendo usado onde a análise de fato não tem
significado: na porta `RESET_N` (assíncrona; a liberação é re-sincronizada por
`reset_sync`) e no hold dos três cruzamentos (`-hold`), onde não existe relação
de fase entre as bordas. A aula também indica o `check_timing` para achar
caminhos sem restrição (slide 10-27); o equivalente no OpenSTA é o
`check_setup -verbose` do `scripts/sta_signoff.tcl`.

**Conferência no layout final.** O `make -f Makefile.physical sta_cdc` lê o
`6_final.sdc` e os parasitas extraídos (`6_final.spef`) e relata os três
cruzamentos, os caminhos de resolução `sync_ff[0] → sync_ff[1]` e o pior slack do
design (`SinteseFisica/reports/<plataforma>/handshake/base/cdc_sta.rpt`):

| Caminho | Orçamento (ns), Nangate45 · Sky130HD | Atraso (ns) | Slack de setup (ns) | Hold |
|---|---|---|---|---|
| `req` → `u_req_sync.sync_ff[0]` | 4,0 · 10,0 | 0,107 · 0,376 | 3,860 · 9,509 | No paths found |
| `ack` → `u_ack_sync.sync_ff[0]` | 4,0 · 10,0 | 0,113 · 0,391 | 3,854 · 9,490 | No paths found |
| `tx_data` → `mem` (pior bit) | 4,0 · 10,0 | 0,207 · 0,760 | 3,762 · 8,956 | No paths found |

Os três caminhos aparecem no grupo `path delay` com o orçamento do SDC, e não no
grupo de CLK_A ou CLK_B com a relação de 0,1 ns, o que mostra que as exceções
pegaram as células certas. O pior bit do barramento chega em 0,207 ns
(Nangate45) e 0,760 ns (Sky130HD), contra janelas de 15,4 e 38,6 ns. No STA de
signoff (`sta_signoff.rpt`), o `check_setup -verbose` só aponta `RESET_N` sem
`set_input_delay`, que é esperado, e o `report_checks -unconstrained` não
mostra nenhum endpoint sem restrição: todos caem nos grupos CLK_A, CLK_B,
`path delay` (os três cruzamentos) ou `asynchronous` (recovery/removal dos
resets dentro de cada domínio).

### 5.2 Etapas do fluxo e layout final
O fluxo do ORFS executou floorplan, placement, CTS, roteamento global,
roteamento detalhado e finishing nas duas plataformas. As Figuras 5.1 a 5.4
mostram o layout ao fim de cada etapa e a Figura 5.5 mostra a posição dos
sincronizadores. Nas Figuras 5.1 a 5.4, a Nangate45 fica à esquerda e a Sky130HD
à direita, e cada painel mostra o die inteiro; por isso a escala muda de um
painel para o outro (o lado do die da Sky130HD é 2,2 vezes o da Nangate45). Na
Figura 5.5, a Nangate45 fica em cima, num recorte, e a Sky130HD embaixo, com o
die inteiro. Os números de área, temporização e utilização do layout final estão
na seção 5.3, e o layout final de cada plataforma (`6_final.gds`) está na pasta
de entrega.

![Floorplan nas duas plataformas](img/layout_floorplan.png)

_Figura 5.1 — Floorplan. Die quadrado de 113,5 µm (Nangate45) e 252,3 µm
(Sky130HD), com utilização-alvo do core de 40 % e 35 % e razão de aspecto 1
(`config.mk`). O core tem 77 linhas de células de 1,4 µm de altura na Nangate45
e 91 linhas de 2,72 µm na Sky130HD. As faixas são a malha de alimentação
(metal1, metal4 e metal7 na Nangate45; met1, met4 e met5 na Sky130HD, que também
exige tapcells)._

![Placement nas duas plataformas](img/layout_placement.png)

_Figura 5.2 — Placement, antes do CTS, com densidade-alvo de 0,60 (Nangate45) e
0,55 (Sky130HD). Os pinos do domínio A ficam na borda esquerda, os do domínio B
na direita e RESET_N no meio da borda de baixo (`io_constraints.tcl`). As
células ocupam a largura do core, com uma faixa livre em cima e embaixo._

![Árvores de clock nas duas plataformas](img/layout_clocks.png)

_Figura 5.3 — Árvores de clock no layout final: CLK_A em amarelo, entrando pela
esquerda, e CLK_B em vermelho, entrando pela direita. Cada árvore cobre só a
metade do layout em que fica o seu domínio: a de CLK_A, a metade do Sender, e a
de CLK_B, a do Receiver. O CTS inseriu 84 buffers (44 em CLK_A e 40 em CLK_B) e
55 cargas de balanceamento na Nangate45, e 54 buffers (29 e 25) e 40 cargas de
balanceamento na Sky130HD. O skew ficou em 0,003 / 0,003 ns na Nangate45 e 0,013
/ 0,006 ns na Sky130HD (CLK_A / CLK_B)._

![Layout final roteado nas duas plataformas](img/layout_routing.png)

_Figura 5.4 — Layout final roteado, sem a malha de alimentação e sem as fill
cells, para que os fios de sinal apareçam. Cada cor é uma camada de metal. O
Sender ocupa a metade esquerda, perto dos pinos de entrada, e o Receiver a
metade direita, perto dos pinos de saída. Na Sky130HD, as linhas tracejadas
verticais são as colunas de tapcells. DRC 0 e antena 0 nas duas plataformas._

![Sincronizadores no layout final](img/layout_sync.png)

_Figura 5.5 — Flip-flops dos sincronizadores no layout final: `u_req_sync` em
amarelo, `u_ack_sync` em vermelho, `u_rst_sync_a` em verde e `u_rst_sync_b` em
magenta. Na Nangate45 (recorte de x = 44 a 82 µm e y = 8 a 20 µm), os blocos
estreitos em verde-escuro são os buffers que o reparo de hold inseriu em cada
cadeia (`hold102` a `hold105`). Nas duas plataformas, os sincronizadores ficaram
perto do meio do layout, na fronteira entre o Sender e o Receiver, e na metade
de baixo, na direção do pino RESET_N. O FF2 de cada cadeia ficou a no
máximo 6,8 µm do FF1 na Nangate45 e 13,3 µm na Sky130HD, e a saída do FF1 vai
só para o FF2._

### 5.3 Resultados

Rodada de 10/12 (mesma imagem Docker do ORFS da rodada de 03/12; detalhes e reprodução em [`sintese_fisica.md`](sintese_fisica.md)). Tabela gerada por `make -f Makefile.physical compare` ([`comparacao_plataformas.md`](comparacao_plataformas.md)). O LEC dá `IDENTICAL` depois do resizer e no layout final, nas duas plataformas: o layout preserva a função da netlist sintetizada.

| Métrica | Nangate45 | Sky130HD |
|---|---|---|
| Área das células (µm²) | 4883,8 | 24384,6 |
| Área do die (µm²) | 12884,5 | 63675,5 |
| Utilização do core | 41,5 % | 39,7 % |
| Nº de células (sem fill/tap) | 1958 | 1126 |
| Flip-flops | 563 | 563 |
| WNS setup (ns) | +2,807 | +6,323 |
| TNS setup (ns) | 0 | 0 |
| Pior slack de hold (ns) | +0,001 | +0,247 |
| Pior slack de removal do reset (ns) | +0,011 | +0,182 |
| DRC / antena | 0 / 0 | 0 / 0 |
| Potência total (mW) | 1,45 | 3,91 |
| Buffers da árvore de clock (CTS) | 84 + 55 cargas de balanceamento | 54 + 40 cargas de balanceamento |
| Skew de clock (diferença de latência, sem a incerteza de 0,10 ns), CLK_A / CLK_B (ns) | 0,003 / 0,003 | 0,013 / 0,006 |
| Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B (ns) | 1,19 / 2,31 | 3,68 / 6,33 |

**Caminho crítico.** O período mínimo não é a fmax da lógica interna: o ORFS faz período − pior slack de cada clock, e nas duas plataformas o pior caminho de cada clock é uma saída, que inclui os 20 % de `set_output_delay`. Em CLK_A, o limite é `IN_READY` (`u_rst_sync_a.rst_ff[1]` → AND2 → saída; `in_ready = rst_n && state == S_CAPTURE`). Em CLK_B, é `DATA_OUT` (`rd_cnt` → buffers de fanout → mux de leitura 16:1 → saída). Na Nangate45, o caminho de `DATA_OUT[10]` chega em 1,07 ns, contra 4,46 ns de tempo exigido (5,7 − 0,10 de incerteza − 1,14 de atraso de saída), e quase metade desse atraso (0,52 ns) está nos 4 buffers que distribuem `rd_cnt[1]` para os muxes. Só com caminhos internos, o período mínimo cai para 0,82 / 0,78 ns na Nangate45 e 2,67 / 2,36 ns na Sky130HD (CLK_A / CLK_B; `sta_signoff.rpt`); o pior caminho registrador → registrador da Nangate45 é `u_sender.tx_cnt[0]` → `u_sender.tx_data[10]`, com 3,18 ns de slack. Registrar `IN_READY`, `OUT_VALID` e `DATA_OUT` tiraria a lógica do caminho de saída, mas atrasaria o protocolo em um ciclo. Detalhes em [`sintese_fisica.md`](sintese_fisica.md).

**Por que as plataformas diferem.** A Sky130HD ocupa 5,0 vezes a área de células da Nangate45 com o mesmo número de flip-flops. A Nangate45 é uma biblioteca acadêmica de 45 nm (FreePDK45), com linha de 1,4 µm e 10 camadas de metal; a Sky130HD é um PDK real de 130 nm, com linha de 2,72 µm e 5 camadas de metal mais o `li1`. Os flip-flops das memórias dominam a área nas duas (512 dos 563): na Sky130HD eles já têm enable (`edfxtp_1`, 71 % da área da síntese), e na Nangate45 o enable vira um `MUX2_X1` por bit. Por isso a Sky130HD tem menos células (1126 contra 1958) mas células maiores. Os períodos foram escolhidos por plataforma (4,0 / 5,7 ns e 10,0 / 14,3 ns), então os slacks em ns não se comparam diretamente; o período mínimo de CLK_B é 2,7 vezes maior na Sky130HD (6,33 contra 2,31 ns), o que reflete portas mais lentas e fios mais longos. A potência é 2,7 vezes maior na Sky130HD (3,91 contra 1,45 mW) mesmo com clocks 2,5 vezes mais lentos, pela capacitância maior das células e dos fios.

## 6. Limitações da STA em CDC

A análise estática de temporização (STA) parte de que todo caminho começa e
termina em bordas de clocks com relação de fase conhecida. Entre CLK_A e CLK_B
essa relação não existe, e o que o STA consegue dizer sobre os cruzamentos é
bem mais limitado do que nos caminhos de um só domínio. Esta seção lista o que
ele não cobre e onde cada lacuna foi tratada no projeto.

1. **Setup e hold entre os domínios não têm significado físico.** Sem
   exceções, o OpenSTA checaria os cruzamentos contra a menor distância entre
   bordas, 0,1 ns na Nangate45 (seção 5.1). Por isso o setup foi trocado por
   `set_max_delay` e o hold foi desligado nesses três caminhos. O slack que
   sobra no `cdc_sta.rpt` (3,76 a 3,86 ns na Nangate45) mede só o atraso de
   fio e lógica contra um orçamento escolhido pelo grupo; ele não diz que a
   transferência está correta.

2. **O STA não modela metaestabilidade nem calcula MTBF.** Para ele, o 1º
   flip-flop do sincronizador é um flip-flop comum. O que o relatório mostra é
   o slack do caminho `sync_ff[0] → sync_ff[1]`, que está no mesmo domínio e é
   analisado normalmente: é o tempo que sobra para o 1º flip-flop se resolver
   antes de o 2º amostrar. Ele vale 5,446 ns (`u_req_sync`, CLK_B) e 3,745 ns
   (`u_ack_sync`, CLK_A) na Nangate45, e 13,736 e 9,440 ns na Sky130HD. Na
   Nangate45 o reparo de hold pôs um buffer de 0,021 ns dentro de cada cadeia
   (`hold102` e `hold105`), o que reduz esse tempo de forma desprezível. O MTBF
   depende ainda das constantes de resolução do flip-flop (τ e T₀), que as
   bibliotecas `.lib` das duas plataformas não trazem, então não foi calculado.

3. **O STA não confere a estrutura do cruzamento.** Ele não sabe se um sinal
   que cruza passa por um sincronizador, se sai de flip-flop ou de lógica
   combinacional (risco de glitch), nem se dois sinais sincronizados
   separadamente reconvergem. Essa checagem foi feita fora do STA: o
   `scripts/cdc_scan.py` (`make -f Makefile.synth cdc`) percorre a netlist e
   lista todos os caminhos entre flip-flops de domínios diferentes, que são só
   os três esperados (`req`, `ack` e `tx_data`). Como cada exceção do SDC nomeia
   origem e destino, um cruzamento novo fica sem exceção e aparece como violação
   no STA (teste negativo em [`sdc_cdc.md`](sdc_cdc.md)).

4. **O STA não conhece o protocolo.** A captura correta de `tx_data` sem
   sincronizador depende de uma ordem de eventos: o dado muda só com
   REQ = ACK = 0, fica estável antes de REQ subir e só é lido depois de REQ
   passar pelo sincronizador. O STA não vê nada disso. A janela de
   T_A + 2·T_B foi calculada à mão e o SDC para o fluxo se o orçamento do
   barramento não couber nela, mas quem confere a ordem é a simulação: o
   testbench do topo tem asserções para cada fase do handshake (REQ só sobe com
   ACK = 0, ACK só sobe com REQ = 1, REQ só cai depois do ACK, ACK só cai depois
   de REQ) e uma que falha se `tx_data` mudar com REQ ou ACK ativos.

5. **`-ignore_clock_latency` tira a diferença entre as árvores de clock da
   conta.** Sem relação de fase, a latência de cada árvore não tem significado
   no cruzamento, mas ela ainda desloca o instante real de lançamento e de
   captura. O STA não checa essa diferença; ela é coberta pela sobra entre o
   orçamento e a janela do barramento (11,4 ns na Nangate45 e 28,6 ns na
   Sky130HD), muito maior que a latência das árvores depois do CTS (cerca de
   0,12 ns na Nangate45 e 0,53 ns na Sky130HD, `report_clock_skew` do
   `sta_signoff.rpt`).

6. **O reset sai da análise na porta.** `set_false_path -from RESET_N` exclui
   o caminho da porta até os `reset_sync`. Os caminhos de cada `reset_sync` até
   os flip-flops do seu domínio continuam analisados (grupo `asynchronous`,
   recovery e removal), mas o STA não diz nada sobre a ordem em que os dois
   domínios saem do reset. Isso é seguro pelo projeto (as duas FSMs começam em
   estados de espera, com REQ = ACK = 0) e foi verificado em simulação pelos
   cenários de reset (T1, T3 e T7, este com reset em cada estado das duas FSMs).

7. **A simulação também não prova CDC.** A simulação RTL não tem atrasos nem
   metaestabilidade: um flip-flop amostra o valor novo ou o antigo, nunca um
   valor intermediário. O que ela mostra é que o protocolo funciona para muitas
   relações de fase entre os clocks (pares de períodos com mdc de 0,1 ns e o
   cenário T6, com 10,0 e 10,1 ns). Uma verificação completa usaria uma
   ferramenta de CDC dedicada, que confere estrutura e protocolo juntos;
   o grupo não teve acesso a uma.

Em resumo, o STA garante que os três cruzamentos têm atraso limitado e que o
caminho de resolução de cada sincronizador tem quase um período de folga. A
correção da transferência vem da arquitetura (sincronizadores de 2 flip-flops e
bundled-data com handshake de 4 fases), conferida pela varredura estrutural da
netlist e pelas asserções da simulação.

## 7. Dificuldades encontradas

1. **Restringir os cruzamentos sem esconder caminhos.** Sem exceções, o STA
   mede os cruzamentos contra 0,1 ns, o mdc dos períodos; com
   `set_clock_groups -asynchronous`, todos sairiam da análise, como o enunciado
   alerta. A saída foi uma exceção por caminho, nomeando origem e destino
   (`set_max_delay -ignore_clock_latency` no setup e `set_false_path -hold`),
   junto com uma varredura da netlist que confirma que só existem os três
   cruzamentos esperados (seções 5.1 e 6).

2. **Síntese independente × síntese do ORFS.** Na Sky130HD, o Yosys sozinho usou
   células `lpflow_*`, que o ORFS não permite. Os números finais dessa
   plataforma vêm da síntese do ORFS (seção 4.2).

3. **Ler o "período mínimo" do ORFS.** O valor estimado pelo ORFS (período −
   pior slack) é limitado pelos caminhos de saída, IN_READY e DATA_OUT, que
   incluem o atraso de saída do SDC, e não pela lógica interna. Foi preciso
   separar os caminhos internos com o STA de signoff para interpretar o número
   (seção 5.3).

4. **Limitações do simulador.** O Icarus Verilog 12 não aceita asserções
   concorrentes nem `covergroup`. As propriedades foram escritas como asserções
   imediatas e a cobertura como contadores (seções 3.4 e 3.6). Para introduzir a
   semente sem mudar as ondas já documentadas, foi preciso reproduzir a conta
   do `$urandom_range` do Icarus (seção 3.5).

5. **Interpretar o enunciado.** A frase "a interface externa de saída só começa
   a disponibilizar palavras após RX_DONE" deixava em aberto se era preciso um
   ciclo entre RX_DONE e OUT_VALID. O grupo decidiu que os dois sobem na mesma
   borda e o testbench confere isso em todos os cenários (seção 2.4).

6. **Ambiente de execução.** As ferramentas rodam em Linux (na VM da disciplina
   ou em Docker), e parte do grupo trabalhava no Windows, sem `make`.
   Para garantir que os resultados não dependem da máquina, o `sim.log` foi
   comparado por sha256 em máquinas diferentes, e o ORFS foi rodado sempre com a
   mesma imagem Docker.

## 8. Conclusão

O circuito atende ao enunciado: Sender e Receiver com FSMs de Moore, memórias
de 16 × 16 bits em flip-flops, contadores para captura, transferência e
leitura, sincronizadores de 2 flip-flops nos sinais de controle e barramento
*bundled-data* sem sincronizador, que só muda com REQ = ACK = 0.

A verificação funcional cobre os cenários pedidos e um cenário de reset em cada
estado: os sete cenários passam com 42 sementes, as 37 asserções vigiam o
protocolo e os resets, a cobertura funcional fecha em 29 de 29 itens, e o
testbench detectou 15 de 16 erros plantados no RTL (seção 3.4). Na síntese
lógica, as duas plataformas têm os mesmos 563 flip-flops e só os três
cruzamentos esperados (`req`, `ack` e `tx_data`). Na síntese física, as duas
fecham com slack de setup positivo (+2,807 ns na Nangate45 e +6,323 ns na
Sky130HD), DRC 0 e LEC `IDENTICAL`. A Sky130HD ocupa 5,0 vezes a área de células
da Nangate45 e consome 2,7 vezes a potência mesmo com clocks 2,5 vezes mais
lentos, reflexo do nó de 130 nm contra 45 nm.

A principal lição do trabalho é que a correção de um cruzamento de domínio vem
da arquitetura, e não do STA. O STA só limita o atraso dos três caminhos e mede
a folga de cada sincronizador; a ausência de metaestabilidade propagada e a
ordem do protocolo dependem dos sincronizadores, do handshake de 4 fases e da
regra do *bundled-data*, conferidos pela varredura da netlist e pelas asserções
da simulação. Entre as soluções da aula 14 (seção 2.5), o handshake de 4 fases é
o mais lento por palavra, mas não depende da razão entre os clocks e só
sincroniza dois sinais de 1 bit.
