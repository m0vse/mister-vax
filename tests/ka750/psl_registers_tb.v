`timescale 1ns/1ps
// DC630 INT pp.150-161: register, priority and vector operations.
module psl_registers_tb;
    reg reset=1,mclk=0,bclk=1,en=1;
    reg [5:0] control=2;
    reg [31:0] data=0;
    wire [31:0] out;
    reg proc_init_l=1,utrap_l=1,service_l=1,probe=0,branch=0;
    reg power_l=1,write_l=1,corrected_l=1,timer_l=1,serial_l=1;
    reg [3:0] br=0;
    wire pending_l;
    wire [2:0] vector;
    ka750_psl dut(.reset(reset),.m_clk_l(mclk),.b_clk_l(bclk),.d_clk_enable_h(en),
        .cs_wctrl_h(control),.wbus_h(data),.wbus_out_h(out),.proc_init_l(proc_init_l),
        .do_service_l(service_l),.utrap_l(utrap_l),.pte_check_or_probe_h(probe),.uvector_branch_h(branch),
        .power_fail_l(power_l),.write_error_l(write_l),.corrected_data_l(corrected_l),
        .timer_int_l(timer_l),.serial_int_l(serial_l),.bus_request_h(br),
        .int_pending_l(pending_l),.vector_out_h(vector));
    task select(input [5:0] code);
        begin control=code;#2;mclk=1;#2;mclk=0;#2;end
    endtask
    task tick;begin bclk=0;#2;bclk=1;#2;end endtask
    initial begin
        #2;reset=0;select(0);data=32'h06c90000;tick;
        select(4);if(out!==32'hfee9ffff)$fatal(1,"INT PSL field readback %h",out);
        // PSW writes leave INT's high PSL fields alone.
        select(1);data=0;tick;select(4);
        if(out!==32'hfee9ffff)$fatal(1,"PSW changed high PSL fields");
        select(6'h35);data=32'h01000000;tick;select(4);
        if(out[26:22]!==5'b00110)$fatal(1,"Previous mode must receive old current mode");
        select(6'h31);data=32'h00c00000;tick;select(4);
        if(out[26:22]!==5'b00111)$fatal(1,"Previous mode write");
        en=0;select(0);data=0;tick;select(4);
        if(out[26:22]!==5'b00111)$fatal(1,"Disabled D clock changed PSL");
        en=1;select(6'h38);data=32'h05000000;tick;select(6'h3a);
        if(out[26:24]!==5)$fatal(1,"ASTLVL write/read");
        select(2);if(out!==32'hffffffff)$fatal(1,"INT bus did not release");
        // Simultaneous requests: timer, BR6, serial, software in priority order.
        select(6'h3d);data=32'h00030000;tick;
        select(6'h3c);data=32'h000b0000;tick;
        timer_l=0;br=4'b0100;serial_l=0;select(2);
        if(pending_l!==0 || vector!==3)$fatal(1,"Timer must win interrupt arbitration");
        timer_l=1;select(2);if(vector!==2 || pending_l!==0)$fatal(1,"BR6 arbitration");
        select(6'h33);tick;select(6'h3f);
        if(out[20:16]!==5'h16)$fatal(1,"Last granted BR priority readback");
        br=0;select(2);if(vector!==1)$fatal(1,"Serial request priority");
        serial_l=1;select(2);if(vector!==0 || pending_l!==0)$fatal(1,"Software interrupt");
        select(6'h3d);data=32'h000b0000;tick;select(2);
        if(pending_l!==1 || vector!==2)$fatal(1,"Equal IPL must suppress request");
        power_l=0;#1;power_l=1;select(2);
        if(pending_l!==0 || vector!==7)$fatal(1,"Power fail pulse not retained");
        probe=1;#1;if(vector!==7)$fatal(1,"INT must release vector for probe");probe=0;
        utrap_l=0;#1;if(vector!==7)$fatal(1,"INT must release vector for microtrap");utrap_l=1;
        branch=1;#1;branch=0;select(2);
        if(pending_l!==1)$fatal(1,"Power fail request was not acknowledged");
        // INIT.MIC explicitly programs these registers before PROC INIT.
        select(0);data=32'h041f0000;tick;
        select(6'h38);data=32'h04000000;tick;
        select(6'h3c);data=0;tick;
        write_l=0;#1;write_l=1;#1;
        if(!dut.write_error_pending)$fatal(1,"Missing write-error pulse");
        proc_init_l=0;#1;proc_init_l=1;select(2);
        if(pending_l!==1 || dut.write_error_pending!==0)
            $fatal(1,"Processor initialize did not clear request state");
        select(4);if(out[26:22]!==5'b10000 || out[20:16]!==31)
            $fatal(1,"Lost INIT PSL %h",out);
        select(6'h3a);if(out[26:24]!==4)$fatal(1,"Lost INIT ASTLVL");
        select(6'h10);if(vector!==4)$fatal(1,"Lost interrupt stack selection");
        select(0);data=0;tick;
        select(6'h38);data=0;tick;
        select(6'h10);if(vector!==0)$fatal(1,"IS/CURMODE vector after explicit PSL write");
        select(6'h37);data=32'h00400000;#1;
        if(vector!==1)$fatal(1,"REI valid AST vector %b",vector);
        data=32'h01010000;#1;
        if(vector!==3)$fatal(1,"REI invalid saved PSL vector %b",vector);
        $display("PASS: INT PSL fields, clock gating, arbitration, acknowledgement and REI");$finish;
    end
endmodule
