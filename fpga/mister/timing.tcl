# Run with quartus_sta -t timing.tcl after a successful full compile.
# Keep unconstrained paths visible; fitting alone is not timing closure.
project_open vax750
create_timing_netlist
read_sdc
update_timing_netlist
report_clocks -file output_files/vax750.clocks.rpt
report_ucp -file output_files/vax750.unconstrained.rpt
foreach kind {setup hold recovery removal} {
    report_timing -$kind -npaths 20 -detail full_path \
        -file output_files/vax750.$kind.rpt
}
# Separate the two PLL domains in the diagnostic reports so a failure
# in one cannot hide the worst paths in the other.
foreach output {0 1} {
    set clock [get_clocks [format {emu|pll|pll_inst|altera_pll_i|general[%d].gpll~PLL_OUTPUT_COUNTER|divclk} $output]]
    report_timing -setup -to_clock $clock -npaths 40 -detail full_path \
        -file output_files/vax750.setup-core-$output.rpt
}
report_timing -setup -to_clock [get_clocks {pll_hdmi|pll_hdmi_inst|altera_pll_i|cyclonev_pll|counter[0].output_counter|divclk}] -npaths 40 -detail full_path -file output_files/vax750.setup-hdmi.rpt
set result [open output_files/vax750.slacks.tsv w]
puts $result "check\tworst_slack_ns"
foreach kind {setup hold recovery removal} {
    set slack "unavailable"
    foreach_in_collection path [get_timing_paths -$kind -npaths 1] {
        set slack [get_path_info $path -slack]
    }
    puts $result "$kind\t$slack"
}
close $result
delete_timing_netlist
project_close
