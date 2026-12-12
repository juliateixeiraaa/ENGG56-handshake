# SDC: CLK_A e CLK_B separados, exceções só nos sincronizadores, restrição no barramento

Tarefa: **SDC: CLK_A e CLK_B separados, exceções só nos sincronizadores, restrição no barramento** · feita em 03/12/2026
Base: `main` em `b952dfb` (merge do PR #12) · Arquivo: [`handshake.sdc`](../handshake.sdc)

## O que mudou

A versão anterior do SDC fazia as exceções de clock para clock (`set_max_delay` e `set_false_path -hold` com `-from [get_clocks CLK_A] -to [get_clocks CLK_B]` e o contrário). Isso já mantinha `req`, `ack` e `tx_data` na análise, mas valia para **qualquer** caminho entre os domínios: um cruzamento novo criado por engano no RTL ganharia o mesmo orçamento sem aparecer em lugar nenhum.

Agora cada exceção nomeia origem e destino. Os caminhos entre domínios que não estão na lista ficam com a análise padrão do STA, e ela denuncia o cruzamento (ver [teste negativo](#teste-negativo)).

| | Antes | Agora |
|---|---|---|
| Clocks | `create_clock` separado para CLK_A e CLK_B | igual |
| `set_clock_groups -asynchronous` | não usado | não usado |
| Setup entre domínios | `set_max_delay` de clock para clock | `set_max_delay -ignore_clock_latency` só em `req`, `ack` e `tx_data` |
| Hold entre domínios | `set_false_path -hold` de clock para clock | `set_false_path -hold` só nos mesmos três caminhos |
| Cruzamento fora da lista | recebia o orçamento sem aviso | análise padrão → violação |

## Os três cruzamentos do projeto

Conferidos na netlist achatada, com a mesma sequência de síntese do ORFS (`rename -wire` dá aos flip-flops o nome do registrador do RTL):

```bash
make -f Makefile.synth cdc                     # Nangate45 -> SinteseLogica/cdc_nangate45.txt
make -f Makefile.synth cdc PLATFORM=sky130hd   # Sky130HD  -> SinteseLogica/cdc_sky130hd.txt
```

Saída (Yosys 0.68+post, o da imagem Docker da seção [Conferência no OpenROAD](#conferência-no-openroad); o Yosys 0.71 dá a mesma saída; os cruzamentos são iguais nas duas plataformas):

```
563 flip-flops analisados
CLK_A -> CLK_B: 257 caminhos
     1x  u_sender.req  ->  u_receiver.u_req_sync.sync_ff[*]  (pino D)
   256x  u_sender.tx_data[*]  ->  u_receiver.mem[*][*]  (pino D)
CLK_B -> CLK_A: 1 caminhos
     1x  u_receiver.ack  ->  u_sender.u_ack_sync.sync_ff[*]  (pino D)
```

As contagens de flip-flops e de instâncias dependem da versão do Yosys: com o Yosys 0.33, por exemplo, saem 561 flip-flops e 1828 (Nangate45) / 1403 (Sky130HD) instâncias. Os três cruzamentos e o número de células que cada padrão do SDC pega não mudam.

São 256 caminhos de barramento porque cada um dos 16 bits de `tx_data` vai para as 16 palavras de `mem`. O `scripts/cdc_scan.py` segue para trás a lógica que alimenta os pinos de dados e de set/reset de cada flip-flop e lista as origens com outro clock. Os caminhos de `RESET_N` partem de uma porta e não de um flip-flop, por isso não aparecem (eles têm exceção própria, item 3 abaixo).

Os padrões do SDC selecionam exatamente estes flip-flops na netlist (conferido com todas as 1746 instâncias da netlist da Nangate45, contadas com o Yosys 0.71):

| Padrão no SDC | Células | O que é |
|---|---|---|
| `u_sender.req*` | 1 | registrador `req` (CLK_A) |
| `u_receiver.u_req_sync.sync_ff*` | 2 | sincronizador de `req` (CLK_B) |
| `u_receiver.ack*` | 1 | registrador `ack` (CLK_B) |
| `u_sender.u_ack_sync.sync_ff*` | 2 | sincronizador de `ack` (CLK_A) |
| `u_sender.tx_data*` | 16 | barramento `tx_data` (CLK_A) |
| `u_receiver.mem*` | 256 | memória do Receiver (CLK_B) |

Se algum padrão não achar nenhuma célula (por exemplo, se outra versão do Yosys mudar os nomes), o `handshake.sdc` para o fluxo com uma mensagem em vez de deixar a exceção sumir sem aviso. O `-to` dos sincronizadores pega os dois flip-flops da cadeia, mas só o primeiro tem caminho vindo da origem; `sync_ff[0] → sync_ff[1]` é do mesmo domínio e continua com a análise normal.

## Justificativa de cada restrição

### 1. CLK_A e CLK_B declarados separadamente

Cada clock tem seu `create_clock` na sua porta, sem `-waveform` em comum, sem clock gerado e sem `set_clock_groups`. Não existe relação de fase entre eles. Os dois têm incerteza de 0,10 ns.

### 2. Entradas e saídas no domínio de cada uma

`DATA_IN`, `IN_VALID` e `IN_READY` são restritas por CLK_A; `OUT_READY`, `DATA_OUT`, `OUT_VALID`, `RX_DONE` e `OUT_DONE` por CLK_B, com 20% do período como atraso externo.

### 3. `set_false_path -from RESET_N`

`RESET_N` é assíncrono por natureza. A ativação chega direto no clear dos flip-flops e a liberação é re-sincronizada por um `reset_sync` em cada domínio. A exceção vale só para a porta; os caminhos `reset_sync → flip-flops` continuam analisados (recovery/removal), dentro de cada domínio.

### 4a. `req` e `ack`: `set_max_delay` = menor período

O setup padrão entre dois clocks sem relação usa a menor distância entre bordas. Com 4,0 ns e 5,7 ns (mdc = 0,1 ns) isso dá 0,1 ns, que não corresponde a nada físico, porque o sincronizador existe justamente para aceitar que o sinal chegue em qualquer instante. Por isso o setup é trocado por um orçamento de atraso:

- **orçamento = min(T_A, T_B)**: 4,0 ns na Nangate45 e 10,0 ns na Sky130HD;
- mantém o fio do controle curto: a latência do handshake fica previsível e o placer não afasta o 1º flip-flop do sincronizador da origem;
- `-ignore_clock_latency`: como os clocks não têm relação, a latência das árvores de clock não entra na conta, só o atraso de fio e lógica. Sem esse flag, a diferença entre as árvores de CLK_A e CLK_B (que não tem significado aqui) mudaria o resultado depois do CTS.

**Por que não um orçamento mais apertado para `req`/`ack`.** O card sugeria separar os orçamentos, com um mais apertado nos sincronizadores "para preservar o tempo de resolução". Os orçamentos foram separados (`sync_budget` e `bus_budget` no SDC), mas o de `req`/`ack` não foi apertado, por dois motivos:

1. **O tempo de resolução não depende desse fio.** O 1º flip-flop do sincronizador pode ficar metaestável porque `req` muda num instante qualquer em relação a CLK_B, e isso continua verdade com o fio curto ou longo. O tempo que ele tem para se resolver é o que sobra do período de CLK_B no caminho `sync_ff[0] → sync_ff[1]`: T_B − t_clk→q − atraso do fio − setup do 2º flip-flop. Esse caminho é do mesmo domínio, fica com a análise normal, e o `make -f Makefile.physical sta_cdc` mostra o slack dele (é esse slack que importa para o MTBF).
2. **Apertar `req` diminui a folga do barramento.** A condição do bundled-data (seção 4b) é d_bus < T_A + d_req + 2·T_B: quanto mais rápido `req` chega, mais cedo o Receiver captura, e menos tempo `tx_data` tem. Na conta da janela já se supõe d_req = 0, o pior caso, então um `req` mais rápido não quebra nada, mas também não ajuda.

O orçamento de `req`/`ack` serve para limitar a latência do handshake e manter o 1º flip-flop do sincronizador perto da origem; o menor período faz isso com folga.

### 4b. `tx_data`: `set_max_delay` = menor período, conferido contra a janela do handshake

`tx_data` não passa por sincronizador (bundled-data). O que garante a captura correta é a ordem dos eventos:

1. borda t₀ de CLK_A (estado S_LOAD): `tx_data` recebe a palavra;
2. borda t₀ + T_A (estado S_REQ): `req` sobe;
3. 1ª borda de CLK_B que vê `req` (e₁): `sync_ff[0]` = 1;
4. e₁ + T_B: `sync_ff[1]` = 1, ou seja, `req_s` = 1;
5. e₁ + 2·T_B: o Receiver ainda está em S_WAIT_REQ com `req_s` = 1 e escreve `rx_data` em `mem`.

Como e₁ não vem antes de `req` chegar, a captura acontece pelo menos **T_A + SYNC_STAGES·T_B** depois de `tx_data` mudar (desconsiderando os tempos de setup). Essa é a janela que o barramento tem para chegar a `mem`:

| | Nangate45 | Sky130HD |
|---|---|---|
| T_A / T_B (ns) | 4,0 / 5,7 | 10,0 / 14,3 |
| Janela T_A + 2·T_B (ns) | 15,4 | 38,6 |
| Orçamento do barramento (ns) | 4,0 | 10,0 |
| Sobra (ns) | 11,4 | 28,6 |

O orçamento ficou no menor período, bem abaixo da janela. A sobra cobre a diferença de latência entre as árvores de clock, que o `-ignore_clock_latency` tira da conta. Com o orçamento definido como min(T_A, T_B), ele cabe na janela para qualquer par de períodos, porque min(T_A, T_B) ≤ T_A < T_A + 2·T_B. Por isso a conferência do SDC (`if {$bus_budget >= $bus_window}`) não dispara mudando só os períodos; ela protege apenas contra alguém trocar `bus_budget` por outro valor na mão. A variável `sync_stages` do SDC fica em 2 de propósito: o RTL exige `SYNC_STAGES` ≥ 2 e, com mais estágios, a janela só cresce, então 2 é o pior caso e ela não precisa acompanhar o parâmetro do RTL.

### 4c. `set_false_path -hold` nos mesmos três caminhos

Entre clocks sem relação de fase a checagem de hold também não tem significado:

- nos sincronizadores, um valor que chega "cedo demais" é só mais um caso de amostragem assíncrona, tratado pela cadeia de 2 flip-flops;
- no barramento, `tx_data` só muda de novo em S_LOAD, depois de o Sender ver `ack_s` cair, ou seja, muito depois de o Receiver ter capturado a palavra (a escrita em `mem` acontece na mesma borda de CLK_B em que `ack` sobe; no T3, as duas em 1613,95 ns).

Sem a exceção, o reparo de hold do fluxo colocaria buffers inúteis nesses caminhos. Ela vale só para os três, e o hold do resto do design continua sendo verificado.

### Por que não `set_clock_groups -asynchronous`

Ele tiraria da análise todos os caminhos entre os domínios, inclusive o barramento, que precisa de um limite de atraso para o protocolo bundled-data funcionar. Também esconderia qualquer cruzamento novo.

## Teste negativo

Para conferir que um cruzamento fora da lista é detectado, numa cópia do projeto a FSM do Receiver passou a usar `req` sem sincronizar (`if (req)` no lugar de `if (req_s)` em S_WAIT_REQ). O `make -f Makefile.synth cdc` mostrou o caminho novo:

```
CLK_A -> CLK_B: 259 caminhos
     2x  u_sender.req  ->  u_receiver.state[*]  (pino D)
     1x  u_sender.req  ->  u_receiver.u_req_sync.sync_ff[*]  (pino D)
   256x  u_sender.tx_data[*]  ->  u_receiver.mem[*][*]  (pino D)
```

Como `u_receiver.state` não está no `-to` de nenhuma exceção, esse caminho fica com a relação padrão de 0,1 ns e aparece como violação de setup no STA. Com as exceções antigas, de clock para clock, ele teria recebido o orçamento de 4,0 ns sem aviso.

## Conferência no OpenROAD

Conferido pela primeira vez em 03/12/2026 na imagem Docker oficial do ORFS, porque a VM ASIC estava inacessível. Os números abaixo são da **rodada oficial de 10/12**, com a FSM refatorada (`refatora-fsm` em `c58dab2`), na mesma imagem. A imagem fica fixada pelo digest, para a rodada sair idêntica em qualquer máquina (a Júlia reproduziu os mesmos números com ela):

- imagem: `openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253` (era a `openroad/orfs:latest` em 03/12);
- Yosys 0.68+post.

A versão é mais nova que a da VM: lá, área e slacks podem sair um pouco diferentes.

```bash
cd ~/ENGG56-handshake
docker run --rm -it -u $(id -u):$(id -g) -v "$PWD":/work -w /work \
  openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253 bash
# dentro do container:
source /OpenROAD-flow-scripts/env.sh
export ORFS_DIR=/OpenROAD-flow-scripts
make -f Makefile.synth cdc
make -f Makefile.physical finish
make -f Makefile.physical sta_cdc        # -> SinteseFisica/reports/nangate45/handshake/base/cdc_sta.rpt
```

O SDC foi lido sem erro em todas as etapas, e o `write_sdc` levou as exceções até o `6_final.sdc`. Resultado do `cdc_sta.rpt` no layout final (com parasitas extraídos):

| Caminho | Orçamento / período (ns), Nangate45 · Sky130HD | Atraso (ns), Nangate45 · Sky130HD | Slack de setup Nangate45 (ns) | Slack de setup Sky130HD (ns) | Hold |
|---|---|---|---|---|---|
| `req` → `u_req_sync.sync_ff[0]` | 4,0 · 10,0 (`max_delay`) | 0,107 · 0,376 | 3,860 | 9,509 | No paths found |
| `ack` → `u_ack_sync.sync_ff[0]` | 4,0 · 10,0 (`max_delay`) | 0,113 · 0,391 | 3,854 | 9,490 | No paths found |
| `tx_data` → `mem` (pior bit: `[10]→[8][10]` · `[6]→[3][6]`) | 4,0 · 10,0 (`max_delay`) | 0,207 · 0,760 | 3,762 | 8,956 | No paths found |
| `u_req_sync` `sync_ff[0] → [1]` (resolução) | 5,7 · 14,3 (CLK_B) | 0,124 · 0,355 | 5,446 | 13,736 | analisado normalmente |
| `u_ack_sync` `sync_ff[0] → [1]` (resolução) | 4,0 · 10,0 (CLK_A) | 0,124 · 0,353 | 3,745 | 9,440 | analisado normalmente |

Design inteiro: pior slack de setup 2,807 ns (Nangate45) e 6,323 ns (Sky130HD); pior slack de hold 0,001 ns e 0,247 ns; pior slack de removal do reset 0,011 ns e 0,182 ns.

**O que isso mostra:**

- **As exceções foram aplicadas.** Os três caminhos aparecem no grupo `path delay` com `max_delay` de 4,0 ns, no lugar da relação padrão de 0,1 ns entre os clocks, e a latência das árvores de clock não entra na conta (`-ignore_clock_latency`: o caminho começa em 0,000 no pino CK). O hold dá "No paths found" só nesses caminhos.
- **O barramento está muito dentro da janela.** O pior bit de `tx_data` chega em 0,207 ns na Nangate45 (flip-flop + um MUX2 do enable de escrita) e em 0,760 ns na Sky130HD (direto num flip-flop com enable, `edfxtp`), contra orçamentos de 4,0 / 10,0 ns e janelas de 15,4 / 38,6 ns.
- **O tempo de resolução é quase um período inteiro.** Nos dois sincronizadores, o 1º flip-flop tem 5,446 ns (CLK_B) e 3,745 ns (CLK_A) de sobra para se resolver antes de o 2º amostrar. Na Sky130HD, 13,736 ns e 9,440 ns. Na Nangate45, o reparo de hold do CTS colocou um buffer (`hold102` no REQ e `hold105` no ACK, 0,021 ns) entre os dois flip-flops de cada cadeia. Ele tira 0,021 ns desse tempo, o que é desprezível, mas deve ser citado. Na Sky130HD o CTS não encontrou violação de hold e a cadeia ficou sem buffer.
- **O reset continua sendo analisado dentro de cada domínio.** Na Nangate45, o reparo de hold do CTS começou pelo pino `RN` de `u_receiver.u_req_sync.sync_ff[1]` (removal de `reset_receiver_n`, WNS −0,204 ns) e corrigiu com buffers (32 no total). Isso confirma que a exceção de `RESET_N` vale só para a porta, como diz a seção 3.
- O aviso `There is 1 input port missing set_input_delay` no floorplan é o `RESET_N`, que não tem `set_input_delay` porque é assíncrono (`set_false_path`).

