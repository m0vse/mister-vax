`timescale 1ns/1ps
// Exercise the synthesis integration boundary, including its real CCS/MIC.
module mister_system_tb;
    reg host=0,osc=0,reset=1,write=0;
    always #10 host=~host;
    always #160 osc=~osc;
    reg [15:0] address=0;
    reg [7:0] data=0;
    wire [7:0] read_data;
    wire [13:0] cs;
    wire [31:0] wbus;
    wire stopped,parity_error;
    ka750_system dut(.host_clk(host),.reference_osc(osc),.reset(reset),
        .tape_rx_data(8'b0),.tape_rx_valid(1'b0),.tape_tx_ready(1'b1),
        .write(write),.address(address),.write_data(data),.host_read_data(read_data),
        .debug_cs(cs),.debug_wbus(wbus),.debug_stopped(stopped),.debug_parity(parity_error));
    // Operations: write register, masked compare, reset, finish.
    reg [39:0] commands[0:8191];
    integer i,checks=0,vector_count;
    task settle; begin #40000; end endtask
    initial begin
        if(!$value$plusargs("vectors=%d",vector_count)) $fatal(1,"Missing vector count");
        $readmemh("wrapper-vectors.hex",commands,0,vector_count-1);
        settle;
        if(dut.mseq_init_l !== 1'b0) $fatal(1,"UBI14 E132 must assert MSEQ INIT during reset");
        @(negedge host);reset=0;
        @(posedge dut.m_clk_l); #40;
        if(dut.mseq_init_stage !== 1'b1 || dut.mseq_init_l !== 1'b0)
            $fatal(1,"UBI14 E132 released MSEQ INIT before the second M clock");
        @(posedge dut.m_clk_l); #40;
        if(dut.mseq_init_l !== 1'b1) $fatal(1,"UBI14 E132 did not release MSEQ INIT on the second M clock");
        settle;
        for(i=0;i<vector_count;i=i+1) begin
            address=commands[i][31:16];data=commands[i][7:0];
            case(commands[i][39:32])
                1: begin
                    @(negedge host);write=1;@(negedge host);write=0;settle;
                end
                2: begin
                    #1;
                    if((read_data & commands[i][15:8]) !== data)
                        $fatal(1,"Wrapper compare %0d addr=%h got=%h mask=%h expected=%h CS=%h",i,address,read_data,commands[i][15:8],data,cs);
                    checks=checks+1;
                end
                3: begin reset=1;settle;reset=0;settle;end
                255: begin
                    if(checks!=54) $fatal(1,"Missing wrapper checks: %0d",checks);
                    $display("PASS: MiSTer system, six original literal programs, 54 register/stop comparisons");
                    $finish;
                end
                default: $fatal(1,"Invalid wrapper vector %0d",i);
            endcase
        end
        $fatal(1,"Missing wrapper test terminator");
    end
    initial begin #100000000; $fatal(1,"MiSTer wrapper timeout"); end
endmodule
