`timescale 1ns/1ps
module mdr_data_reference_tb;
    reg clk=0,xbs=0;
    reg [3:0] wb=0;
    reg [1:0] cs=0,ds=2,ms=0,pc=0,dr=0;
    wire [3:0] cache,mb;
    reg [7:0] pair;
    reg [3:0] expected;
    integer sel,offset;
    dc607_mdr dut(.b_clk_l(clk),.wbus_h(wb),.ma_h(4'b0),.id_h(1'b0),
        .xbs_h(xbs),.pc_h(pc),.ms_h(ms),.as_h(2'b0),.ds_h(ds),.dr_h(dr),.cs_h(cs),
        .mbus_ena_h(1'b1),.ena_cmi_l(1'b1),.snapshot_cmi_l(1'b1),.are_l(1'b1),
        .ca_h(4'hf),.pa_h(3'b111),.xb_1_h(1'b0),.cmi_h(4'hf),.ca_out_h(cache),.mb_l(mb));
    task tick;begin #2;clk=0;#2;clk=1;#2;end endtask
    initial begin
        cs=3;wb=5;tick;
        cs=0;wb=0;tick;
        if(cache!==5) $fatal(1,"Cache data must come from WDR with CMI disabled");
        cs=2;xbs=0;wb=3;tick;
        xbs=1;wb=9;tick;
        cs=0;wb=15;tick;
        ms=1;
        for(sel=0;sel<2;sel=sel+1) for(offset=0;offset<4;offset=offset+1) begin
            xbs=sel;pc=offset;pair=sel ? {4'h9,4'h3} : {4'h3,4'h9};#2;
            expected=~(pair>>offset);
            if(mb!==expected)
                $fatal(1,"XB hold/rotation select=%d offset=%d got=%h",sel,offset,mb);
        end
        ds=0;#2;if(cache!==15) $fatal(1,"MDR must release cache on cache read");
        // WCTRL 26 and 27 differ at CLK SEL: DC626 p.34 and DC607 p.221.
        ds=2;cs=1;wb=4'ha;tick;
        ds=3;cs=0;dr=1;ms=0;tick;
        if(mb!==4'ha || dut.mdr_h!==4'ha)$fatal(1,"Source WDR order changed MDR or lost WDR");
        cs=1;tick;
        if(dut.mdr_h!==0)$fatal(1,"MDR zero order did not clear all bytes");
        if(dut.wdr_h!==5)$fatal(1,"MDR zero order changed WDR");
        $display("PASS WDR cache driver and selected XB clocks/rotation");$finish;
    end
endmodule
