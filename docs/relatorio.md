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
_Copiar/ajustar a tabela de interface do README. Parâmetros: WIDTH = 16, DEPTH = 16, SYNC_STAGES = 2._

### 2.3 Máquinas de estados
- **Sender:** CAPTURE → LOAD → REQ → WAIT_ACK_LOW → (LOAD | DONE)
- **Receiver:** WAIT_REQ → WAIT_REQ_LOW → (WAIT_REQ | OUTPUT) → FIM
  (o estado final se chama FIM para não confundir com a saída OUT_DONE)

![FSM do Receiver](img/fsm_receiver.png)

Máquina de Moore com 4 estados, codificados em binário (2 bits) no RTL; a
síntese os recodifica em one-hot (seção 2.4). A linha DEFAULT
dá o valor das saídas fora dos estados que as ativam; as ações entre colchetes
acontecem na transição. ACK, RX_DONE e OUT_DONE saem de flip-flop: o ACK porque
cruza para o domínio A (o decodificador gera `set_ack` na transição
WAIT_REQ → WAIT_REQ_LOW e `clr_ack` na saída desse estado).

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
- _Outras decisões/alternativas consideradas._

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
| Células | 1756 | 1089 | |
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
- _O STA analisa caminhos entre flip-flops com relação de clock conhecida; entre clocks assíncronos o resultado de setup/hold "padrão" não tem significado físico, por isso as exceções da seção 5.1._
- _O STA não modela metaestabilidade nem prova MTBF; não verifica se o sinal que cruza vem de flip-flop, se há reconvergência ou se o protocolo bundled-data é respeitado._
- _`set_max_delay` garante só um limite de atraso de fio/lógica; a correção do protocolo depende da arquitetura e foi demonstrada por simulação._
- _O tempo de resolução da metaestabilidade vem do caminho `sync_ff[0] → sync_ff[1]` (mesmo domínio), não do fio que cruza; o STA mostra só o slack desse caminho, sem calcular o MTBF (ver `sdc_cdc.md`, seção 4a)._
- _Ferramentas de CDC dedicadas não estavam disponíveis na VM._

## 7. Dificuldades encontradas
_Listar._

## 8. Conclusão
_Resumo dos resultados e do que foi aprendido._
