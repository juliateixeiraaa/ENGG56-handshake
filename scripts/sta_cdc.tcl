# =============================================================================
# sta_cdc.tcl — relatório de STA só dos caminhos de CDC, no layout final
#
#   make -f Makefile.physical sta_cdc [PLATFORM=nangate45|sky130hd]
#
# Variáveis de ambiente (o alvo do Makefile.physical preenche):
#   CDC_LIB  biblioteca .lib da plataforma
#   RES_DIR  pasta de resultados do ORFS (6_final.odb, 6_final.sdc, 6_final.spef)
#
# Para cada um dos três cruzamentos (req, ack, tx_data) mostra:
#   - o pior caminho de SETUP, que deve aparecer como "max_delay" com o
#     orçamento do handshake.sdc e slack positivo;
#   - a checagem de HOLD, que deve dar "No paths found" (set_false_path -hold).
# =============================================================================

set res $::env(RES_DIR)

read_liberty $::env(CDC_LIB)
read_db $res/6_final.odb

# SDC que o fluxo usou na última etapa (write_sdc já com os números resolvidos)
read_sdc $res/6_final.sdc

if {[file exists $res/6_final.spef]} {
    read_spef $res/6_final.spef
} else {
    puts "AVISO: $res/6_final.spef não encontrado; relatório sem parasitas de fio."
}
set_propagated_clock [all_clocks]

set paths {
    req     {u_sender.req*}      {u_receiver.u_req_sync.sync_ff*}
    ack     {u_receiver.ack*}    {u_sender.u_ack_sync.sync_ff*}
    tx_data {u_sender.tx_data*}  {u_receiver.mem*}
}

foreach {name src dst} $paths {
    puts "\n=================================================================="
    puts " $name : $src -> $dst"
    puts "=================================================================="
    puts "\n--- SETUP (set_max_delay) ---"
    report_checks -path_delay max -from [get_cells $src] -to [get_cells $dst] \
        -format full -digits 3
    puts "\n--- HOLD (esperado: No paths found) ---"
    report_checks -path_delay min -from [get_cells $src] -to [get_cells $dst] \
        -format full -digits 3
}

# Tempo de resolução da metaestabilidade: caminho sync_ff[0] -> sync_ff[1]
# (mesmo domínio, sem exceção). O slack de setup dele é o tempo que sobra,
# além do necessário, para o 1º flip-flop se resolver antes de o 2º amostrar.
foreach {name chain} {
    req_sync u_receiver.u_req_sync.sync_ff*
    ack_sync u_sender.u_ack_sync.sync_ff*
} {
    puts "\n=================================================================="
    puts " $name : sync_ff\[0\] -> sync_ff\[1\] (tempo de resolução)"
    puts "=================================================================="
    report_checks -path_delay max -from [get_cells $chain] -to [get_cells $chain] \
        -format full -digits 3
}

puts "\n=================================================================="
puts " Pior slack do design inteiro"
puts "=================================================================="
report_worst_slack -max -digits 3
report_worst_slack -min -digits 3
