# Host clock, ring, and the pair of core clocks. ck is the same edge as cke, later.
# The ring sets the real speed, so this only guides the layout.
set core_period 12.0
# The gap is made of delay cells, so it changes with the corner. These are the shortest
# setting (00) measured on a finished layout, rounded down. Signoff names the corner. The
# layout tools see all corners at once, so they get a value close to the slow one.
set gap 1.5
if {[info exists ::env(_CURRENT_CORNER_NAME)]} {
    switch -glob $::env(_CURRENT_CORNER_NAME) {
        *slow* { set gap 1.6 }
        *typ*  { set gap 1.0 }
        *fast* { set gap 0.68 }
    }
}
create_clock -name clk  -period 20.0 [get_ports clk]
create_clock -name ring -period $core_period [get_pins u_clk.u_rclk.u/X]
create_clock -name cke  -period $core_period [get_pins u_clk.u_cke.u/X]
create_clock -name ck   -period $core_period -waveform [list $gap [expr {$gap + $core_period / 2}]] \
    [get_pins u_clk.u_ckb.u/X]
# The program latches are only written by the host, which holds the data steady for the whole
# pulse. They do not need a balanced clock tree, which would cost about 15% of the tile.
set_clock_sense -stop_propagation -clocks clk [get_pins u_pg.u/GCLK]
set_propagated_clock [all_clocks]
set_clock_groups -asynchronous -group {clk} -group {ring} -group {cke ck}
set_clock_uncertainty -setup 0.15 [all_clocks]
set_clock_uncertainty -hold 0.10 [all_clocks]
set_clock_transition 0.15 [all_clocks]
set data_in [get_ports {ui_in[*] uio_in[*]}]
set_input_delay 4.0 -clock clk $data_in
set_input_delay 4.0 -clock clk [get_ports {rst_n ena}]
set_output_delay 4.0 -clock clk [all_outputs]
set_false_path -from [get_ports rst_n]
set_driving_cell -lib_cell sg13cmos5l_buf_4 -pin X [all_inputs]
set_load 0.006 [all_outputs]
set_max_fanout 10 [current_design]
set_timing_derate -early 0.95
set_timing_derate -late 1.05
