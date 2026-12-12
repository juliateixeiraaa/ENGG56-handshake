# Relatório Técnico — Sistema de Comunicação com Handshake Assíncrono

**ENGG56 — Projeto de Circuitos Integrados Digitais — 2026.2 — UFBA**
**Prof.:** Wagner L. A. de Oliveira
**Grupo:** Amanda Bastos de Melo Correia, Júlia Teixeira Gonçalves, Maria Clara Andrade Magalhães Paternostro D'Oliveira

> Esqueleto do relatório. Trechos em _itálico_ ou marcados com **TODO** devem
> ser preenchidos com os resultados obtidos na VM.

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

A seção 2 descreve a arquitetura e as decisões de projeto; a seção 3, a
verificação; as seções 4 e 5, as sínteses lógica e física; a seção 6 discute os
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
síntese os recodifica em one-hot (seção 2.4). A linha DEFAULT dá o valor das
saídas fora dos estados que as ativam; as ações entre colchetes acontecem na
transição.

| | Receiver |
|---|---|
| Entradas da FSM | `req_s` (REQ depois do sincronizador `u_req_sync`), OUT_READY, `rx_cnt == 15`, `rd_cnt == 15` |
| Saídas | ACK (para o domínio A), RX_DONE, OUT_VALID, DATA_OUT, OUT_DONE |
| Registradores | `state` (2 bits), `mem` (16 × 16 bits, sem reset), `rx_cnt` e `rd_cnt` (4 bits), `ack`, `rx_done`, `out_done` |
| Parâmetros | WIDTH = 16, DEPTH = 16, SYNC_STAGES = 2 |
| Estado inicial | WAIT_REQ (seta de reset, `rst_n = 0`) |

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
IN_VALID = 1 e a grava em `mem[wr_cnt]`; a 16ª palavra leva a LOAD. LOAD copia `mem[tx_cnt]` para `tx_data` e passa sempre a REQ. REQ
espera o ACK sincronizado (`ack_s`) subir e WAIT_ACK_LOW espera ele cair; ao
cair, `tx_cnt` avança e a máquina volta a LOAD para a próxima palavra ou, depois
da 16ª, vai para DONE, onde fica até o reset.

IN_READY é decodificado do estado (e forçado a 0 durante o reset). REQ sai de
flip-flop, como o ACK do Receiver, porque cruza para o domínio B: o decodificador
gera `set_req` em REQ e `clr_req` em WAIT_ACK_LOW, e o flip-flop muda na borda
seguinte. Assim `tx_data`, carregado na borda que sai de LOAD, já está estável um
ciclo de CLK_A antes de REQ subir, e só volta a mudar no próximo LOAD,
quando REQ = 0 e o ACK já caiu.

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
  (tabela da seção Máquinas de estados de `docs/sintese_yosys.md`).
- **RX_DONE × OUT_VALID na mesma borda de CLK_B:** a seção 9 do enunciado diz que
  "A interface externa de saída só começa a disponibilizar palavras após RX_DONE
  indicar a recepção integral do bloco." A dúvida do grupo era se esse "após" exige
  pelo menos um ciclo de CLK_B entre RX_DONE e OUT_VALID. No Receiver, a transição
  para OUTPUT e a subida de RX_DONE acontecem na mesma borda, e OUT_VALID é uma
  saída de Moore do estado OUTPUT; logo nenhuma palavra é oferecida antes de
  RX_DONE = 1. O testbench confirma, em todos os cenários, que OUT_VALID nunca sobe
  antes de RX_DONE e que sobe na mesma borda. Acrescentar um estado de espera de
  1 ciclo antes de OUTPUT foi considerado e descartado: atrasaria a saída sem mudar
  a funcionalidade. Decisão tomada pelo grupo em 22/11.

## 3. Verificação funcional

### 3.1 Ambiente
_Icarus Verilog (`-g2012`) + GTKWave. Clocks com períodos distintos e fases iniciais diferentes._

Os períodos de cada cenário foram escolhidos com mdc(T_A, T_B) = 0,1 ns, para
que a fase relativa entre as bordas de CLK_A e CLK_B passe por muitos valores
distintos antes de se repetir. Em simulação RTL não há atrasos, então só a
razão e a fase entre os clocks importam. Os pares de T2 e T4 coincidem com os do
SDC (Nangate45 e Sky130HD) por rastreabilidade, não por exigência de temporização.

| Cenário | CLK_A (ns) | CLK_B (ns) | Razão | Fases distintas | Repete a cada |
|---|---|---|---|---|---|
| T1, T2, T3 | 4,0 | 5,7 | 40:57 | 40 | 228 ns |
| T4 | 10,0 | 14,3 | 100:143 | 100 | 1430 ns |
| T5 | 23,3 | 7,0 | 233:70 | 70 | 1631 ns |
| T6 | 10,0 | 10,1 | 100:101 | 100 | 1010 ns |

Fases iniciais: os clocks começam com atrasos diferentes (`#1.3` para CLK_A e
`#3.7` para CLK_B no testbench). Com os períodos de T1, a primeira borda de
subida de CLK_A ocorre em 3,3 ns e a de CLK_B em 6,55 ns. Nas trocas de período
entre cenários, os clocks continuam rodando, então a fase não é reiniciada.

### 3.2 Cenários

| Cenário | Descrição | Resultado |
|---|---|---|
| T1 | Reset inicial e liberação síncrona | **TODO** |
| T2 | Fluxo sem esperas; IN_VALID extra ignorado | **TODO** |
| T3 | Reset assíncrono durante o handshake | **TODO** |
| T4 | Esperas aleatórias em IN_VALID e OUT_READY | **TODO** |
| T5 | Clocks invertidos (A lento, B rápido) | **TODO** |
| T6 | Clocks quase iguais (10,0 / 10,1 ns) | **TODO** |

### 3.3 Formas de onda
_Prints com legenda: (a) captura na entrada, (b) um ciclo completo REQ/ACK
mostrando os sincronizadores, (c) leitura com OUT_READY inativo, (d) RX_DONE e
OUT_DONE, (e) reset no meio da transferência._

## 4. Síntese lógica (Yosys)

### 4.1 Relatório de células
Síntese independente (`make -f Makefile.synth stat`, netlist achatada), Yosys 0.68+post da imagem do ORFS usada na rodada oficial. Detalhes e comandos em [`sintese_yosys.md`](sintese_yosys.md).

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
- **FSMs:** o Yosys reconheceu as duas máquinas e as transições extraídas batem com os diagramas da seção 2.3. Ele recodificou as FSMs de binário para **one-hot** (5 e 4 bits) e removeu o bit do estado final (`S_DONE`, `S_FIM`), do qual não se sai e de que nenhuma saída depende: ficam 4 flip-flops no Sender e 3 no Receiver. O bit do estado inicial usa flip-flop com set assíncrono.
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

### 5.2 Etapas do fluxo
Prints do floorplan, do placement, das árvores de clock (CTS) e do roteamento nas duas plataformas, com legenda, em [`layout.md`](layout.md) (`docs/img/layout_<plataforma>_<etapa>.png`, gerados por `scripts/layout_images.tcl`).

- **Floorplan:** die quadrado de 113,5 µm (Nangate45) e 252,3 µm (Sky130HD). Pinos do domínio A na esquerda, do domínio B na direita e `RESET_N` embaixo (`io_constraints.tcl`). Malha de alimentação em metal1/metal4/metal7 na Nangate45 e met1/met4/met5 na Sky130HD, que também exige tapcells.
- **Placement e CTS:** o Sender fica do lado dos pinos de entrada e o Receiver do lado dos de saída. A árvore de `CLK_A` cobre só a metade do Sender e a de `CLK_B` só a do Receiver.
- **Roteamento:** DRC 0 e antena 0 nas duas plataformas.
- **Sincronizadores:** FF1 e FF2 de cada cadeia ficaram a no máximo 6,8 µm um do outro na Nangate45 e 13,3 µm na Sky130HD (cerca de 6 % do lado do die, no máximo), com a saída do FF1 ligada só ao FF2 (tabelas em [`sintese_fisica.md`](sintese_fisica.md)).

### 5.3 Resultados

Rodada de 10/12 sobre o RTL refatorado (mesma imagem Docker do ORFS da rodada de 03/12; detalhes e reprodução em [`sintese_fisica.md`](sintese_fisica.md)). Tabela gerada por `make -f Makefile.physical compare` ([`comparacao_plataformas.md`](comparacao_plataformas.md)). O LEC dá `IDENTICAL` depois do resizer e no layout final, nas duas plataformas: o layout preserva a função da netlist sintetizada. Que a refatoração manteve o comportamento do RTL anterior é mostrado pela simulação: o testbench do topo dá o mesmo `sim.log` com o RTL da `main` e com o da `refatora-fsm`.

| Métrica | Nangate45 | Sky130HD |
|---|---|---|
| Área das células (µm²) | 4883,8 | 24384,6 |
| Área do die (µm²) | 12884,5 | 63675,5 |
| Utilização do core | 41,5 % | 39,7 % |
| Nº de células (sem fill/tap) | 1958 | 1126 |
| Flip-flops | 563 | 563 |
| WNS setup (ns) | +2,807 | +6,323 |
| TNS setup (ns) | 0 | 0 |
| Pior slack hold (ns) | +0,001 | +0,182 |
| DRC / antena | 0 / 0 | 0 / 0 |
| Potência total (mW) | 1,45 | 3,91 |
| Buffers da árvore de clock (CTS) | 84 + 55 cargas de balanceamento | 54 + 40 cargas de balanceamento |
| Skew de clock, CLK_A / CLK_B (ns) | 0,003 / 0,003 | 0,013 / 0,006 |
| Período mínimo estimado pelo ORFS (período − pior slack), CLK_A / CLK_B (ns) | 1,19 / 2,31 | 3,68 / 6,33 |

**Caminho crítico.** O período mínimo não é a fmax da lógica interna: o ORFS faz período − pior slack de cada clock, e nas duas plataformas o pior caminho de cada clock é uma saída, que inclui os 20 % de `set_output_delay`. Em CLK_A, o limite é `IN_READY` (`u_rst_sync_a.rst_ff[1]` → AND2 → saída; `in_ready = rst_n && state == S_CAPTURE`). Em CLK_B, é `DATA_OUT` (`rd_cnt` → buffers de fanout → mux de leitura 16:1 → saída). Na Nangate45, o caminho de `DATA_OUT[10]` chega em 1,07 ns, contra 4,46 ns de tempo exigido (5,7 − 0,10 de incerteza − 1,14 de atraso de saída), e quase metade desse atraso (0,52 ns) está nos 4 buffers que distribuem `rd_cnt[1]` para os muxes. Só com caminhos internos, o período mínimo cai para 0,82 / 0,78 ns na Nangate45 e 2,67 / 2,36 ns na Sky130HD (CLK_A / CLK_B; `sta_signoff.rpt`); o pior caminho registrador → registrador da Nangate45 é `u_sender.tx_cnt[0]` → `u_sender.tx_data[10]`, com 3,18 ns de slack. Registrar `IN_READY`, `OUT_VALID` e `DATA_OUT` tiraria a lógica do caminho de saída, mas atrasaria o protocolo em um ciclo; fica como trabalho futuro. Detalhes em [`sintese_fisica.md`](sintese_fisica.md).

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
_Listar._

## 8. Conclusão
_Resumo dos resultados e do que foi aprendido._
