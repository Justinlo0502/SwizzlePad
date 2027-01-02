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
proc slack {args} {
  set worst 1e9
  foreach pe [find_timing_paths -path_delay max {*}$args] {
    set v [get_property $pe slack]
    if {$v < $worst} { set worst $v }
  }
  return $worst
}
proc ffs {net bits pin} {
  set l {}
  foreach b $bits { if {![catch {ff "$net\[$b\]" $pin} p]} { lappend l $p } }
  return $l
}
# Every path is checked against one 20 ns period, so:
#   a normal path needs a period of (20 - slack)
#   a path from a cke sample to the ck edge that follows has (slack - 20) to spare
set all {0 1 2 3 4 5 6 7}
foreach u {u_sel u_ck} { set_case_analysis 0 [get_pins u_clk.$u.u/S] }
foreach {hi lo} {0 0  0 1  1 0  1 1} {
  set_case_analysis $hi [get_pins u_clk.u_m2.u/S]
  set_case_analysis $lo [get_pins u_clk.u_m1.u/S]
  set ab [concat [ffs u_core.a $all D] [ffs u_core.b $all D]]
  set fwd 1e9
  foreach e [ffs u_core.early $all CLK] {
    foreach d $ab { set v [slack -from $e -to $d]; if {$v < $fwd} { set fwd $v } }
  }
  set rep [slack -from [ff u_core.err CLK]]
  set te 0; set tl 0; set tc 0
  foreach d [ffs u_core.early $all D] { set v [expr {20 - [slack -to $d]}]; if {$v > $te} { set te $v } }
  foreach d [ffs u_core.late $all D]  { set v [expr {20 - [slack -to $d]}]; if {$v > $tl} { set tl $v } }
  set tc [expr {20 - [slack -to [ff u_core.err D]]}]
  puts [format "gap %s%s: forward spare %.2f, replay spare %.2f | period: early ok %.2f, late ok %.2f, compare %.2f" \
    $hi $lo [expr {$fwd - 20}] [expr {$rep - 20}] $te $tl $tc]
}
puts "slowest other paths from ck (20 - slack is the period they need)"
report_checks -path_delay max -format end -group_count 60 -unique_paths_to_endpoint
