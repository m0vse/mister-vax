`timescale 1ns/1ps
module cmi_ram_tb;
    reg clk=0;always #5 clk=~clk;
    reg b_clk_l=0;always #100 b_clk_l=~b_clk_l;
    reg reset=1,master_busy=1;
    reg [31:0] master_data=32'hffffffff;
    reg [2:0] selection=0;
    wire [23:0] ram_bytes;
    vax750_ram_size capacity(.selection(selection),.bytes(ram_bytes));
    wire [31:0] data_out;
    wire slave_busy,request,write_enable;
    wire [1:0] status;
    wire [21:0] word_address;
    wire [31:0] write_data,transactions;
    wire [3:0] byte_enable;
    reg ready=0;
    reg [31:0] read_data=0;
    ka750_cmi_ram dut(.clk(clk),.reset(reset),.b_clk_l(b_clk_l),.ram_bytes(ram_bytes),
        .cmi_data_h(master_data & data_out),.master_dbbz_l(master_busy),.data_out_h(data_out),
        .dbbz_out_l(slave_busy),.status_out_l(status),.request(request),.write_enable(write_enable),
        .word_address(word_address),.write_data(write_data),.byte_enable(byte_enable),
        .ready(ready),.read_data(read_data),.response_status(2'b11),.transactions(transactions));
    reg armed=1;
    integer delay_count=0,backend_count=0;
    reg [21:0] expected_address;
    reg [31:0] expected_write;
    reg [3:0] expected_mask;
    reg expected_wr;
    always @(posedge clk) begin
        ready<=0;
        if(!request) begin armed<=1;delay_count<=17;end
        else if(armed) begin
            if(delay_count>0) delay_count<=delay_count-1;
            else begin
                if(word_address!==expected_address || write_enable!==expected_wr)
                    $fatal(1,"Wrong CMI request/address");
                if(expected_wr && (write_data!==expected_write || byte_enable!==expected_mask))
                    $fatal(1,"Wrong CMI payload/mask %h %h",write_data,byte_enable);
                read_data<=32'ha5000000 | {10'b0,word_address};
                ready<=1;armed<=0;backend_count<=backend_count+1;
            end
        end
    end
    task transfer;
        input wr;
        input [23:0] address;
        input [3:0] mask;
        input [31:0] payload;
        input mapped;
        integer before_count;
        begin
            expected_address=address[23:2];expected_wr=wr;expected_write=payload;expected_mask=mask;
            before_count=backend_count;
            @(negedge b_clk_l);#20;master_busy=0;
            master_data={mask,wr,2'b00,1'b1,address};
            @(posedge b_clk_l);#30;master_busy=1;master_data=wr ? payload : 32'hffffffff;
            if(mapped) begin
                if(slave_busy!==0) $fatal(1,"Slave did not retain DBBZ");
                wait(status==0);
                if(!wr && data_out!==(32'ha5000000 | {10'b0,address[23:2]}))
                    $fatal(1,"Read response data");
                if(slave_busy!==1 || backend_count!=before_count+1) $fatal(1,"Wrong final cycle");
                @(posedge b_clk_l);#30;
                if(status!==3 || data_out!==32'hffffffff) $fatal(1,"Response not released");
            end else begin
                repeat(4) @(posedge b_clk_l);#30;
                if(backend_count!=before_count || slave_busy!==1 || status!==3 || data_out!==32'hffffffff)
                    $fatal(1,"Out-of-range request aliased or acknowledged");
            end
            master_data=32'hffffffff;
            repeat(2) @(posedge b_clk_l);
        end
    endtask
    initial begin
        #40;reset=0;
        transfer(0,24'h1000,15,0,1);
        for(integer lane=0;lane<4;lane=lane+1)
            transfer(1,24'h1000+lane,4'b0001<<lane,32'h89abcdef,1);
        for(integer size=0;size<8;size=size+1) begin
            selection=size;#20;
            transfer(0,ram_bytes-4,15,0,1);
            transfer(0,ram_bytes,15,0,0);
            transfer(1,ram_bytes,15,32'hbadc0de,0);
        end
        $display("PASS: CMI read/write phases, variable latency, byte masks, all installed-size boundaries and no wrapping");
        $finish;
    end
    initial begin #100000;$fatal(1,"Timeout");end
endmodule
