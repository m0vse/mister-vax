`timescale 1ns/1ps
module rdm_trap_halt_tb;
    reg clk=0,reset=1,write=0,m_clk=0,microtrap_l=1,trace=0;
    reg [15:0] address=0;
    reg [7:0] data=0;
    reg [13:0] cs=0;
    reg vbus_load=0,parity_error=0;reg [39:0] visibility=0;
    wire trap_stop,match_stop,scan_halt;
    wire [13:0] address_drive;
    wire [7:0] result;
    always #5 clk=~clk;
    rdm_clock_registers dut(.host_clk(clk),.reset(reset),.write(write),
        .address(address),.write_data(data),.read_data(result),.read_valid(),
        .write_valid(),.reference_osc(clk),.b_clk_l(1'b1),.m_clk_l(m_clk),
        .cf_trace_enable(trace),.microtrap_l(microtrap_l),.cf_vbus_load(vbus_load),
        .cs_parity_error(parity_error),.cs_address(cs),
        .vbus_parallel(visibility),.clk_ctrl_h(),.dc_low(),.rd_control(),.clock_stopped(),
        .micro_addr_inh_l(),.address_drive(address_drive),.dcs_control(),
        .parity_scan_halt(scan_halt),.match_clock_stop(match_stop),.trap_clock_stop(trap_stop));
    task write_register(input [15:0] reg_address,input [7:0] value);
        begin
            @(negedge clk);address=reg_address;data=value;write=1;
            @(negedge clk);write=0;
        end
    endtask
    task control(input [7:0] value);
        write_register(16'hf81e,value);
    endtask
    task edge_m(input [13:0] current_cs,input trap_active);
        begin
            cs=current_cs;microtrap_l=!trap_active;#5;m_clk=1;#5;m_clk=0;#5;
        end
    endtask
    task expect_vector(input [13:0] captured);
        begin
            address=16'hf822;#1;if(result!==captured[7:0])$fatal(1,"Wrong captured low address");
            address=16'hf823;#1;if(result!=={2'b00,captured[13:8]})$fatal(1,"Wrong captured high address");
        end
    endtask
    task scan_edge(input parity_of_previous_word);
        begin
            @(negedge clk);parity_error=parity_of_previous_word;m_clk=1;
            @(negedge clk);m_clk=0;
            @(negedge clk);
        end
    endtask
    initial begin
        repeat(2)@(negedge clk);reset=0;
        control(8'h20);edge_m(14'h0028,1);
        if(trap_stop!==0)$fatal(1,"Master halt disabled");
        control(8'h08);edge_m(14'h002a,1);
        if(trap_stop!==0)$fatal(1,"Trap halt disabled");
        control(8'h28);edge_m(14'h1805,0);
        if(trap_stop!==0)$fatal(1,"Ordinary microinstruction halted");
        visibility=40'hf0e1d2c3b4;
        edge_m(14'h0028,1);
        if(trap_stop!==1)$fatal(1,"Microtrap did not latch halt");
        expect_vector(14'h0028);
        visibility=0;trace=1;edge_m(14'h0123,0);
        expect_vector(14'h0028);
        if(dut.vbus!==40'hf0e1d2c3b4)$fatal(1,"Trap visibility was not captured at the vector edge");
        control(0);if(trap_stop!==0)$fatal(1,"Master halt disable did not release latch");
        edge_m(14'h1804,0);expect_vector(14'h1804);
        trace=0;control(8'h28);edge_m(14'h002f,1);expect_vector(14'h002f);
        control(0);edge_m(14'h1800,0);control(8'h28);
        edge_m(14'h1aaa,0);if(trap_stop!==0)$fatal(1,"Address inside DCS halted");
        edge_m(14'h0310,0);if(trap_stop!==1)$fatal(1,"DCS departure did not stop");
        expect_vector(14'h0310);
        control(0);edge_m(14'h1800,0);edge_m(14'h0390,0);
        if(trap_stop!==0)$fatal(1,"Disabled DCS departure halted");
        write_register(16'hf802,8'h88);
        control(8'h28);edge_m(14'h1800,1);
        if(trap_stop!==0)$fatal(1,"Inhibited MIC trap halted a forced DCS address");
        edge_m(14'h1000,0);
        if(trap_stop!==1)$fatal(1,"Enabled trap halt missed a forced non-DCS address");
        control(0);
        write_register(16'hf804,8'h01);
        write_register(16'hf805,8'h18);
        write_register(16'hf802,8'h01);
        control(8'h08);edge_m(14'h1800,0);
        if(match_stop!==0)$fatal(1,"Nonmatching address halted");
        edge_m(14'h1801,0);
        if(match_stop!==1 || trap_stop!==0)$fatal(1,"Address match did not independently halt");
        expect_vector(14'h1801);
        edge_m(14'h1811,0);expect_vector(14'h1801);
        write_register(16'hf802,8'h00);
        if(match_stop!==0)$fatal(1,"Disabling stop-on-match did not release the halt");
        edge_m(14'h1801,0);
        if(match_stop!==0)$fatal(1,"Disabled address match halted");
        // CF visibility load is level-sensitive, then retained.
        vbus_load=1;visibility=40'h123456789a;repeat(2)@(negedge clk);
        visibility=40'habcdef0123;repeat(2)@(negedge clk);
        vbus_load=0;visibility=0;repeat(2)@(negedge clk);
        if(dut.vbus!==40'habcdef0123)$fatal(1,"CF visibility load did not retain latest pins");
        control(8'h28);edge_m(14'h003e,1);repeat(2)@(negedge clk);
        if(dut.vbus!==40'habcdef0123)$fatal(1,"Trap replaced the explicit CF visibility sample");
        control(0);write_register(16'hf802,8'h60);write_register(16'hf802,8'h00);
        control(8'h28);visibility=40'h1111000000;edge_m(14'h003e,1);repeat(2)@(negedge clk);
        if(dut.vbus!==40'h1111000000)$fatal(1,"New burst failed to capture the trap visibility");
        control(0);
        for(integer bit_number=0;bit_number<64;bit_number=bit_number+1) begin
            write_register(16'hf805,8'h80);
            write_register(16'hf805,8'h00);
        end
        if(dut.vbus!==40'hffffffffff)$fatal(1,"VBUS serial input did not shift in ones");
        for(integer bit_number=0;bit_number<64;bit_number=bit_number+1) begin
            write_register(16'hf805,8'hc0);
            write_register(16'hf805,8'h40);
        end
        if(dut.vbus!==40'h0)$fatal(1,"VBUS serial input did not shift in zeros");

        // The scan must start from CSAMR and stop on parity at any word.
        write_register(16'hf804,8'h20);
        write_register(16'hf805,8'h00);
        write_register(16'hf802,8'hf8);
        control(8'h48);
        if(address_drive!==14'h20)$fatal(1,"Parity scan ignored CSAMR");
        scan_edge(0);scan_edge(0);scan_edge(1);
        if(!scan_halt || address_drive!==14'h23)$fatal(1,"Parity pipeline failed to halt at fault+2");
        control(0);scan_edge(0);
        if(!scan_halt || address_drive!==14'h23)$fatal(1,"CSBUF was lost after DC LOW release");
        write_register(16'hf802,8'h60);
        if(scan_halt || address_drive!==14'h3fff)$fatal(1,"Exiting parity scan did not release CS");
        $display("PASS: RDM real trap-vector capture, halt retention, visibility and parity scan");$finish;
    end
endmodule
