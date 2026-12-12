# ENGG56 2026.2 — Sistema de Comunicação com Handshake Assíncrono

Projeto de um circuito integrado digital (UFBA, Prof. Wagner L. A. de Oliveira) que:

1. captura **16 palavras de 16 bits** por uma interface valid/ready no domínio **CLK_A**;
2. transfere o bloco para o domínio **CLK_B** com handshake **REQ/ACK de 4 fases** (bundled-data);
3. após receber tudo (**RX_DONE**), entrega as palavras por uma interface valid/ready de saída.

**Entrega:** 12/12/2026 23:59 — pasta do Google Drive compartilhada com o professor.

---

## Estrutura do repositório

A organização segue o projeto `ENGG56/Exemplo/` da máquina virtual:

```
.
├── SystemVerilog/
│   ├── cdc_sync.sv           sincronizador de 2 flip-flops (REQ e ACK)
│   ├── reset_sync.sv         reset: assertion assíncrona, deassertion síncrona
│   ├── sender.sv             bloco Sender (CLK_A)
│   ├── receiver.sv           bloco Receiver (CLK_B)
│   ├── handshake_top.sv      módulo de topo
│   ├── tb_handshake_top.sv   testbench do topo (7 cenários + asserções e cobertura)
│   ├── tb_sender.sv          testbench unitário do Sender (6 cenários)
│   └── tb_receiver.sv        testbench unitário do Receiver (6 cenários)
├── Simulacao/                saídas da simulação (sim.log da seed 0; .vcd e logs dos TBs unitários são gerados)
├── SinteseLogica/            saídas do Yosys (relatórios e netlists mapeadas handshake_top_<plataforma>_mapped.v)
├── SinteseFisica/            saídas do OpenROAD (results/, reports/, logs/)
├── scripts/
│   ├── ondas.gtkw            sinais do GTKWave já organizados
│   ├── t1_reset.gtkw         mesmos sinais, na janela da liberação do reset do T1
│   ├── t2_handshake.gtkw     mesmos sinais, no 1º handshake REQ/ACK do T2
│   ├── t2_fluxo.gtkw         mesmos sinais, no fluxo completo do T1 e T2
│   ├── t3_reset.gtkw         mesmos sinais, na janela do reset do T3
│   ├── t4_entrada.gtkw       mesmos sinais, na janela das esperas de entrada do T4
│   ├── t4_saida.gtkw         mesmos sinais, na janela das esperas de saída do T4
│   ├── compare_platforms.py  tabela comparativa Nangate45 x Sky130HD
│   ├── cdc_scan.py           lista os caminhos entre CLK_A e CLK_B na netlist
│   ├── sta_cdc.tcl           STA só dos caminhos de CDC no layout final
│   ├── sta_signoff.tcl       STA de signoff do layout final (todos os caminhos)
│   ├── sync_placement.py     distância entre FF1 e FF2 de cada sincronizador no DEF final
│   └── layout_images.tcl     prints do layout de cada etapa (GUI do OpenROAD sem tela)
├── docs/
│   ├── relatorio.md              texto completo do relatório técnico (o PDF entregue é uma versão resumida)
│   ├── verificacao_topo_rtl.md   conferência do topo no view_rtl do Yosys
│   ├── verificacao_tb_topo.md    testbench do topo: cenários, asserções e cobertura
│   ├── verificacao_reset_t3.md   ondas do reset no meio do handshake (T3)
│   ├── verificacao_esperas_t4.md ondas das esperas na entrada e na saída (T4)
│   ├── formas_de_onda.md         índice dos prints do GTKWave com legendas
│   ├── sintese_yosys.md          síntese lógica: células e inspeção da netlist
│   ├── sdc_cdc.md                justificativa de cada restrição do SDC
│   ├── sintese_fisica.md         síntese física nas duas plataformas
│   ├── layout.md                 índice dos prints do layout com legendas
│   ├── comparacao_plataformas.md tabela gerada por make -f Makefile.physical compare
│   └── img/                      prints de ondas e layouts, diagramas
├── config.mk                 configuração do ORFS (duas plataformas)
├── handshake.sdc             restrições de temporização (CLK_A, CLK_B, CDC)
├── io_constraints.tcl        posição dos pinos no floorplan
├── Makefile.simulation
├── Makefile.synth
└── Makefile.physical
```

## Interface do módulo de topo (`handshake_top`)

| Sinal            | Direção | Domínio | Descrição |
|------------------|---------|---------|-----------|
| `CLK_A`          | in      | A       | clock do Sender |
| `CLK_B`          | in      | B       | clock do Receiver |
| `RESET_N`        | in      | —       | reset externo, **ativo em nível baixo** |
| `DATA_IN[15:0]`  | in      | A       | dado de entrada |
| `IN_VALID`       | in      | A       | `DATA_IN` válido |
| `IN_READY`       | out     | A       | Sender pronto para capturar |
| `RX_DONE`        | out     | B       | 16 palavras recebidas (fica em 1 até o reset) |
| `OUT_READY`      | in      | B       | circuito externo pronto para receber |
| `DATA_OUT[15:0]` | out     | B       | dado de saída |
| `OUT_VALID`      | out     | B       | `DATA_OUT` válido |
| `OUT_DONE`       | out     | B       | 16ª palavra aceita na saída |

## Arquitetura

```mermaid
flowchart LR
    subgraph A["Domínio CLK_A"]
        RSA[reset_sync A] --> S
        S["sender<br/>mem 16x16 · wr_cnt · tx_cnt · FSM"]
    end
    subgraph B["Domínio CLK_B"]
        RSB[reset_sync B] --> R
        R["receiver<br/>mem 16x16 · rx_cnt · rd_cnt · FSM"]
    end
    RST((RESET_N)) --> RSA & RSB
    IN[/DATA_IN, IN_VALID/] --> S --> INR[/IN_READY/]
    S -- "req (FF) → 2FF sync" --> R
    R -- "ack (FF) → 2FF sync" --> S
    S == "tx_data[15:0] (bundled-data, sem sync)" ==> R
    R --> OUT[/DATA_OUT, OUT_VALID, RX_DONE, OUT_DONE/]
    ORDY[/OUT_READY/] --> R
```

### Sinais internos

| Sinal | Origem → destino | Domínio | Largura | Observação |
|---|---|---|---|---|
| `reset_sender_n` | `u_rst_sync_a` → todos os FFs do Sender | A | 1 | `reset_sender` do enunciado; ativo baixo, assertion assíncrona e deassertion síncrona |
| `reset_receiver_n` | `u_rst_sync_b` → todos os FFs do Receiver | B | 1 | `reset_receiver` do enunciado; idem |
| `req` | FF do Sender → `cdc_sync` do Receiver | A → B | 1 | sai direto de flip-flop |
| `ack` | FF do Receiver → `cdc_sync` do Sender | B → A | 1 | sai direto de flip-flop |
| `tx_data` | FFs do Sender → `mem` do Receiver | A → B | `WIDTH` | bundled-data, **sem** sincronizador; só muda com `req = ack = 0` |
| `req_s` | saída do `cdc_sync` | B | 1 | `req` sincronizado (2 FFs) |
| `ack_s` | saída do `cdc_sync` | A | 1 | `ack` sincronizado (2 FFs) |
| `wr_cnt` / `tx_cnt` | Sender | A | `$clog2(DEPTH)` | palavras capturadas / palavra em transferência |
| `rx_cnt` / `rd_cnt` | Receiver | B | `$clog2(DEPTH)` | palavra recebida / palavra entregue na saída |
| `mem` (Sender e Receiver) | — | A / B | `DEPTH × WIDTH` | flip-flops sem reset (só lidos depois de escritos) |

### Parâmetros

| Parâmetro | Valor | Onde | Observação |
|---|---|---|---|
| `WIDTH` | 16 | RTL | largura da palavra |
| `DEPTH` | 16 | RTL | palavras por bloco |
| `SYNC_STAGES` | 2 | RTL | FFs dos sincronizadores de controle e de reset; **mínimo 2** (com valores menores, `cdc_sync`/`reset_sync` param a elaboração no Yosys ou a simulação no tempo 0 no Icarus, com mensagem de erro) |
| `CLK_A_PERIOD` / `CLK_B_PERIOD` | 4,0 / 5,7 ns (Nangate45); 10,0 / 14,3 ns (Sky130HD) | `config.mk` → `handshake.sdc` | mesmos pares nos cenários T2 e T4 do testbench |

### FSM do Sender (CLK_A)

```mermaid
stateDiagram-v2
    [*] --> CAPTURE: reset_sender_n = 0 (a partir de qualquer estado)
    CAPTURE --> CAPTURE: menos de 16 palavras (wr_cnt++ se IN_VALID && IN_READY)
    CAPTURE --> LOAD: 16ª palavra capturada
    LOAD --> REQ: tx_data ← mem[tx_cnt]
    REQ --> REQ: ack_s = 0 (espera)
    REQ --> WAIT_ACK_LOW: ack_s = 1
    WAIT_ACK_LOW --> WAIT_ACK_LOW: ack_s = 1 (espera)
    WAIT_ACK_LOW --> LOAD: ack_s = 0 e tx_cnt < 15 (tx_cnt++)
    WAIT_ACK_LOW --> DONE: ack_s = 0 e tx_cnt = 15
    DONE --> DONE: até o reset

    note right of REQ
        req é registrado e sobe na 1ª borda de CLK_A
        depois de entrar em REQ
    end note
    note right of WAIT_ACK_LOW
        req cai na 1ª borda de CLK_A
        depois de entrar em WAIT_ACK_LOW
    end note
```

### FSM do Receiver (CLK_B)

```mermaid
stateDiagram-v2
    [*] --> WAIT_REQ: reset_receiver_n = 0 (a partir de qualquer estado)
    WAIT_REQ --> WAIT_REQ: req_s = 0 (espera)
    WAIT_REQ --> WAIT_REQ_LOW: req_s = 1 (mem[rx_cnt] ← tx_data, ack ← 1)
    WAIT_REQ_LOW --> WAIT_REQ_LOW: req_s = 1 (espera)
    WAIT_REQ_LOW --> WAIT_REQ: req_s = 0 e rx_cnt < 15 (ack ← 0, rx_cnt++)
    WAIT_REQ_LOW --> OUTPUT: req_s = 0 e rx_cnt = 15 (ack ← 0, rx_cnt++ → 0, RX_DONE ← 1)
    OUTPUT --> OUTPUT: 16ª palavra ainda não aceita (rd_cnt++ se OUT_VALID && OUT_READY)
    OUTPUT --> FIM: 16ª palavra aceita (rd_cnt++ → 0, OUT_DONE ← 1)
    FIM --> FIM: até o reset

    note right of WAIT_REQ_LOW
        ack é registrado: sobe na borda de CLK_B em que
        a FSM entra em WAIT_REQ_LOW e cai na borda em que sai
    end note
    note right of OUTPUT
        OUT_VALID = 1 só neste estado (saída de Moore)
        RX_DONE e OUT_VALID sobem na mesma borda de CLK_B
    end note
```

### Decisões de projeto (resumo)

- **Bundled-data:** `tx_data` é carregado em `LOAD` e `req` só sobe no ciclo seguinte. O Receiver só captura depois que `req` passa pelos 2 flip-flops do sincronizador, então o dado está estável há pelo menos 1 ciclo de CLK_A + ~2 ciclos de CLK_B. `tx_data` só muda com `req = ack = 0`.
- **Sinais de CDC vêm direto de flip-flops** (`req`, `ack`, `tx_data`), sem lógica combinacional, para não gerar glitches.
- **RX_DONE × OUT_VALID:** sobem na mesma borda de CLK_B. Nenhuma palavra é oferecida antes de RX_DONE, e o testbench verifica isso; um ciclo extra antes de `OUTPUT` não acrescentaria nada.
- **Reset:** `RESET_N` ativo baixo, um `reset_sync` por domínio (`reset_sender_n`, `reset_receiver_n`).
- **Memórias em registradores** (array `mem[0:15]` de 16 bits), sem reset, para economizar área; só são lidas depois de escritas.
- **SDC:** não usamos `set_clock_groups -asynchronous`. Os caminhos A↔B continuam na análise de setup com `set_max_delay` (orçamento = menor período); só a análise de hold entre domínios e o caminho da porta `RESET_N` são excluídos. Detalhes em `handshake.sdc`.

---

## Preparar a máquina virtual

1. Instalar o **Oracle VirtualBox** e descompactar a VM.
2. No Windows, criar a pasta `C:\Compartilhada`.
3. Na VM (desligada): *Configurações → Pastas Compartilhadas → +* → caminho `C:\Compartilhada`, nome `Compartilhada`, marcar **Montar automaticamente**.
4. Ligar a VM (senha: `asic`). A pasta aparece em `/media/sf_Compartilhada`. Se der "permissão negada":
   ```bash
   sudo usermod -aG vboxsf asic    # depois reinicie a VM
   ```
5. **Copie o projeto para dentro da VM** (rodar o ORFS direto na pasta compartilhada costuma ser lento e dar problema com links simbólicos):
   ```bash
   cp -r /media/sf_Compartilhada/ENGG56-handshake ~/ENGG56/
   cd ~/ENGG56/ENGG56-handshake
   ```
6. Confira onde está o OpenROAD-flow-scripts na VM (o guia cita `OpenROAD-flow-scripts/flow/platforms`). Se não for `~/OpenROAD-flow-scripts`, passe o caminho nos comandos: `ORFS_DIR=/caminho/para/OpenROAD-flow-scripts`.

### Sem a VM: imagem Docker do ORFS

Se a VM não estiver acessível, a imagem oficial do OpenROAD-flow-scripts roda o mesmo fluxo (OpenROAD, Yosys, Nangate45 e Sky130HD). As rodadas de 03/12 e de 10/12 (a que vale para os resultados) usaram a imagem abaixo, fixada pelo digest para os resultados saírem idênticos; ela é mais nova que a VM (ver `docs/sdc_cdc.md`).

```bash
ORFS_IMG=openroad/orfs@sha256:256680c3b7e7fb37492392cec904c85ea53224dbbd64c2e9b504abd8620e6253
docker pull $ORFS_IMG
cd ~/ENGG56-handshake
docker run --rm -it -u $(id -u):$(id -g) -v "$PWD":/work -w /work $ORFS_IMG bash
# dentro do container:
source /OpenROAD-flow-scripts/env.sh
export ORFS_DIR=/OpenROAD-flow-scripts
make -f Makefile.physical finish            # e os demais comandos da tabela abaixo
```

## Como rodar

Todos os comandos na raiz do projeto. Rodar um Makefile sem alvo mostra a ajuda.

| # | Comando | Etapa |
|---|---------|-------|
| 1 | `make -f Makefile.simulation run` | Simulação + GTKWave |
| 2 | `make -f Makefile.synth view_rtl MOD=sender` | RTL otimizado (genérico) |
| 3 | `make -f Makefile.synth view_mapped MOD=cdc_sync` | Mapeamento independente |
| 4 | `make -f Makefile.synth stat` | Relatório de células e netlist mapeada do Yosys → `SinteseLogica/` |
| 4b | `make -f Makefile.synth cdc` | Caminhos entre CLK_A e CLK_B (devem ser só `req`, `ack` e `tx_data`) |
| 5 | `make -f Makefile.physical synth` | Síntese do ORFS |
| 6 | `make -f Makefile.synth view_orfs` | Netlist usada no fluxo físico |
| 7 | `make -f Makefile.physical floorplan` / `place` / `cts` / `grt` / `route` / `finish` | Fluxo físico |
| 8 | `make -f Makefile.physical gui` | Layout no OpenROAD GUI |
| 9 | `make -f Makefile.physical reports` | Área, utilização, WNS/TNS |
| 10 | `make -f Makefile.physical sta_cdc` | STA dos três caminhos de CDC → `cdc_sta.rpt` |
| 11 | `make -f Makefile.physical sta_signoff` | STA de signoff (setup, hold, removal, slew/cap/fanout) → `sta_signoff.rpt` |

**Segunda plataforma (Sky130HD):** acrescente `PLATFORM=sky130hd` a qualquer comando de síntese ou físico, ou rode as duas de uma vez:

```bash
make -f Makefile.physical both       # finish em nangate45 e sky130hd
make -f Makefile.physical compare    # gera docs/comparacao_plataformas.md
```

Layout final: `SinteseFisica/results/<plataforma>/handshake/base/6_final.gds`.

Os períodos de clock de cada plataforma ficam em `config.mk` (`CLK_A_PERIOD`, `CLK_B_PERIOD`).

## Testbench

`make -f Makefile.simulation sim` termina com `TODOS OS TESTES PASSARAM` ou com a lista de erros. A 1ª linha do `Simulacao/sim.log` mostra a semente; `SEED=N` muda a semente das esperas e das palavras aleatórias (padrão 0, que gera as mesmas ondas documentadas em `docs/`). Exemplo: `make -f Makefile.simulation sim SEED=7`.

| Cenário | O que testa |
|---------|-------------|
| T1 | valores durante o reset; liberação de `reset_sender_n`/`reset_receiver_n` na borda do próprio clock |
| T2 | fluxo sem esperas (CLK_A = 4,0 ns, CLK_B = 5,7 ns — par do SDC Nangate45); `IN_VALID` mantido depois da 16ª palavra é ignorado |
| T3 | `RESET_N` ativado no meio do 5º handshake, fora das bordas de clock |
| T4 | `IN_VALID` e `OUT_READY` inativos aleatoriamente (esperas nas duas interfaces); CLK_A = 10,0 ns, CLK_B = 14,3 ns (par do SDC Sky130HD) |
| T5 | clocks invertidos (CLK_A = 23,3 ns lento, CLK_B = 7,0 ns rápido) |
| T6 | clocks quase iguais (CLK_A = 10,0 ns, CLK_B = 10,1 ns): a fase relativa escorrega 0,1 ns por ciclo e passa por bordas praticamente coincidentes |
| T7 | reset em cada estado das duas FSMs: `RESET_N` cai 0,3 ns depois de uma borda de clock, com a FSM no estado alvo (fica depois do T6 para não mudar as ondas de T1–T6) |

Asserções imediatas (`assert (...) else ...`) sempre ativas checam: ordem/conteúdo das palavras, estabilidade de `DATA_OUT`/`OUT_VALID` com `OUT_READY = 0`, `OUT_VALID` só após `RX_DONE` e subindo na mesma borda que ele, `RX_DONE` permanente, `OUT_DONE` só após a 16ª palavra, ordem das 4 fases REQ/ACK, estabilidade de `tx_data` durante o handshake, valores durante o reset e liberação na borda do próprio clock, e 16 capturas, 16 handshakes e 16 entregas no fim de cada transferência.

No fim do log, a tabela de cobertura mostra, por cenário, os ciclos em cada estado e as transições das duas FSMs, o estado de cada FSM quando o reset chega e os ciclos de espera em `IN_VALID` e `OUT_READY`. Itens que nunca ocorreram aparecem como `NAO COBERTO`; uma transição fora do diagrama conta como erro. O estado em que o reset chega conta na coluna do cenário que aplica o reset: no início de um cenário, é o estado que o cenário anterior deixou. Com um bug persistente, a simulação para depois de 20 erros, e o watchdog também imprime a tabela e a linha `FALHA`.

### Testbench unitário do Sender

`make -f Makefile.simulation sim_sender` simula só o `sender.sv` (log em `Simulacao/sim_sender.log`). O lado do Receiver é um modelo comportamental em CLK_B: sincroniza `req` com 2 flip-flops e sobe/desce `ack` depois de um número aleatório de ciclos.

Opções: `SEED=N` muda a semente das esperas e palavras aleatórias (padrão 1) e `SYNC_STAGES=K` muda os FFs do sincronizador do ACK (padrão 2). Exemplo: `make -f Makefile.simulation sim_sender SEED=42 SYNC_STAGES=3`.

| Cenário | O que testa |
|---------|-------------|
| S1 | valores durante o reset (`in_ready`, `req`, `tx_data`, estado `S_CAPTURE`) e `in_ready = 1` após a liberação |
| S2 | fluxo sem esperas (CLK_A = 4,0 ns, CLK_B = 5,7 ns); `in_valid` mantido depois da 16ª palavra é ignorado e o Sender fica em `S_DONE` |
| S3 | reset com `req` e `ack` ativos no 6º handshake, fora das bordas de clock; depois, transferência completa desde o início |
| S3b | reset no meio da captura (7 palavras), com `in_valid = 1` durante o reset; nada é capturado em reset e a transferência recomeça do início |
| S4 | esperas aleatórias em `in_valid` e no `ack` (até 8 ciclos); CLK_A = 23,3 ns lento, CLK_B = 7,0 ns rápido |
| S5 | clocks quase iguais (10,0 / 10,1 ns) com `ack` lento (até 12 ciclos) |

Monitores checam: `in_ready = 0` em reset e depois da 16ª palavra, sem captura extra; `req` só sobe depois das 16 capturas; ordem das 4 fases REQ/ACK; `req` só cai (`SYNC_STAGES` + 1) ciclos de CLK_A ou mais depois de `ack` subir e só sobe de novo (`SYNC_STAGES` + 2) ciclos ou mais depois de `ack` cair (sincronizador do ACK presente e com o número certo de FFs); `tx_data` estável com `req` ou `ack` ativos e carregado pelo menos 1 ciclo de CLK_A antes de `req` subir; as 16 palavras chegam ao modelo na ordem; depois do 16º handshake, `req = 0` e estado `S_DONE`. Se o Sender travar, o erro diz onde parou (palavras capturadas, recebidas, handshakes e estado). Com 20 erros a simulação é interrompida, para o log continuar legível.

A simulação RTL não modela metaestabilidade: o TB confere que o sincronizador existe e tem o atraso esperado, mas a robustez do CDC fica com a análise de CDC/STA.

Para simular a netlist pós-síntese do Sender, compile o TB com `-DNETLIST`: as checagens que olham dentro do DUT (estado e `wr_cnt`) são puladas e o `sender` é instanciado sem parâmetros. As demais checagens usam só as portas. Na netlist o número de FFs do sincronizador já vem fixado pela síntese, então o `SYNC_STAGES` do TB tem de ser o mesmo da síntese; com valores diferentes aparecem erros falsos de "sincronizador curto".

```bash
# netlist genérica do Yosys (SYNC_STAGES padrão = 2) e simulação
yosys -p "read_verilog -sv SystemVerilog/cdc_sync.sv SystemVerilog/sender.sv; synth -top sender; write_verilog -noattr Simulacao/sender_net.v"
SIMCELLS=$(dirname "$(readlink -f "$(command -v yosys)")")/../share/yosys/simcells.v
iverilog -g2012 -DNETLIST -s tb_sender -P tb_sender.SYNC_STAGES=2 -o Simulacao/tb_sender_net.vvp \
    Simulacao/sender_net.v "$SIMCELLS" SystemVerilog/tb_sender.sv
cd Simulacao && vvp -n tb_sender_net.vvp +seed=1
```

O `simcells.v` (modelos das células genéricas do Yosys) fica em `share/yosys/` da mesma instalação do executável `yosys` (`<prefixo>/bin/yosys` → `<prefixo>/share/yosys/simcells.v`). Não usamos `yosys-config --datdir` porque nem toda instalação traz esse comando (o Yosys do apt, no Ubuntu, não traz). A netlist `Simulacao/*_net.v` fica fora do git e é apagada pelo `make -f Makefile.simulation clean`.

### Testbench unitário do Receiver

`make -f Makefile.simulation sim_receiver` simula só o `receiver.sv` (log em `Simulacao/sim_receiver.log`). O lado do Sender é um modelo comportamental em CLK_A: sincroniza `ack` com `SYNC_STAGES` flip-flops, faz o handshake de 4 fases com atrasos aleatórios e deixa lixo aleatório em `tx_data` fora da janela do handshake.

Opções: as mesmas do Sender, `SEED=N` (padrão 1) e `SYNC_STAGES=K` (padrão 2). Exemplo: `make -f Makefile.simulation sim_receiver SEED=42 SYNC_STAGES=3`.

| Cenário | O que testa |
|---------|-------------|
| R1 | valores durante o reset (`ack`, `rx_done`, `out_valid`, `out_done`, estado `S_WAIT_REQ`) e após a liberação |
| R2 | fluxo sem esperas (CLK_A = 4,0 ns, CLK_B = 5,7 ns) com `out_ready = 1` desde antes de `RX_DONE`; um `req` extra depois de `OUT_DONE` é ignorado e o Receiver fica em `S_FIM` |
| R3 | reset com `req` e `ack` ativos no 6º handshake, fora das bordas de clock; depois, transferência completa desde o início |
| R4 | reset durante a leitura (depois da 8ª palavra entregue); depois, transferência completa desde o início |
| R5 | esperas aleatórias no Sender (até 6 ciclos) e `out_ready` ativo 35% do tempo; CLK_A = 23,3 ns lento, CLK_B = 7,0 ns rápido |
| R6 | clocks quase iguais (10,0 / 10,1 ns) com `out_ready` ativo só 20% do tempo |

Monitores checam: `ack` só sobe com `req` ativo e só cai depois de `req` cair, no máximo 16 vezes; `ack` sobe e cai pelo menos `SYNC_STAGES` ciclos de CLK_B depois de `req` subir e cair (sincronizador do REQ presente e com o número certo de FFs); `rx_done` só depois do 16º handshake e permanente; `out_valid` nunca antes de `rx_done` e subindo na mesma borda; `data_out`/`out_valid` estáveis com `out_ready = 0`; as 16 palavras saem na ordem; `out_done` só depois da 16ª palavra aceita e com `out_valid = 0`; ao final, estado `S_FIM` e as 16 posições de `mem` corretas. Todas as esperas têm limite de ciclos: se o Receiver travar, o erro diz onde parou (contadores e estado). Com 20 erros a simulação é interrompida, para o log continuar legível.

Para simular a netlist pós-síntese do Receiver, compile o TB com `-DNETLIST`: as checagens que olham dentro do DUT (estado e `mem`) são puladas e o `receiver` é instanciado sem parâmetros. As demais checagens usam só as portas. Como no Sender, o número de FFs do sincronizador já vem fixado pela síntese, então o `SYNC_STAGES` do TB tem de ser o mesmo da síntese; com valores diferentes aparecem erros falsos de "sincronizador curto".

```bash
# netlist genérica do Yosys (SYNC_STAGES padrão = 2) e simulação
yosys -p "read_verilog -sv SystemVerilog/cdc_sync.sv SystemVerilog/receiver.sv; synth -top receiver; write_verilog -noattr Simulacao/receiver_net.v"
SIMCELLS=$(dirname "$(readlink -f "$(command -v yosys)")")/../share/yosys/simcells.v
iverilog -g2012 -DNETLIST -s tb_receiver -P tb_receiver.SYNC_STAGES=2 -o Simulacao/tb_receiver_net.vvp \
    Simulacao/receiver_net.v "$SIMCELLS" SystemVerilog/tb_receiver.sv
cd Simulacao && vvp -n tb_receiver_net.vvp +seed=1
```

## Entregáveis (checklist)

- [x] Código SystemVerilog (`SystemVerilog/`)
- [x] Testbench e arquivos de simulação
- [x] Formas de onda / prints dos cenários (`docs/img/`)
- [x] Scripts e Makefiles de síntese lógica e física
- [x] Relatórios do Yosys (`SinteseLogica/`) e do OpenROAD (`SinteseFisica/reports/`)
- [x] Netlist pós-síntese das duas plataformas (`SinteseLogica/handshake_top_nangate45_mapped.v` e `handshake_top_sky130hd_mapped.v`)
- [x] Layout final (`6_final.gds` + prints do GUI) nas duas plataformas
- [x] Relatório técnico com tabela comparativa (PDF no Drive; texto completo em `docs/relatorio.md`)
