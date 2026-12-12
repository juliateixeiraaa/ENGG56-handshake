// receiver.sv — Bloco Receiver (domínio CLK_B), FSM no estilo TanqueFSM:
// registrador de estado + decodificador (próximo estado e saídas) + datapath.
`timescale 1ns/1ps

module receiver #(
    parameter int WIDTH       = 16,
    parameter int DEPTH       = 16,
    parameter int SYNC_STAGES = 2
) (
    input  logic             clk,        // CLK_B
    input  logic             rst_n,      // reset_receiver (sincronizado, ativo baixo)

    // Canal assíncrono vindo do Sender
    input  logic             req,        // vem do domínio CLK_A
    output logic             ack,        // vai para o domínio CLK_A (sai de flip-flop)
    input  logic [WIDTH-1:0] rx_data,    // barramento bundled-data

    // Interface externa de saída (valid/ready)
    output logic             rx_done,
    input  logic             out_ready,
    output logic [WIDTH-1:0] data_out,
    output logic             out_valid,
    output logic             out_done
);

    localparam int CW = (DEPTH > 1) ? $clog2(DEPTH) : 1;
    localparam logic [CW-1:0] LAST = CW'(DEPTH - 1);

    // Estados (FSM de Moore: saídas dependem só do estado)
    typedef enum logic [1:0] {
        S_WAIT_REQ     = 2'd0,  // espera REQ
        S_WAIT_REQ_LOW = 2'd1,  // ACK = 1, espera REQ cair
        S_OUTPUT       = 2'd2,  // OUT_VALID = 1, entrega as palavras
        S_FIM          = 2'd3   // OUT_DONE = 1, espera o reset
    } state_t;

    state_t state, state_nxt;

    // Registradores de dados e contadores
    logic [WIDTH-1:0] mem [0:DEPTH-1];   // 16 x 16 bits em flip-flops
    logic [CW-1:0]    rx_cnt;            // palavra recebida do Sender
    logic [CW-1:0]    rd_cnt;            // palavra entregue na saída

    // Sinais de controle gerados pelo decodificador
    logic set_ack;        // ACK <= 1
    logic clr_ack;        // ACK <= 0
    logic wr_mem;         // grava rx_data em mem[rx_cnt]
    logic inc_rx;         // rx_cnt++
    logic set_rx_done;    // RX_DONE <= 1
    logic inc_rd;         // rd_cnt++
    logic set_out_done;   // OUT_DONE <= 1

    // Sincronizador de REQ (2 flip-flops)
    logic req_s;

    cdc_sync #(.STAGES(SYNC_STAGES)) u_req_sync (
        .clk   (clk),
        .rst_n (rst_n),
        .d     (req),
        .q     (req_s)
    );

    // Saídas de Moore decodificadas do estado (mesmo domínio, sem CDC)
    assign out_valid = (state == S_OUTPUT);
    assign data_out  = mem[rd_cnt];

    // Registrador de estado
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_WAIT_REQ;
        else        state <= state_nxt;
    end

    // Decodificador de próximo estado e de saída (atribuições default no topo)
    always_comb begin
        state_nxt    = state;
        set_ack      = 1'b0;
        clr_ack      = 1'b0;
        wr_mem       = 1'b0;
        inc_rx       = 1'b0;
        set_rx_done  = 1'b0;
        inc_rd       = 1'b0;
        set_out_done = 1'b0;

        case (state)
            S_WAIT_REQ: begin
                if (req_s) begin                  // fase 2: REQ visto
                    wr_mem    = 1'b1;             // captura o dado
                    set_ack   = 1'b1;             // e ativa ACK
                    state_nxt = S_WAIT_REQ_LOW;
                end
            end

            S_WAIT_REQ_LOW: begin
                if (!req_s) begin                 // fase 4: REQ caiu, ACK cai
                    clr_ack = 1'b1;
                    inc_rx  = 1'b1;
                    if (rx_cnt == LAST) begin
                        set_rx_done = 1'b1;
                        state_nxt   = S_OUTPUT;
                    end else begin
                        state_nxt   = S_WAIT_REQ;
                    end
                end
            end

            S_OUTPUT: begin
                if (out_ready) begin              // palavra aceita (OUT_VALID && OUT_READY)
                    inc_rd = 1'b1;
                    if (rd_cnt == LAST) begin
                        set_out_done = 1'b1;
                        state_nxt    = S_FIM;
                    end
                end
            end

            S_FIM: ;                              // fica até o reset

            default: state_nxt = S_WAIT_REQ;
        endcase
    end

    // Memória (sem reset): só é lida depois de escrita
    always_ff @(posedge clk) begin
        if (wr_mem)
            mem[rx_cnt] <= rx_data;
    end

    // Datapath: ACK registrado, contadores e flags
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ack      <= 1'b0;
            rx_cnt   <= '0;
            rd_cnt   <= '0;
            rx_done  <= 1'b0;
            out_done <= 1'b0;
        end else begin
            if (set_ack)      ack      <= 1'b1;   // ACK sai direto de flip-flop
            if (clr_ack)      ack      <= 1'b0;
            if (inc_rx)       rx_cnt   <= rx_cnt + 1'b1;
            if (inc_rd)       rd_cnt   <= rd_cnt + 1'b1;
            if (set_rx_done)  rx_done  <= 1'b1;   // fica em 1 até o reset
            if (set_out_done) out_done <= 1'b1;
        end
    end

endmodule
