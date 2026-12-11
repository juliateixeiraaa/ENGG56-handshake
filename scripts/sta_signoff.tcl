# =============================================================================
# sta_signoff.tcl — STA de signoff do layout final (todos os caminhos)
#
#   make -f Makefile.physical sta_signoff [PLATFORM=nangate45|sky130hd]
#
# Variáveis de ambiente (o alvo do Makefile.physical preenche):
#   STA_LIB  biblioteca .lib da plataforma
#   RES_DIR  pasta de resultados do ORFS (6_final.odb, 6_final.sdc, 6_final.spef)
#
# Complementa o sta_cdc.tcl (que só olha os três cruzamentos). Cada seção é o
# equivalente, no OpenSTA, de um comando do Comandos.pdf (sintaxe Synopsys):
#   1. report_clock            -> report_clock_properties
#   2. check_timing            -> check_setup -verbose
#   3. check_design (elétrico) -> report_check_types -max_slew -max_capacitance -max_fanout
#   4. report_timing           -> report_checks (setup e hold, pior caminho de cada grupo)
#   5. caminhos de E/S         -> report_checks -from [all_inputs] / -to [all_outputs]
#   6. report_qor (resumo)     -> report_tns / report_wns / report_worst_slack,
#                                 report_clock_skew, report_clock_min_period
#   7. caminhos sem restrição  -> report_checks -unconstrained
# Cada comando roda dentro de um catch: se um deles não existir na versão do
# OpenROAD, o relatório mostra o erro e segue para a próxima seção.
# =============================================================================

set res $::env(RES_DIR)

read_liberty $::env(STA_LIB)
read_db $res/6_final.odb
read_sdc $res/6_final.sdc
if {[file exists $res/6_final.spef]} {
    read_spef $res/6_final.spef
} else {
    puts "AVISO: $res/6_final.spef não encontrado; relatório sem parasitas de fio."
}
set_propagated_clock [all_clocks]

proc secao {titulo} {
    puts "\n=================================================================="
    puts " $titulo"
    puts "=================================================================="
}

proc roda {cmd} {
    puts "\n>>> $cmd"
    if {[catch {uplevel 1 $cmd} msg]} {
        puts "ERRO ao rodar '$cmd': $msg"
    } elseif {$msg ne ""} {
        puts $msg
    }
}

secao "1. Clocks (equivalente ao report_clock)"
roda {report_clock_properties}

secao "2. Checagem das restrições (equivalente ao check_timing)"
# Lista endpoints sem restrição, registradores sem clock, entradas/saídas sem
# atraso, laços combinacionais e registradores com mais de um clock.
# Esperado: nenhuma pendência além de RESET_N, que tem set_false_path de
# propósito (reset assíncrono, deassertion re-sincronizada).
roda {check_setup -verbose}

secao "3. Regras elétricas: slew, capacitância e fanout (equivalente ao check_design)"
roda {report_check_types -max_slew -max_capacitance -max_fanout}
puts "\n--- Só as violações (esperado: nenhuma linha abaixo) ---"
roda {report_check_types -max_slew -max_capacitance -max_fanout -violators}

secao "4. Setup e hold: pior caminho de cada grupo (equivalente ao report_timing)"
# Grupos: CLK_A, CLK_B, asynchronous (recovery/removal dos resets) e
# path delay (os três set_max_delay de CDC).
roda {report_checks -path_delay max -format full_clock_expanded -fields {slew cap fanout} -digits 3}
roda {report_checks -path_delay min -format full_clock_expanded -fields {slew cap fanout} -digits 3}

secao "5. Caminhos de interface (entradas e saídas)"
# As saídas IN_READY e DATA_OUT são combinacionais e limitam o período mínimo.
roda {report_checks -path_delay max -from [all_inputs] -format full -digits 3}
roda {report_checks -path_delay max -to [all_outputs] -format full -digits 3}

secao "6. Resumo (equivalente ao report_qor)"
roda {report_tns -digits 3}
roda {report_wns -digits 3}
roda {report_worst_slack -max -digits 3}
roda {report_worst_slack -min -digits 3}
roda {report_clock_skew -digits 3}
# Sem opção: só caminhos internos (registrador -> registrador).
roda {report_clock_min_period}
# Com as portas: é o número que o ORFS põe no 6_finish.rpt (limitado por IN_READY e DATA_OUT).
roda {report_clock_min_period -include_port_paths}

secao "7. Caminhos sem restrição"
# Esperado: só os que saem de RESET_N (set_false_path).
roda {report_checks -unconstrained -format end -digits 3}
