// sender.sv — Bloco Sender (domínio CLK_A), FSM no estilo TanqueFSM:
// registrador de estado + decodificador (próximo estado e saídas) + datapath.
// tx_data só muda em S_LOAD (REQ = 0 e ACK = 0): fica estável durante o handshake.
`timescale 1ns/1ps

module sender #(
    parameter int WIDTH       = 16,
    parameter int DEPTH       = 16,
    parameter int SYNC_STAGES = 2
) (
    input  logic             clk,       // CLK_A
    input  logic             rst_n,     // reset_sender (sincronizado, ativo baixo)

    // Interface externa de entrada (valid/ready)
    input  logic [WIDTH-1:0] data_in,
    input  logic             in_valid,
    output logic             in_ready,

    // Canal assíncrono para o Receiver
    output logic             req,       // vai para o domínio CLK_B (sai de flip-flop)
    input  logic             ack,       // vem do domínio CLK_B
    output logic [WIDTH-1:0] tx_data    // barramento bundled-data (sai de flip-flop)
);

    localparam int CW = (DEPTH > 1) ? $clog2(DEPTH) : 1;
    localparam logic [CW-1:0] LAST = CW'(DEPTH - 1);

    // Estados (FSM de Moore: saídas dependem só do estado)
    typedef enum logic [2:0] {
        S_CAPTURE      = 3'd0,  // IN_READY = 1, captura as palavras
        S_LOAD         = 3'd1,  // copia mem[tx_cnt] para tx_data
        S_REQ          = 3'd2,  // REQ = 1, espera ACK
        S_WAIT_ACK_LOW = 3'd3,  // REQ = 0, espera ACK cair
        S_DONE         = 3'd4   // tudo enviado, espera o reset
    } state_t;

    state_t state, state_nxt;

    // Registradores de dados e contadores
    logic [WIDTH-1:0] mem [0:DEPTH-1];   // 16 x 16 bits em flip-flops
    logic [CW-1:0]    wr_cnt;            // palavra capturada da entrada
    logic [CW-1:0]    tx_cnt;            // palavra enviada ao Receiver

    // Sinais gerados pelo decodificador
    logic set_req;    // REQ <= 1
    logic clr_req;    // REQ <= 0
    logic wr_mem;     // grava data_in em mem[wr_cnt]
    logic inc_wr;     // wr_cnt++
    logic load_tx;    // tx_data <= mem[tx_cnt]
    logic inc_tx;     // tx_cnt++

    // Sincronizador de ACK (2 flip-flops)
    logic ack_s;

    cdc_sync #(.STAGES(SYNC_STAGES)) u_ack_sync (
        .clk   (clk),
        .rst_n (rst_n),
        .d     (ack),
        .q     (ack_s)
    );

    // Saída de Moore decodificada do estado (0 durante o reset)
    assign in_ready = rst_n && (state == S_CAPTURE);

    // Registrador de estado
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_CAPTURE;
        else        state <= state_nxt;
    end

    // Decodificador de próximo estado e de saída (atribuições default no topo)
    always_comb begin
        state_nxt = state;
        set_req   = 1'b0;
        clr_req   = 1'b0;
        wr_mem    = 1'b0;
        inc_wr    = 1'b0;
        load_tx   = 1'b0;
        inc_tx    = 1'b0;

        case (state)
            S_CAPTURE: begin
                if (in_valid && in_ready) begin   // palavra aceita
                    wr_mem = 1'b1;
                    inc_wr = 1'b1;
                    if (wr_cnt == LAST)
                        state_nxt = S_LOAD;
                end
            end

            S_LOAD: begin                         // dado estável antes de REQ subir
                load_tx   = 1'b1;
                state_nxt = S_REQ;
            end

            S_REQ: begin                          // fase 1: REQ = 1
                set_req = 1'b1;
                if (ack_s)                        // fase 2 vista: ACK subiu
                    state_nxt = S_WAIT_ACK_LOW;
            end

            S_WAIT_ACK_LOW: begin                 // fase 3: REQ volta a 0
                clr_req = 1'b1;
                if (!ack_s) begin                 // fase 4 vista: ACK caiu
                    inc_tx = 1'b1;
                    if (tx_cnt == LAST) state_nxt = S_DONE;
                    else                state_nxt = S_LOAD;
                end
            end

            S_DONE: ;                             // fica até o reset

            default: state_nxt = S_CAPTURE;
        endcase
    end

    // Memória (sem reset): só é lida depois de escrita
    always_ff @(posedge clk) begin
        if (wr_mem)
            mem[wr_cnt] <= data_in;
    end

    // Datapath: REQ registrado, tx_data e contadores
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            req     <= 1'b0;
            tx_data <= '0;
            wr_cnt  <= '0;
            tx_cnt  <= '0;
        end else begin
            if (set_req) req <= 1'b1;             // REQ sai direto de flip-flop
            if (clr_req) req <= 1'b0;
            if (load_tx) tx_data <= mem[tx_cnt];
            if (inc_wr)  wr_cnt  <= wr_cnt + 1'b1;
            if (inc_tx)  tx_cnt  <= tx_cnt + 1'b1;
        end
    end

endmodule
