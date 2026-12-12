// =============================================================================
// tb_handshake_top.sv  —  Testbench do sistema completo
//
// Cenários:
//   T1  Reset inicial: valores de reset e liberação síncrona em cada domínio
//   T2  Fluxo sem esperas (CLK_A rápido, CLK_B lento) + IN_VALID extra ignorado
//   T3  Reset assíncrono no meio do handshake
//   T4  Esperas aleatórias: IN_VALID inativo e OUT_READY inativo
//   T5  Clocks invertidos (CLK_A lento, CLK_B rápido) com esperas
//   T6  Clocks quase iguais (10,0 / 10,1 ns): a fase relativa escorrega
//       0,1 ns por ciclo e passa por bordas praticamente coincidentes
//   T7  Reset em cada estado das duas FSMs (depois do T6, para não mudar
//       as ondas já documentadas de T1–T6)
//
// Semente: +seed=N (padrão 0). Todas as escolhas aleatórias usam rnd() ou
// $urandom(rng); a semente é impressa na 1ª linha do log.
//
// Asserções imediatas (sempre ligadas):
//   - DATA_IN e DATA_OUT na ordem e com o conteúdo esperados; sem 17ª captura nem 17ª entrega
//   - DATA_OUT/OUT_VALID estáveis enquanto OUT_VALID=1 e OUT_READY=0
//   - OUT_VALID nunca antes de RX_DONE e sobe junto com ele; RX_DONE "grudado" até o reset
//   - sequência correta das 4 fases do handshake REQ/ACK; tx_data estável com REQ ou ACK ativos
//   - reset_sender_n / reset_receiver_n sobem só na borda do próprio clock; valores de reset em 0
//   - IN_READY = 1 depois da liberação; no fim de cada transferência, 16 capturas, 16 handshakes,
//     16 entregas, OUT_DONE = 1 só depois da 16ª palavra, OUT_VALID = 0 e RX_DONE = 1
//
// Cobertura funcional (tabela no fim do log, uma coluna por cenário):
//   - estados e transições das FSMs do Sender e do Receiver (transição fora do diagrama é erro)
//   - estado de cada FSM no instante em que o reset chega
//   - esperas: IN_VALID inativo na entrada e OUT_READY inativo na saída
// =============================================================================
`timescale 1ns/1ps

module tb_handshake_top;

    localparam int W = 16;
    localparam int N = 16;

    // ------------------------------------------------------------------
    // Clocks independentes (períodos ajustáveis durante a simulação)
    // ------------------------------------------------------------------
    // Períodos (ver config.mk / handshake.sdc). Pares escolhidos com
    // mdc(T_A, T_B) = 0,1 ns: a fase relativa entre as bordas varre muitos
    // valores distintos em vez de repetir poucos alinhamentos.
    //   T2      : 4,0 / 5,7 ns   (mesmo par do SDC Nangate45, 40:57)
    //   T4      : 10,0 / 14,3 ns (mesmo par do SDC Sky130HD, 100:143)
    //   T5      : 23,3 / 7,0 ns  (razão ~3,3 invertida, 233:70)
    //   T6      : 10,0 / 10,1 ns (quase iguais, 100:101)
    // Na simulação RTL não há atrasos: só a razão e a fase entre os clocks
    // importam. Os valores absolutos de T2/T4 coincidem com o SDC apenas
    // por rastreabilidade.
    real half_a = 2.0;     // CLK_A = 4.0 ns
    real half_b = 2.85;    // CLK_B = 5.7 ns (não múltiplo de CLK_A)

    logic CLK_A = 1'b0;
    logic CLK_B = 1'b0;

    initial begin #1.3; forever #(half_a) CLK_A = ~CLK_A; end   // fases iniciais
    initial begin #3.7; forever #(half_b) CLK_B = ~CLK_B; end   // diferentes

    // ------------------------------------------------------------------
    // DUT
    // ------------------------------------------------------------------
    logic         RESET_N   = 1'b1;   // vai a 0 em t=0.5 ns (gera borda de descida)
    logic [W-1:0] DATA_IN   = '0;
    logic         IN_VALID  = 1'b0;
    logic         IN_READY;
    logic         RX_DONE;
    logic         OUT_READY = 1'b0;
    logic [W-1:0] DATA_OUT;
    logic         OUT_VALID;
    logic         OUT_DONE;

    handshake_top #(.WIDTH(W), .DEPTH(N)) dut (
        .CLK_A     (CLK_A),
        .CLK_B     (CLK_B),
        .RESET_N   (RESET_N),
        .DATA_IN   (DATA_IN),
        .IN_VALID  (IN_VALID),
        .IN_READY  (IN_READY),
        .RX_DONE   (RX_DONE),
        .OUT_READY (OUT_READY),
        .DATA_OUT  (DATA_OUT),
        .OUT_VALID (OUT_VALID),
        .OUT_DONE  (OUT_DONE)
    );

    // ------------------------------------------------------------------
    // Estado do testbench
    // ------------------------------------------------------------------
    logic [W-1:0] words [0:N-1];   // palavras do teste atual
    int errors    = 0;
    int in_count  = 0;             // palavras aceitas na entrada
    int out_count = 0;             // palavras aceitas na saída
    int hs_count  = 0;             // handshakes REQ/ACK (subidas de ACK)
    int test_num  = 0;             // cenário atual (1 = T1 ... 7 = T7)
    string test_name = "";

    // Com um bug persistente, para a simulação depois de MAX_ERRORS erros
    // para o log continuar legível (como no tb_receiver)
    localparam int MAX_ERRORS = 20;

    // Ação de toda asserção que falha: conta o erro e o reporta com $error.
    // A linha que o $error mostra é a desta task; a mensagem (única para
    // cada asserção) e o tempo dizem qual asserção falhou e onde olhar na onda.
    task automatic fail(input string msg);
        errors++;
        $error("[%0t] (%s) %s", $time, test_name, msg);
        if (errors >= MAX_ERRORS) begin
            $display("\nLimite de %0d erros atingido: simulação interrompida.", MAX_ERRORS);
            finish_sim();
        end
    endtask

    // ------------------------------------------------------------------
    // Semente
    // ------------------------------------------------------------------
    int unsigned seed = 0;   // valor lido de +seed (só para o log)
    int unsigned rng  = 0;   // estado do gerador; começa igual à semente

    // Sorteia um inteiro em [0, max]. É a mesma conta do $urandom_range do
    // Icarus (que não sorteia nada quando max = 0), mas com a semente do TB:
    // com seed = 0 a sequência é igual à da versão sem semente, e as ondas
    // já documentadas (T4) não mudam.
    // Específico do Icarus: $urandom(rng) atualiza rng a cada chamada. No
    // padrão SV o argumento só define a semente.
    function automatic int unsigned rnd(input int unsigned max);
        if (max == 0) return 0;
        return (longint'($urandom(rng)) * (max + 1)) >> 32;
    endfunction

    // ------------------------------------------------------------------
    // Asserções — interface de entrada (CLK_A)
    // ------------------------------------------------------------------
    always @(posedge CLK_A) begin
        if (IN_VALID && IN_READY) begin
            assert (in_count < N)
                else fail($sformatf("palavra extra capturada na entrada: %h", DATA_IN));
            if (in_count < N) begin
                assert (DATA_IN === words[in_count])
                    else fail($sformatf("entrada %0d: esperado %h, aplicado %h",
                                        in_count, words[in_count], DATA_IN));
            end
            in_count++;
        end
    end

    // ------------------------------------------------------------------
    // Asserções — interface de saída (CLK_B)
    // ------------------------------------------------------------------
    logic         prev_valid   = 1'b0;
    logic         prev_ready   = 1'b0;
    logic [W-1:0] prev_data    = '0;
    logic         prev_rxdone  = 1'b0;
    logic         prev_outdone = 1'b0;

    always @(posedge CLK_B) begin
        if (!RESET_N) begin
            prev_valid   <= 1'b0;
            prev_ready   <= 1'b0;
            prev_rxdone  <= 1'b0;
            prev_outdone <= 1'b0;
        end else begin
            // Transferência de saída: confere ordem e conteúdo
            if (OUT_VALID && OUT_READY) begin
                assert (out_count < N) else fail("palavra extra entregue na saída");
                if (out_count < N) begin
                    assert (DATA_OUT === words[out_count])
                        $display("[%0t] (%s) saída %2d OK: %h", $time, test_name, out_count, DATA_OUT);
                    else
                        fail($sformatf("saída %0d: esperado %h, recebido %h",
                                       out_count, words[out_count], DATA_OUT));
                end
                out_count++;
            end

            // Estabilidade enquanto OUT_VALID=1 e OUT_READY=0
            if (prev_valid && !prev_ready) begin
                assert (OUT_VALID) else fail("OUT_VALID caiu sem a palavra ter sido aceita");
                assert (DATA_OUT === prev_data) else fail("DATA_OUT mudou enquanto OUT_READY estava inativo");
            end

            // OUT_VALID só depois de RX_DONE (OUT_VALID implica RX_DONE)
            assert (!OUT_VALID || RX_DONE) else fail("OUT_VALID ativo antes de RX_DONE");

            // OUT_VALID sobe na mesma borda de CLK_B que RX_DONE
            // (ver relatório, decisões de projeto)
            if (RX_DONE && !prev_rxdone) begin
                assert (OUT_VALID) else fail("OUT_VALID não subiu junto com RX_DONE");
            end

            // RX_DONE permanece ativo até o reset
            if (prev_rxdone) begin
                assert (RX_DONE) else fail("RX_DONE caiu sem reset");
            end

            // OUT_DONE só depois da 16ª palavra (checado na subida, para não
            // repetir a mesma mensagem em todo ciclo)
            if (OUT_DONE && !prev_outdone) begin
                assert (out_count >= N) else fail("OUT_DONE ativo antes da 16a palavra");
            end

            prev_valid   <= OUT_VALID;
            prev_ready   <= OUT_READY;
            prev_data    <= DATA_OUT;
            prev_rxdone  <= RX_DONE;
            prev_outdone <= OUT_DONE;
        end
    end

    // ------------------------------------------------------------------
    // Asserções — handshake interno de 4 fases
    // ------------------------------------------------------------------
    always @(posedge dut.req) assert (!dut.ack) else fail("REQ subiu com ACK ainda ativo");

    always @(posedge dut.ack) begin
        assert (dut.req) else fail("ACK subiu sem REQ");
        hs_count++;
    end

    always @(negedge dut.req)
        if (RESET_N) begin
            assert (dut.ack) else fail("REQ caiu antes do ACK");
        end

    always @(negedge dut.ack)
        if (RESET_N) begin
            assert (!dut.req) else fail("ACK caiu com REQ ainda ativo");
        end

    // Bundled-data: tx_data não pode mudar durante a janela do handshake
    always @(dut.tx_data)
        if (RESET_N) begin
            assert (!dut.req && !dut.ack) else fail("tx_data mudou durante o handshake");
        end

    // ------------------------------------------------------------------
    // Asserções — reset: liberação síncrona em cada domínio
    // ------------------------------------------------------------------
    realtime t_pos_a = 0, t_pos_b = 0;
    always @(posedge CLK_A) t_pos_a = $realtime;
    always @(posedge CLK_B) t_pos_b = $realtime;

    always @(posedge dut.reset_sender_n)
        assert ($realtime == t_pos_a) else fail("reset_sender liberado fora da borda de CLK_A");
    always @(posedge dut.reset_receiver_n)
        assert ($realtime == t_pos_b) else fail("reset_receiver liberado fora da borda de CLK_B");

    // ------------------------------------------------------------------
    // Cobertura funcional
    // ------------------------------------------------------------------
    // Cada item é um contador por cenário. Os itens são declarados em
    // cover_init(); cover_hit() soma 1 no item do cenário atual. Um item
    // não declarado (ex.: transição fora do diagrama) conta como erro.
    localparam int N_TESTS   = 7;
    localparam int MAX_ITEMS = 40;

    localparam string SND_STATE = "Sender: ciclos em cada estado";
    localparam string SND_ARC   = "Sender: transicoes";
    localparam string SND_RESET = "Sender: estado quando o reset chega (*)";
    localparam string RCV_STATE = "Receiver: ciclos em cada estado";
    localparam string RCV_ARC   = "Receiver: transicoes";
    localparam string RCV_RESET = "Receiver: estado quando o reset chega (*)";
    localparam string WAITS     = "Esperas";

    string cov_group [0:MAX_ITEMS-1];             // grupo do item (título na tabela)
    string cov_name  [0:MAX_ITEMS-1];             // nome do item
    int    cov_hits  [0:MAX_ITEMS-1][1:N_TESTS];  // contagem por cenário
    int    n_items = 0;

    task automatic cover_item(input string group, input string name);
        cov_group[n_items] = group;
        cov_name[n_items]  = name;
        for (int t = 1; t <= N_TESTS; t++) cov_hits[n_items][t] = 0;
        n_items++;
    endtask

    task automatic cover_hit(input string group, input string name);
        int i = 0;
        while (i < n_items && !(cov_group[i] == group && cov_name[i] == name)) i++;
        assert (i < n_items) else fail({"item de cobertura não previsto: ", group, ": ", name});
        if (i < n_items) cov_hits[i][test_num]++;
    endtask

    // Itens de cobertura. Os nomes dos estados são os do enum do RTL (state.name()).
    task automatic cover_init;
        cover_item(SND_STATE, "S_CAPTURE");
        cover_item(SND_STATE, "S_LOAD");
        cover_item(SND_STATE, "S_REQ");
        cover_item(SND_STATE, "S_WAIT_ACK_LOW");
        cover_item(SND_STATE, "S_DONE");

        cover_item(SND_ARC, "S_CAPTURE -> S_LOAD");
        cover_item(SND_ARC, "S_LOAD -> S_REQ");
        cover_item(SND_ARC, "S_REQ -> S_WAIT_ACK_LOW");
        cover_item(SND_ARC, "S_WAIT_ACK_LOW -> S_LOAD");
        cover_item(SND_ARC, "S_WAIT_ACK_LOW -> S_DONE");

        cover_item(SND_RESET, "S_CAPTURE");
        cover_item(SND_RESET, "S_LOAD");
        cover_item(SND_RESET, "S_REQ");
        cover_item(SND_RESET, "S_WAIT_ACK_LOW");
        cover_item(SND_RESET, "S_DONE");

        cover_item(RCV_STATE, "S_WAIT_REQ");
        cover_item(RCV_STATE, "S_WAIT_REQ_LOW");
        cover_item(RCV_STATE, "S_OUTPUT");
        cover_item(RCV_STATE, "S_FIM");

        cover_item(RCV_ARC, "S_WAIT_REQ -> S_WAIT_REQ_LOW");
        cover_item(RCV_ARC, "S_WAIT_REQ_LOW -> S_WAIT_REQ");
        cover_item(RCV_ARC, "S_WAIT_REQ_LOW -> S_OUTPUT");
        cover_item(RCV_ARC, "S_OUTPUT -> S_FIM");

        cover_item(RCV_RESET, "S_WAIT_REQ");
        cover_item(RCV_RESET, "S_WAIT_REQ_LOW");
        cover_item(RCV_RESET, "S_OUTPUT");
        cover_item(RCV_RESET, "S_FIM");

        cover_item(WAITS, "IN_VALID = 0 entre palavras (CLK_A)");
        cover_item(WAITS, "OUT_READY = 0 com OUT_VALID = 1 (CLK_B)");
    endtask

    // Estados: um ponto por ciclo, amostrado na descida do clock (estado estável)
    always @(negedge CLK_A)
        if (dut.reset_sender_n === 1'b1) cover_hit(SND_STATE, dut.u_sender.state.name());
    always @(negedge CLK_B)
        if (dut.reset_receiver_n === 1'b1) cover_hit(RCV_STATE, dut.u_receiver.state.name());

    // Transições: a cada mudança de estado fora do reset.
    // snd_now/rcv_now guardam o último estado fora do reset ("" antes do 1º reset).
    string snd_now = "";
    string rcv_now = "";

    always @(dut.u_sender.state)
        if (dut.reset_sender_n === 1'b1) begin
            cover_hit(SND_ARC, {snd_now, " -> ", dut.u_sender.state.name()});
            snd_now = dut.u_sender.state.name();
        end
    always @(dut.u_receiver.state)
        if (dut.reset_receiver_n === 1'b1) begin
            cover_hit(RCV_ARC, {rcv_now, " -> ", dut.u_receiver.state.name()});
            rcv_now = dut.u_receiver.state.name();
        end

    // Reset: em que estado cada FSM estava quando o reset interno ativou
    // (conta no cenário atual; ver a nota (*) da tabela)
    always @(negedge dut.reset_sender_n)   if (snd_now != "") cover_hit(SND_RESET, snd_now);
    always @(negedge dut.reset_receiver_n) if (rcv_now != "") cover_hit(RCV_RESET, rcv_now);
    always @(posedge dut.reset_sender_n)   snd_now = dut.u_sender.state.name();
    always @(posedge dut.reset_receiver_n) rcv_now = dut.u_receiver.state.name();

    // Esperas: o circuito está pronto e o lado de fora não.
    // Na entrada, só conta entre a 1ª e a 16ª palavra.
    always @(posedge CLK_A)
        if (IN_READY && !IN_VALID && in_count > 0 && in_count < N)
            cover_hit(WAITS, "IN_VALID = 0 entre palavras (CLK_A)");
    always @(posedge CLK_B)
        if (OUT_VALID && !OUT_READY)
            cover_hit(WAITS, "OUT_READY = 0 com OUT_VALID = 1 (CLK_B)");

    // Tabela de cobertura: uma coluna por cenário, total e itens não cobertos
    task automatic cover_report;
        int covered = 0;
        string group = "";
        $display("\n==============================================");
        $display("  COBERTURA FUNCIONAL (seed = %0d)", seed);
        $display("==============================================");
        $write("  %-42s", "item");
        for (int t = 1; t <= N_TESTS; t++) $write("    T%0d", t);
        $write("   total\n");
        for (int i = 0; i < n_items; i++) begin
            int total = 0;
            if (cov_group[i] != group) begin
                group = cov_group[i];
                $display("  %s", group);
            end
            for (int t = 1; t <= N_TESTS; t++) total += cov_hits[i][t];
            if (total > 0) covered++;
            $write("    %-40s", cov_name[i]);
            for (int t = 1; t <= N_TESTS; t++) $write(" %5d", cov_hits[i][t]);
            $write("  %6d", total);
            if (total == 0) $write("   <-- NAO COBERTO");
            $write("\n");
        end
        $display("  Itens cobertos: %0d de %0d", covered, n_items);
        $display("  (*) O reset conta na coluna do cenário que o aplica. No reset do início");
        $display("      de um cenário, o estado é o que o cenário anterior deixou (ex.: S_DONE");
        $display("      no início de T3 vem do fim de T2).");
    endtask

    // ------------------------------------------------------------------
    // Tarefas auxiliares
    // ------------------------------------------------------------------
    task automatic clear_counts;
        in_count  = 0;
        out_count = 0;
        hs_count  = 0;
    endtask

    task automatic new_test(input string name);
        test_num++;
        test_name = name;
        clear_counts();
        $display("\n==== %s ====", name);
    endtask

    task automatic gen_words(input int mode);
        for (int i = 0; i < N; i++)
            case (mode)
                0:       words[i] = 16'hA500 + i;            // padrão fácil de ler
                1:       words[i] = 16'h1 << i;              // walking one
                default: words[i] = $urandom(rng);           // aleatório (16 bits baixos)
            endcase
    endtask

    // Aplica reset (assíncrono) e solta em um instante qualquer
    task automatic apply_reset(input real hold_ns);
        RESET_N   = 1'b0;
        IN_VALID  = 1'b0;
        OUT_READY = 1'b0;
        #0.01;
        check_reset_values();
        #(hold_ns);
        RESET_N = 1'b1;
        repeat (4) @(posedge CLK_A);
        repeat (4) @(posedge CLK_B);
        assert (dut.reset_sender_n === 1'b1)   else fail("reset_sender não foi liberado");
        assert (dut.reset_receiver_n === 1'b1) else fail("reset_receiver não foi liberado");
        assert (IN_READY === 1'b1)             else fail("IN_READY deveria estar ativo após o reset");
    endtask

    task automatic check_reset_values;
        assert (dut.reset_sender_n   === 1'b0) else fail("reset_sender não ativou imediatamente");
        assert (dut.reset_receiver_n === 1'b0) else fail("reset_receiver não ativou imediatamente");
        assert (IN_READY  === 1'b0) else fail("IN_READY deveria ser 0 em reset");
        assert (RX_DONE   === 1'b0) else fail("RX_DONE deveria ser 0 em reset");
        assert (OUT_VALID === 1'b0) else fail("OUT_VALID deveria ser 0 em reset");
        assert (OUT_DONE  === 1'b0) else fail("OUT_DONE deveria ser 0 em reset");
        assert (dut.req   === 1'b0) else fail("REQ deveria ser 0 em reset");
        assert (dut.ack   === 1'b0) else fail("ACK deveria ser 0 em reset");
    endtask

    // Fonte externa: envia as N palavras; max_gap = ciclos ociosos máximos
    task automatic drive_inputs(input int max_gap);
        for (int i = 0; i < N; i++) begin
            IN_VALID <= 1'b0;
            DATA_IN  <= 16'hxxxx;
            repeat (rnd(max_gap)) @(posedge CLK_A);
            IN_VALID <= 1'b1;
            DATA_IN  <= words[i];
            @(posedge CLK_A);
            while (!IN_READY) @(posedge CLK_A);   // espera captura (valid && ready)
        end
        IN_VALID <= 1'b0;
        DATA_IN  <= '0;
    endtask

    // Consumidor externo: espera RX_DONE e lê as N palavras;
    // ready_pct = probabilidade (%) de OUT_READY ativo em cada ciclo
    task automatic consume_outputs(input int ready_pct);
        wait (RX_DONE === 1'b1);
        @(posedge CLK_B);
        while (out_count < N) begin
            OUT_READY <= (rnd(99) < ready_pct);
            @(posedge CLK_B);
        end
        OUT_READY <= 1'b0;
        repeat (3) @(posedge CLK_B);
        assert (OUT_DONE  === 1'b1) else fail("OUT_DONE não ativou após a 16a palavra");
        assert (OUT_VALID === 1'b0) else fail("OUT_VALID continua ativo após OUT_DONE");
        assert (RX_DONE   === 1'b1) else fail("RX_DONE deveria continuar ativo");
    endtask

    // T7: reset, contadores do TB zerados e as 16 palavras enviadas
    task automatic restart_and_send;
        apply_reset(20.0);
        clear_counts();
        drive_inputs(0);
    endtask

    // T7: espera a FSM entrar no estado alvo
    task automatic wait_sender_state(input string target);
        while (dut.u_sender.state.name() != target) @(dut.u_sender.state);
    endtask

    task automatic wait_receiver_state(input string target);
        while (dut.u_receiver.state.name() != target) @(dut.u_receiver.state);
    endtask

    // T7: reset 0,3 ns depois de uma borda de clock, com a FSM no estado alvo
    // e antes da próxima borda (S_LOAD dura só 1 ciclo). Fica em reset até o
    // próximo apply_reset.
    task automatic reset_now;
        #0.3;
        RESET_N = 1'b0;
        #0.01;
        check_reset_values();
    endtask

    // Fim da simulação: tabela de cobertura e resultado
    task automatic finish_sim;
        cover_report();
        $display("\n==============================================");
        if (errors == 0) $display("  TODOS OS TESTES PASSARAM (seed = %0d)", seed);
        else             $display("  FALHA: %0d erro(s) (seed = %0d)", errors, seed);
        $display("==============================================\n");
        $finish;
    endtask

    task automatic check_counts;
        assert (in_count  == N) else fail($sformatf("%0d palavras capturadas (esperado %0d)", in_count, N));
        assert (out_count == N) else fail($sformatf("%0d palavras entregues (esperado %0d)", out_count, N));
        assert (hs_count  == N) else fail($sformatf("%0d handshakes (esperado %0d)", hs_count, N));
    endtask

    // ------------------------------------------------------------------
    // Sequência de testes
    // ------------------------------------------------------------------
    initial begin
        void'($value$plusargs("seed=%d", seed));
        rng = seed;
        $display("tb_handshake_top: seed = %0d", seed);
        cover_init();

        $dumpfile("tb_handshake_top.vcd");
        $dumpvars(0, tb_handshake_top);

        // ---------------- T1 ----------------
        new_test("T1 reset inicial");
        gen_words(0);
        #0.5;                                     // garante borda 1->0 em RESET_N
        apply_reset(23.4);

        // ---------------- T2 ----------------
        new_test("T2 fluxo sem esperas");
        fork
            drive_inputs(0);
            consume_outputs(100);
        join
        // IN_VALID continua ativo depois das 16 palavras: nada pode ser capturado
        IN_VALID <= 1'b1;
        DATA_IN  <= 16'hDEAD;
        repeat (10) @(posedge CLK_A);
        assert (!IN_READY) else fail("IN_READY ativo depois de 16 palavras");
        IN_VALID <= 1'b0;
        check_counts();

        // ---------------- T3 ----------------
        new_test("T3 reset no meio do handshake");
        gen_words(1);
        apply_reset(17.0);
        drive_inputs(0);
        wait (hs_count == 5);
        #3.141;                                   // instante não alinhado aos clocks
        RESET_N = 1'b0;
        #0.01;
        check_reset_values();
        #40;
        RESET_N = 1'b1;
        repeat (4) @(posedge CLK_B);
        assert (!RX_DONE) else fail("RX_DONE ativo após reset");

        // ---------------- T4 ----------------
        new_test("T4 esperas aleatorias (IN_VALID e OUT_READY inativos)");
        half_a = 5.0;    // CLK_A = 10.0 ns
        half_b = 7.15;   // CLK_B = 14.3 ns
        gen_words(2);
        apply_reset(31.0);
        fork
            drive_inputs(4);
            consume_outputs(35);
        join
        check_counts();

        // ---------------- T5 ----------------
        new_test("T5 clocks invertidos (CLK_A lento, CLK_B rapido)");
        half_a = 11.65;  // CLK_A = 23.3 ns
        half_b = 3.5;    // CLK_B =  7.0 ns
        gen_words(2);
        apply_reset(29.0);
        fork
            drive_inputs(3);
            consume_outputs(50);
        join
        check_counts();

        // ---------------- T6 ----------------
        // Caso clássico de CDC: com períodos quase iguais, a fase relativa
        // escorrega 0,1 ns por ciclo, e ao longo da transferência as bordas
        // de CLK_A e CLK_B passam por todos os alinhamentos, inclusive o
        // quase coincidente.
        new_test("T6 clocks quase iguais (CLK_A = 10,0 ns, CLK_B = 10,1 ns)");
        half_a = 5.0;    // CLK_A = 10.0 ns
        half_b = 5.05;   // CLK_B = 10.1 ns
        gen_words(2);
        apply_reset(27.0);
        fork
            drive_inputs(0);
            consume_outputs(100);
        join
        check_counts();

        // ---------------- T7 ----------------
        // Reset em cada estado das duas FSMs. Fica depois do T6 para não
        // mudar as ondas já documentadas de T1–T6.
        new_test("T7 reset em cada estado");
        half_a = 5.0;    // CLK_A = 10.0 ns
        half_b = 7.15;   // CLK_B = 14.3 ns
        gen_words(0);

        // Sender em S_CAPTURE e Receiver em S_WAIT_REQ (antes da 1ª palavra)
        apply_reset(20.0);
        reset_now();

        // Sender em S_LOAD, S_REQ e S_WAIT_ACK_LOW (envio da 1ª palavra)
        restart_and_send();
        wait_sender_state("S_LOAD");
        reset_now();

        restart_and_send();
        wait_sender_state("S_REQ");
        reset_now();

        restart_and_send();
        wait_sender_state("S_WAIT_ACK_LOW");
        reset_now();

        // Receiver em S_WAIT_REQ_LOW (ACK ativo)
        restart_and_send();
        wait_receiver_state("S_WAIT_REQ_LOW");
        reset_now();

        // Receiver em S_OUTPUT (OUT_READY = 0); o Sender ainda está em
        // S_WAIT_ACK_LOW, esperando o último ACK cair pelo sincronizador
        restart_and_send();
        wait_receiver_state("S_OUTPUT");
        reset_now();

        // Receiver em S_FIM (as 16 palavras lidas) e Sender em S_DONE
        restart_and_send();
        consume_outputs(100);
        reset_now();

        // Solta o reset: o circuito volta a ficar pronto
        apply_reset(20.0);

        // ---------------- Resultado ----------------
        finish_sim();
    end

    // Watchdog: se algum cenário travar, reporta a falha e a cobertura até ali
    initial begin
        #200_000;
        fail("timeout da simulação (algum cenário travou)");
        finish_sim();
    end

endmodule
