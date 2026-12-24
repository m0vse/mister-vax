`timescale 1ns/1ps
module cmi_ddram_tb;
    reg clk=0;always #5 clk=~clk;
    reg reconfigure=0;
    reg [23:0] ram_bytes=32;
    reg power_reset=1,abort_request=0,request=0,write_enable=0,busy=0,dout_ready=0;
    reg [21:0] word_address=0;
    reg [31:0] write_data=0;
    reg [3:0] byte_enable=15;
    reg [63:0] dout=0;
    wire ready,initialized,rd,we;
    wire [31:0] read_data;
    wire [6:0] read_checks;
    wire [1:0] response_status;
    wire [7:0] burst_count,be;
    wire [28:0] address;
    wire [63:0] din;
    vax750_cmi_ddram dut(.clk(clk),.power_reset(power_reset),.reconfigure(reconfigure),.abort_request(abort_request),
        .ram_bytes(ram_bytes),.initialized(initialized),.request(request),.write_enable(write_enable),.disable_ecc(1'b0),
        .word_address(word_address),.write_data(write_data),.byte_enable(byte_enable),
        .ready(ready),.read_data(read_data),.read_checks(read_checks),.response_status(response_status),.busy(busy),
        .burst_count(burst_count),.address(address),.dout(dout),.dout_ready(dout_ready),
        .din(din),.be(be),.rd(rd),.we(we));
    reg [63:0] memory[0:7];
    reg [63:0] last_words[0:1];
    reg pending=0;
    reg [28:0] pending_address;
    integer delay_count=0,reads=0,writes=0,i;
    // Avalon: one accepted read yields one delayed beat. busy blocks acceptance.
    always @(posedge clk) begin
        dout_ready<=0;
        if(!power_reset && (rd || we) && !busy) begin
            if(!((address>=29'h6000000 && address<29'h6000008) ||
                 (address>=29'h637fffe && address<=29'h637ffff)) || burst_count!=1)
                $fatal(1,"Incorrect DDR window/address/burst");
            if(rd) begin
                if(pending) $fatal(1,"Duplicate DDR read");
                pending<=1;pending_address<=address;delay_count<=6;reads<=reads+1;
            end
            if(we) begin
                for(i=0;i<8;i=i+1) if(be[i]) begin
                    if(address>=29'h637fffe) last_words[address[0]][i*8 +:8]<=din[i*8 +:8];
                    else memory[address-29'h6000000][i*8 +:8]<=din[i*8 +:8];
                end
                writes<=writes+1;
            end
        end
        if(pending) begin
            if(delay_count==0) begin
                dout<=pending_address>=29'h637fffe ? last_words[pending_address[0]] : memory[pending_address-29'h6000000];
                dout_ready<=1;pending<=0;
            end else delay_count<=delay_count-1;
        end
    end
    task transaction;
        input wr;
        input [21:0] addr;
        input [31:0] data;
        input [3:0] mask;
        input [31:0] expected;
        reg [28:0] held_address;
        reg [63:0] held_data;
        reg [7:0] held_be;
        begin
            @(negedge clk);request=1;write_enable=wr;word_address=addr;write_data=data;byte_enable=mask;busy=1;
            wait(rd || we);@(negedge clk);
            held_address=address;held_data=din;held_be=be;
            repeat(4) begin
                @(negedge clk);
                if(address!==held_address || din!==held_data || be!==held_be || !(rd || we))
                    $fatal(1,"Command changed under backpressure");
            end
            busy=0;wait(ready);@(negedge clk);
            if(!wr && read_data!==expected) $fatal(1,"Read %h expected %h",read_data,expected);
            if(response_status!==3) $fatal(1,"Bad CMI status");
            request=0;repeat(3) @(negedge clk);
        end
    endtask
    reg [2:0] selection=0;
    wire [23:0] bytes;
    vax750_ram_size capacity(.selection(selection),.bytes(bytes));
    reg [23:0] sizes[0:7];
    initial begin
        last_words[0]=64'h0000003c00000000;
        last_words[1]=64'h0000003c00000000;
        sizes[0]='h200000;sizes[1]='h020000;sizes[2]='h040000;sizes[3]='h080000;
        sizes[4]='h100000;sizes[5]='h400000;sizes[6]='h800000;sizes[7]='he00000;
        for(integer n=0;n<8;n=n+1) begin selection=n;#1;if(bytes!==sizes[n]) $fatal(1,"RAM size selector");end
        @(negedge clk);power_reset=0;
        wait(initialized);@(negedge clk);
        if(writes!=8) $fatal(1,"Cold initialization length");
        transaction(0,0,0,15,0);
        if(read_checks!==7'h3c) $fatal(1,"Incorrect MS750 check bits after cold clear");
        transaction(1,0,32'h12345678,15,0);
        transaction(1,1,32'h89abcdef,15,0);
        // An upset in an untouched byte must be corrected before a partial merge.
        memory[0][31]=~memory[0][31];
        transaction(1,0,32'h00ee00ff,5,0);
        transaction(0,0,0,15,32'h12ee56ff);
        transaction(0,1,0,15,32'h89abcdef);
        transaction(0,2,0,15,0);
        // Aborted read must drain its response before a later request starts.
        @(negedge clk);request=1;write_enable=0;word_address=1;
        wait(rd);@(negedge clk);abort_request=1;request=0;
        repeat(14) begin @(negedge clk);if(ready) $fatal(1,"Cancelled read acknowledged");end
        abort_request=0;
        transaction(0,0,0,15,32'h12ee56ff);
        if(reads!=7 || writes!=11) $fatal(1,"Repeated/lost transactions reads=%d writes=%d",reads,writes);
        transaction(1,22'h37ffff,32'hdeadbeef,15,0);
        transaction(0,22'h37ffff,0,15,32'hdeadbeef);
        transaction(0,22'h37fffe,0,15,0);
        transaction(0,0,0,15,32'h12ee56ff);
        @(negedge clk);request=1;write_enable=0;word_address=1;
        wait(rd);@(negedge clk);request=0;abort_request=1;reconfigure=1;ram_bytes=16;
        @(negedge clk);reconfigure=0;
        if(initialized) $fatal(1,"Size change did not invalidate RAM readiness");
        wait(initialized);@(negedge clk);abort_request=0;
        if(writes!=16) $fatal(1,"Reconfigured RAM clear length");
        transaction(0,0,0,15,0);
        $display("PASS: RAM sizes; DDR cold clear, backpressure, byte lanes, adjacent words, highest 14 MB address, cancelled read draining and size changes");
        $finish;
    end
    initial begin #30000;$fatal(1,"Timeout");end
endmodule
