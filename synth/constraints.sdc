set clk_period 10.0
if {[info exists ::env(CLK_PERIOD)] && $::env(CLK_PERIOD) ne ""} {
    set clk_period $::env(CLK_PERIOD)
}

create_clock -name clk -period $clk_period [get_ports "clk"]
set_clock_transition -rise 0.1 [get_clocks "clk"]
set_clock_transition -fall 0.1 [get_clocks "clk"]
set_clock_uncertainty 0.05 [get_clocks "clk"]

set_input_delay  -max 1.0 [remove_from_collection [all_inputs] [get_ports "clk"]] -clock [get_clocks "clk"]
set_output_delay -max 1.0 [all_outputs] -clock [get_clocks "clk"]
