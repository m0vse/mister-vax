"""Optional fast-clock RAM/ROM mapping, confined to the generated FPGA tree.

This adds one fast-clock read latency and samples writes while their physical
enable is active. It is not an electrical model of the bipolar SRAMs. Address,
data and enables must span a fast-clock edge and reads must settle before the
next consuming CPU edge. Test it at the wrapper's 16:1 clock ratio.
"""
import re


MODULES={'ram_16x4','ram_93425','ram_93422','ram_93421',
         'spadrarray','spadmarray','ka750_dpm','cachearray','ctagarray',
         'tlbarray','ttagarray','cachedp','tlbgroup','tlb','ka750_mic','ccs'}


def once(text,old,new):
    if text.count(old)!=1: raise ValueError('FPGA memory anchor changed: '+old)
    return text.replace(old,new)


def adapt(rtl,wrapper):
    declarations=set();connections=0
    for path in (rtl/'src').rglob('*.v'):
        text=path.read_text()
        for name in MODULES:
            pattern=r'\bmodule\s+'+name+r'\s*\('
            text,count=re.subn(pattern,lambda m:m[0]+'input fpga_clk, ',text)
            if count: declarations.add(name)
            pattern=r'\b'+name+r'\s+([\w`]+)\s*\('
            text,count=re.subn(pattern,lambda m:m[0]+'.fpga_clk(fpga_clk), ',text)
            connections+=count
        path.write_text(text)
    if declarations!=MODULES: raise ValueError('Incomplete FPGA memory clock hierarchy')
    text=wrapper.read_text()
    for name in ('ka750_dpm','ka750_mic','ccs'):
        text,count=re.subn(r'\b'+name+r'\s+\w+\s*\(',lambda m:m[0]+'.fpga_clk(host_clk), ',text)
        if count!=1: raise ValueError('Missing FPGA board clock: '+name)
    wrapper.write_text(text)
    path=rtl/'src/logic_ic/ram_16x4.v';text=path.read_text()
    text=once(text,'always @(nCS or nWE or A or D)','always @(negedge fpga_clk)')
    text=once(text,"assign nQ = (!nCS && nWE) ? (~stor[A]) : 4'b1111;",
        "reg [3:0] read_data;\n    always @(negedge fpga_clk) read_data <= stor[A];\n    assign nQ = (!nCS && nWE) ? ~read_data : 4'b1111;")
    path.write_text(text)
    path=rtl/'src/logic_ic/ram_934xx.v';text=path.read_text()
    # Each of the three parts has one level-write process. Retain its actual
    # chip-select, write and output-disable truth tables.
    text,count=re.subn(r'always @\(A or D or nCS(?: or CS)? or nWE\)',
                       'always @(negedge fpga_clk)',text)
    if count!=3: raise ValueError('Missing FPGA SRAM write ports')
    text=once(text,"assign Q = (!nCS && nWE) ? memory[A] : 1'b1;",
        "reg read_data;\n    always @(negedge fpga_clk) read_data <= memory[A];\n    assign Q = (!nCS && nWE) ? read_data : 1'b1;")
    text=once(text,"assign Q = (!nCS && CS && !nOE && nWE) ? memory[A] : 4'hf;",
        "reg [3:0] read_data;\n    always @(negedge fpga_clk) read_data <= memory[A];\n    assign Q = (!nCS && CS && !nOE && nWE) ? read_data : 4'hf;")
    text=once(text,"assign nQ = (nCS == 3'b000 && nWE) ? ~memory[A] : 1'b1;",
        "reg read_data;\n    always @(negedge fpga_clk) read_data <= memory[A];\n    assign nQ = (nCS == 3'b000 && nWE) ? ~read_data : 1'b1;")
    text=text.replace('reg memory [0:', '(* ramstyle = "M10K" *) reg memory [0:')
    text=text.replace('reg [3:0] memory [0:', '(* ramstyle = "M10K" *) reg [3:0] memory [0:')
    path.write_text(text)
    path=rtl/'src/ccs/ccs.v';text=path.read_text()
    # ROM address includes host-clocked reset/address-inhibit control; using
    # the rising edge gives that measured path a full fast-clock period.
    # SRAM uses the opposite edge because its CPU-derived address transitions
    # failed hold timing on the coincident rising edge.
    text=once(text,'reg [79:0] stor [0:8191];','(* ramstyle = "M10K" *) reg [79:0] stor [0:6143];\n    reg [79:0] rom_data;\n    always @(posedge fpga_clk) rom_data <= stor[cs_addr_rom_h[12:0]];')
    text=once(text,' : stor[cs_addr_rom_h[12:0]];', ' : rom_data;')
    path.write_text(text)
    return {'modules':sorted(MODULES),'hierarchy_connections':connections,
            'read_latency_fast_clocks':1,'sram_clock_edge':'falling','rom_clock_edge':'rising',
            'write_sampling':'every active-enable falling fast-clock edge',
            'electrical_equivalence_claimed':False}
