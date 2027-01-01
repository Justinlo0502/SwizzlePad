# Measures the real cke-to-ck gap and the ALU paths on the finished layout.
# Run with OpenSTA. Needs LIB, NETLIST and SPEF in the environment.
read_liberty $::env(LIB)
read_verilog $::env(NETLIST)
link_design tt_um_razorcpu
read_spef $::env(SPEF)
# One clock at the point where cke and ck split, so both real insertion delays count.
create_clock -name core -period 20 [get_pins u_clk.u_sel.u/X]
set_propagated_clock [all_clocks]
proc ff {net pin} {
  set d [get_cells -of_objects [get_nets $net]]
  foreach c $d { if {[string match *dfrb* [get_property $c ref_name]]} {
    foreach p [get_pins -of_objects $c] { if {[get_property $p lib_pin_name] eq "Q"} {
      if {[get_property [get_nets -of_objects $p] full_name] eq $net} { return [get_pins "[get_property $c full_name]/$pin"] } } } } }
  error "no flip-flop drives $net"
}
proc show {title args} { puts "=== $title"; report_checks {*}$args -format full_clock_expanded -digits 3 }
# Ring mode, then each of the four gap settings.
proc setbit {net v} { set_case_analysis $v [ff $net Q] }
setbit mode\[0\] 0
foreach {hi lo} {0 0  0 1  1 0  1 1} {
  setbit mode\[5\] $hi
  setbit mode\[4\] $lo
  show "gap $hi$lo early-to-operand" -path_delay max -from [ff u_core.early\[7\] CLK]
}
setbit mode\[5\] 0
setbit mode\[4\] 0
foreach i {6 7} {
  show "ALU to early $i" -path_delay max -to [ff u_core.early\[$i\] D]
  show "ALU to late $i" -path_delay max -to [ff u_core.late\[$i\] D]
}
show "replay decision" -path_delay max -from [ff u_core.err CLK]
show "compare" -path_delay max -to [ff u_core.err D]
show "fetch" -path_delay max -to [ff u_core.ir\[0\] D]
show "next pc" -path_delay max -to [ff u_core.pc\[3\] D]
