# Síntese lógica (Yosys): relatório de células e inspeção da netlist

Tarefa: **Yosys: síntese do topo, relatório de células e inspeção da netlist** · feita em 04/12/2026, refeita em 11/12/2026 com as FSMs novas
Base: `refatora-fsm` em `0384185` · Ferramenta: Yosys 0.68+post da imagem Docker oficial do ORFS (`openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253`), a mesma da rodada do fluxo físico (PR #20)

## Como reproduzir

```bash
docker run --rm -it -u $(id -u):$(id -g) -v "$PWD":/work -w /work \
  openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253 bash
# dentro do container:
source /OpenROAD-flow-scripts/env.sh
export ORFS_DIR=/OpenROAD-flow-scripts
make -f Makefile.synth stat                     # -> SinteseLogica/yosys_stat_nangate45.txt (e _hier.txt) e handshake_top_nangate45_mapped.v
make -f Makefile.synth stat PLATFORM=sky130hd   # -> SinteseLogica/yosys_stat_sky130hd.txt e handshake_top_sky130hd_mapped.v
make -f Makefile.synth cdc                      # -> SinteseLogica/cdc_nangate45.txt (idem com PLATFORM=sky130hd)
make -f Makefile.physical synth                 # síntese do ORFS (a netlist do view_orfs)
```

O alvo `stat` faz a síntese independente: `synth -top handshake_top`, mapeamento dos flip-flops (`dfflibmap`) e da lógica (`abc`) na biblioteca da plataforma, e `stat` hierárquico e achatado. A netlist achatada e mapeada fica em `SinteseLogica/handshake_top_<plataforma>_mapped.v` (versionada; gerada em 12/12 na mesma imagem, com o `stat` idêntico ao commitado). Com outra versão do Yosys o resultado muda: o Yosys 0.33 dá 561 flip-flops. Os alvos `view_rtl`, `view_mapped` e `view_orfs` abrem o mesmo resultado no visualizador do Yosys.

Os esquemáticos dos sincronizadores (abaixo) são a saída do `view_mapped` gravada em arquivo em vez de aberta na tela:

```bash
LIB=/OpenROAD-flow-scripts/flow/platforms/nangate45/lib/NangateOpenCellLibrary_typical.lib
yosys -p "read_verilog -sv SystemVerilog/{cdc_sync,reset_sync,sender,receiver,handshake_top}.sv; \
  synth -top handshake_top; dfflibmap -liberty $LIB; abc -liberty $LIB; opt_clean; \
  show -format dot -prefix cdc_sync -notitle *cdc_sync*; show -format dot -prefix reset_sync -notitle *reset_sync*"
dot -Tsvg cdc_sync.dot -o docs/img/cdc_sync_mapped_nangate45.svg      # Graphviz
dot -Tsvg reset_sync.dot -o docs/img/reset_sync_mapped_nangate45.svg
```

## Resultado

Sem erros. Os únicos avisos são do ABC ("network is combinational", "multi-output cells"), normais nesse mapeamento.

### Relatório de células (síntese independente, achatada)

| Recurso | Nangate45 | Sky130HD |
|---|---|---|
| Células | 1756 | 1089 |
| Flip-flops (total) | **563** | **563** |
| – com reset assíncrono | 49 `DFFR_X1` + 2 `DFFS_X1` | 49 `dfrtp_1` + 2 `dfstp_2` |
| – sem reset (memórias 16×16 do Sender e do Receiver) | 512 `DFF_X1` | 512 `edfxtp_1` (flip-flop com enable) |
| Multiplexadores | 567 `MUX2_X1` | 74 `mux2i_1` + 54 `mux4_2` |
| Área total (µm²) | 4361,1 | 20977,6 |
| Área em flip-flops | 2586,6 (59 %) | 16653,5 (79 %) |

As contagens não incluem os 6 marcadores de hierarquia (`$scopeinfo`) que o Yosys lista junto com as células. Por módulo (Nangate45, relatório hierárquico): Sender 2211,5 µm², Receiver 2107,0 µm², cada `cdc_sync` e cada `reset_sync` 10,6 µm² (2 flip-flops).

### Flip-flops por registrador

Contados na netlist do `make cdc` e na do ORFS (`1_2_yosys.v`), que mantêm o nome do registrador do RTL em cada flip-flop. As duas dão a mesma contagem, nas duas plataformas.

| Função | Registrador | CLK_A | CLK_B | Célula (Nangate45 / Sky130HD) |
|---|---|---|---|---|
| Memória | `u_sender.mem` / `u_receiver.mem` | 256 | 256 | `DFF_X1` / `edfxtp_1` (sem reset) |
| Contadores (4 bits cada) | `u_sender.wr_cnt`, `u_sender.tx_cnt` / `u_receiver.rx_cnt`, `u_receiver.rd_cnt` | 8 | 8 | `DFFR_X1` / `dfrtp_1` |
| Estados das FSMs | `u_sender.state` / `u_receiver.state` | 4 | 3 | `DFFR_X1` / `dfrtp_1`; `state[0]` é `DFFS_X1` / `dfstp_2` |
| Sincronizadores de ACK e REQ | `u_sender.u_ack_sync.sync_ff` / `u_receiver.u_req_sync.sync_ff` | 2 | 2 | `DFFR_X1` / `dfrtp_1` |
| Sincronizadores de reset | `u_rst_sync_a.rst_ff` / `u_rst_sync_b.rst_ff` | 2 | 2 | `DFFR_X1` / `dfrtp_1` |
| Dado enviado | `u_sender.tx_data` | 16 | – | `DFFR_X1` / `dfrtp_1` |
| REQ e ACK | `u_sender.req` / `u_receiver.ack` | 1 | 1 | `DFFR_X1` / `dfrtp_1` |
| Indicadores de fim | `u_receiver.rx_done`, `u_receiver.out_done` | – | 2 | `DFFR_X1` / `dfrtp_1` |
| **Total (563)** | | **289** | **274** | |

### Cruzamentos de domínio (`make cdc`)

Só aparecem os três cruzamentos previstos, iguais nas duas plataformas:

| Sentido | Origem → destino | Caminhos |
|---|---|---|
| CLK_A → CLK_B | `u_sender.req` → `u_receiver.u_req_sync` | 1 |
| CLK_A → CLK_B | `u_sender.tx_data` → `u_receiver.mem` (bundled-data) | 256 |
| CLK_B → CLK_A | `u_receiver.ack` → `u_sender.u_ack_sync` | 1 |

## Inspeção da netlist

### Memórias e multiplexadores

- **Escrita.** Os 512 bits das duas memórias não têm reset (decisão de projeto, seção 2.4 do relatório). Na Nangate45 o flip-flop não tem enable, então cada bit ganha um `MUX2_X1` na entrada que realimenta o valor quando não há escrita: são 512 dos 567 `MUX2_X1`. Na Sky130HD o enable fica dentro do flip-flop (`edfxtp_1`) e esses muxes somem, por isso a fração de área em flip-flops sobe para 79 %.
- **Leitura.** `tx_data <= mem[tx_cnt]` (Sender) e `data_out = mem[rd_cnt]` (Receiver) são muxes 16:1 de 16 bits. Na síntese independente o ABC os mapeia em portas AOI/OAI (129 `AOI221_X1`, 31 `AOI222_X1`, ...) na Nangate45 e em `mux4_2`/`a221oi_1` na Sky130HD.

### Contadores

São quatro contadores de 4 bits (`wr_cnt`, `tx_cnt`, `rx_cnt`, `rd_cnt`), todos com reset assíncrono. Na síntese do ORFS aparecem como 14 meio-somadores (`HA_X1` / `ha_1`) mais os 16 flip-flops; na síntese independente o ABC desfaz os somadores em `XNOR2`/AOI.

### Máquinas de estados

O Yosys reconheceu as duas FSMs (`fsm_detect`) e extraiu as transições do RTL. As tabelas do log (`SinteseLogica/yosys_nangate45.log`, seção FSM_EXTRACT) batem com os diagramas do README:

| FSM | Transições extraídas |
|---|---|
| Sender | CAPTURE → LOAD quando a 16ª palavra é capturada; LOAD → REQ; REQ → WAIT_ACK_LOW com `ack_s`; WAIT_ACK_LOW → LOAD (ainda há palavras) ou DONE (`tx_cnt` no fim) quando `ack_s` cai; DONE fica em DONE |
| Receiver | WAIT_REQ → WAIT_REQ_LOW com `req_s`; WAIT_REQ_LOW → WAIT_REQ ou OUTPUT (`rx_cnt` no fim) quando `req_s` cai; OUTPUT → FIM na 16ª palavra aceita; FIM fica em FIM |

**Codificação.** No RTL as FSMs são binárias (3 bits no Sender, 2 no Receiver). O Yosys as recodificou em **one-hot** (`fsm_recode`, codificação `auto`): 5 bits no Sender e 4 no Receiver. Em seguida removeu o bit do estado final de cada uma (`S_DONE` e `S_FIM`): nenhuma saída depende dele, e "todos os outros bits em 0" já identifica o estado final, do qual não se sai. Sobram **4 flip-flops no Sender e 3 no Receiver**. O bit do estado de reset (`S_CAPTURE` e `S_WAIT_REQ`) começa em 1, por isso é um flip-flop com *set* assíncrono (`DFFS_X1` / `dfstp_2`); os outros usam *reset*.

| Bit na netlist | Sender | Receiver |
|---|---|---|
| `state[0]` (1 no reset) | `S_CAPTURE` | `S_WAIT_REQ` |
| `state[1]` | removido (`S_DONE`) | `S_OUTPUT` |
| `state[2]` | `S_REQ` | `S_WAIT_REQ_LOW` |
| `state[3]` | `S_LOAD` | removido (`S_FIM`) |
| `state[4]` | `S_WAIT_ACK_LOW` | – |

O nome `state[n]` é o da instância do flip-flop. O fio que sai dela leva o nome do sinal que o bit gera: no Sender, `state[2]` é `set_req`, `state[3]` é `load_tx` e `state[4]` é `clr_req`; no Receiver, `state[1]` é `OUT_VALID`. Só `state[0]` (e `state[2]` do Receiver) mantêm o nome `state` no fio.

Isso explica os 563 flip-flops contra os 561 da síntese genérica de 22/11 (49 com reset + 512): a recodificação troca 5 flip-flops de estado binário por 7 one-hot. A versão do Yosys influencia: com o Yosys 0.33 saem 561 (ver `sdc_cdc.md`). O `out_valid` do Receiver também é saída da FSM (estado OUTPUT), sem flip-flop próprio.

### Sincronizadores

Cada sincronizador é uma cadeia de 2 flip-flops do mesmo domínio, com a saída do primeiro ligada direto no D do segundo, sem nenhuma lógica no meio:

| Instância | Domínio | Entrada do 1º flip-flop |
|---|---|---|
| `u_receiver.u_req_sync` | CLK_B | `req` (vem do Sender, CLK_A) |
| `u_sender.u_ack_sync` | CLK_A | `ack` (vem do Receiver, CLK_B) |
| `u_rst_sync_a` | CLK_A | constante 1; `RESET_N` no reset assíncrono dos dois |
| `u_rst_sync_b` | CLK_B | idem |

![cdc_sync mapeado na Nangate45](img/cdc_sync_mapped_nangate45.svg)

_`cdc_sync` mapeado na Nangate45 (`view_mapped`): `d` entra no D do 1º `DFFR_X1`, o Q dele vai direto ao D do 2º, e o Q do 2º é a saída `q`. Os dois têm o mesmo `clk` e o mesmo `rst_n` no RN. As caixas arredondadas são as fatias do vetor `sync_ff`._

![reset_sync mapeado na Nangate45](img/reset_sync_mapped_nangate45.svg)

_`reset_sync` mapeado na Nangate45: o 1º flip-flop recebe a constante 1 no D; `rst_n_async` vai ao RN dos dois (ativação assíncrona), e a liberação passa pelos 2 flip-flops (desativação síncrona)._

A netlist do ORFS mantém a mesma estrutura. Só depois, no CTS da Nangate45, o reparo de hold coloca um `BUF_X1` (cerca de 0,02 ns) entre os dois flip-flops de cada uma das quatro cadeias: `hold102` em `u_req_sync`, `hold105` em `u_ack_sync`, `hold104` em `u_rst_sync_a` e `hold103` em `u_rst_sync_b`. A saída de cada buffer vai só ao D do 2º flip-flop, então a cadeia continua sem lógica no meio (conferido com `make -f Makefile.physical sync_place`). Na Sky130HD as quatro cadeias ficam sem buffer.

### Síntese independente × síntese do ORFS

| Nangate45 | Independente (`stat`) | ORFS (`synth_stat.txt`) | Layout final |
|---|---|---|---|
| Células | 1756 | 1908 | 1958 (sem fill/tap) |
| Flip-flops | 563 | 563 | 563 |
| `MUX2_X1` | 567 | 921 | |
| Buffers (`BUF`/`CLKBUF`) | 0 | 175 | |
| Meio-somadores (`HA_X1`) | 0 | 14 | |
| Área (µm²) | 4361,1 | 4796,8 | 4883,8 |

- Os **flip-flops são os mesmos**: mesma recodificação das FSMs e mesmos registradores.
- O ORFS **preserva os muxes** da leitura da memória (921 `MUX2_X1`: 512 na escrita e os outros 409 quase todos na leitura) e os somadores dos contadores (`HA_X1`), em vez de deixar o ABC desfazê-los em AOI/OAI.
- O ORFS já **insere buffers** de fanout na síntese (175), que a síntese independente não tem.
- Na Sky130HD, a síntese independente usou células `lpflow_*` (isolamento para múltiplos domínios de alimentação, 10 células), que o ORFS proíbe (`DONT_USE_CELLS` da plataforma). A síntese do ORFS não tem nenhuma. Por isso os números da síntese independente servem para inspeção, e os do relatório final vêm do ORFS.
