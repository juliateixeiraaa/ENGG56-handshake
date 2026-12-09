# =============================================================================
# layout_images.tcl — prints do layout para o relatório (seção 5.2)
#
# Uma vista por chamada (o OpenROAD não troca de .odb na mesma sessão):
#   RES_DIR  pasta results/<plataforma>/handshake/base do fluxo
#   ODB      2_floorplan.odb | 3_place.odb | 6_final.odb
#   VIEW     floorplan | placement | clocks | routing | sync
#   OUT      arquivo .png de saída
#   AREA     (opcional) "x0 y0 x1 y1" em µm, recorte da imagem
#
#   QT_QPA_PLATFORM=offscreen openroad -no_splash -gui -exit scripts/layout_images.tcl
# =============================================================================

read_db $::env(RES_DIR)/$::env(ODB)

gui::clear_highlights -1
gui::clear_selections
gui::set_display_controls "*" visible false
gui::set_display_controls "Layers/*" visible true
gui::set_display_controls "Nets/*" visible true
gui::set_display_controls "Instances/*" visible true
gui::set_display_controls "Shape Types/*" visible true
gui::set_display_controls "Misc/Instances/*" visible false
gui::fit

switch $::env(VIEW) {
  floorplan { }
  placement {
    gui::set_display_controls "Nets/Power" visible false
    gui::set_display_controls "Nets/Ground" visible false
    gui::set_display_controls "Shape Types/Routing/*" visible false
    gui::set_display_controls "Instances/Physical/*" visible false
  }
  clocks {
    # CLK_A em amarelo (grupo 1), CLK_B em vermelho (grupo 4)
    gui::set_display_controls "Nets/*" visible false
    gui::set_display_controls "Nets/Clock" visible true
    gui::set_display_controls "Instances/*" visible false
    gui::set_display_controls "Instances/StdCells/Clock tree/*" visible true
    gui::set_display_controls "Instances/StdCells/Sequential" visible true
    select -name "clknet*CLK_A*" -type Net -highlight 1
    select -name "CLK_A" -type Net -highlight 1
    select -name "clknet*CLK_B*" -type Net -highlight 4
    select -name "CLK_B" -type Net -highlight 4
  }
  routing {
    gui::set_display_controls "Nets/Power" visible false
    gui::set_display_controls "Nets/Ground" visible false
    gui::set_display_controls "Instances/Physical/Fill cell" visible false
  }
  sync {
    # FF1 e FF2 de cada sincronizador; buffers de hold em verde-escuro
    gui::set_display_controls "Nets/*" visible false
    gui::set_display_controls "Shape Types/Routing/*" visible false
    gui::set_display_controls "Instances/Physical/*" visible false
    select -name "*u_req_sync*" -type Inst -highlight 1
    select -name "*u_ack_sync*" -type Inst -highlight 4
    select -name "*u_rst_sync_a*" -type Inst -highlight 0
    select -name "*u_rst_sync_b*" -type Inst -highlight 3
    select -name "hold10\[3-6\]" -type Inst -highlight 5
  }
}

if {[info exists ::env(AREA)] && $::env(AREA) ne ""} {
  save_image -area $::env(AREA) -width 1200 $::env(OUT)
} else {
  save_image -width 1200 $::env(OUT)
}
