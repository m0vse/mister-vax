// Drive the RDM side of the system arbitration boundary without ROMs.
// KA750 TD fig. 2-63 and ECKAC4 lines 5879–5898, 6541, 6886–6889.
module rdm_cmi_tb;
    reg clk=0, reset=1, request=0, writing=0;
    reg [31:0] ma=0;
    reg response=0;
    wire rd,wr;
    wire [7:0] be;
    wire [63:0] payload;
    ka750_system dut(.clk(clk),.reset(reset),.cpu_reset(1'b0),.cpu_advance(1'b0),
        .peer_lock_request(1'b0),.peer_unlock(1'b0),.aclo(1'b0),.rx(1'b1),
        .disk_mount(2'b0),.mba_mount(1'b0),.base_page(8'h30),
        .installed_bytes(25'h200000),.DDRAM_BUSY(1'b0),.DDRAM_DOUT(64'h12345678),
        .DDRAM_DOUT_READY(response),.DDRAM_RD(rd),.DDRAM_WE(wr),
        .DDRAM_DIN(payload),.DDRAM_BE(be));
    task tick;
        begin #1;clk=1;#1;clk=0;#1;end
    endtask
    task transfer(input [31:0] command,input bit invalid);
        bit seen;
        begin
            ma=command; writing=command[27]; request=1; seen=0;
            for(integer n=0;n<24 && !dut.cmi_done;n++) begin
                tick();
                response=rd;
                if(rd || wr) begin
                    if(invalid || seen || wr!==writing) $fatal(1,"unexpected DDR cycle");
                    if(wr && (be!==(command[2] ? {command[31:28],4'b0} : {4'b0,command[31:28]}) ||
                       payload[31:0]!==32'hdeadbeef)) $fatal(1,"CMI %h BE %h",command,be);
                    seen=1;
                end
                #1;
            end
            if(!dut.cmi_done || dut.cmi_fault!==invalid || seen==invalid)
                $fatal(1,"CMI %h completion %b fault %b seen %b",command,dut.cmi_done,dut.cmi_fault,seen);
            tick(); request=0; response=0; tick();
        end
    endtask
    initial begin
        force dut.cmi_req=request;
        force dut.cmi_wr=writing;
        force dut.cmi_ma=ma;
        force dut.cmi_md=32'hdeadbeef;
        tick(); tick(); reset=0; tick();
        transfer('hf8f40000,1);
        transfer('h18000000,0);
        transfer('he8000007,0);
        transfer('hf80f0f0f,0);
        transfer('h02000000,0);
        if(!dut.shared_grant || dut.peer_lock_granted) $fatal(1,"RDM lock ownership");
        transfer('hfa000000,0);
        if(dut.shared_grant) $fatal(1,"RDM unlock");
        $display("PASS RDM CMI byte masks, longword alignment, NXM and lock ownership");
        $finish;
    end
endmodule
