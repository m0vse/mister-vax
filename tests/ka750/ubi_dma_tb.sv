`timescale 1ns/1ps
module ubi_dma_tb;
    reg clk=0,reset=1; always #5 clk=~clk;
    reg request=0,write_enable=0;
    reg [21:0] word_address=0;
    reg [31:0] write_data=0;
    reg [3:0] byte_enable=0;
    wire ready;
    wire [31:0] read_data;
    wire [1:0] response_status;
    wire dma_request,dma_write,dma_ready;
    wire [21:0] dma_address;
    wire [31:0] dma_data;
    wire [3:0] dma_be;
    reg cpu_request=0,cpu_write=0;
    reg [21:0] cpu_address=0;
    reg [31:0] cpu_data=0;
    reg [3:0] cpu_be=0;
    wire cpu_ready,ram_request,ram_write;
    wire [21:0] ram_address;
    wire [31:0] ram_data;
    wire [3:0] ram_be;
    reg ram_ready=0;
    reg [31:0] ram_read_data=0;
    reg [1:0] ram_status=0;
    reg [31:0] memory [0:1023];
    integer index,lane,delay_count=0;
    reg seen=0,pending=0;

    ka750_ubi_registers #(.DMA_ENABLED(1)) ubi(.clk(clk),.reset(reset),.io_init(1'b0),
        .request(request),.write_enable(write_enable),.word_address(word_address),
        .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
        .response_status(response_status),.br_request_h(),.npr_request_h(),
        .unibus_address(),.unibus_data(),.unibus_command(),
        .dma_request(dma_request),.dma_write(dma_write),.dma_word_address(dma_address),
        .dma_write_data(dma_data),.dma_byte_enable(dma_be),.dma_ready(dma_ready),
        .dma_read_data(ram_read_data),.dma_response_status(ram_status));
    ka750_ram_arbiter arbitration(.clk(clk),.reset(reset),
        .cpu_request(cpu_request),.cpu_write(cpu_write),.cpu_address(cpu_address),
        .cpu_data(cpu_data),.cpu_be(cpu_be),.cpu_ready(cpu_ready),
        .dma_request(dma_request),.dma_write(dma_write),.dma_address(dma_address),
        .dma_data(dma_data),.dma_be(dma_be),.dma_ready(dma_ready),
        .ram_request(ram_request),.ram_write(ram_write),.ram_address(ram_address),
        .ram_data(ram_data),.ram_be(ram_be),.ram_ready(ram_ready));

    always @(posedge clk) begin
        ram_ready<=0;
        if(!ram_request) seen<=0;
        else if(!seen) begin seen<=1;pending<=1;delay_count<=3;end
        if(pending) begin
            if(delay_count!=0) delay_count<=delay_count-1;
            else begin
                pending<=0;ram_ready<=1;
                ram_status<=ram_address<1024 ? 2'b11 : 0;
                if(ram_address<1024) begin
                    ram_read_data<=memory[ram_address];
                    if(ram_write) for(lane=0;lane<4;lane=lane+1)
                        if(ram_be[lane]) memory[ram_address][lane*8+:8]<=ram_data[lane*8+:8];
                end
            end
        end
    end

    task access(input bit wr,input [23:0] address,input [31:0] data,input [3:0] mask,
                output [31:0] result);
        begin
            @(negedge clk);request=1;write_enable=wr;word_address=address[23:2];
            write_data=data;byte_enable=mask;
            while(!ready) @(negedge clk);
            if(response_status!==2'b11)$fatal(1,"UBI register access failed %h",address);
            result=read_data;request=0;@(negedge clk);
        end
    endtask
    reg [31:0] result;
    task write_reg(input [23:0] address,input [31:0] data,input [3:0] mask);
        access(1,address,data,mask,result);
    endtask
    task set_uet(input [15:0] address,input [15:0] data,input [5:0] control);
        begin
            write_reg(24'hfff460,{data,address},15);
            write_reg(24'hfff464,{26'b0,control},3);
        end
    endtask
    task stop_uet;
        begin write_reg(24'hfff464,0,3);repeat(18)@(negedge clk);end
    endtask
    initial begin
        for(index=0;index<1024;index=index+1) memory[index]=32'h11223344;
        repeat(4)@(negedge clk);reset=0;
        write_reg(24'hf30800,32'h80000002,15); // page zero -> PFN 2
        set_uet(16'h0002,16'ha55a,6'h05);
        // Concurrent CPU and DMA transactions use the same backend; the two
        // grants must retain their respective request addresses and masks.
        cpu_request=1;cpu_write=1;cpu_address=22'h120;cpu_data=32'h12345678;cpu_be=15;
        while(!cpu_ready)@(negedge clk);
        cpu_request=0;repeat(20)@(negedge clk);stop_uet;
        if(memory['h100]!==32'ha55a3344 || memory['h120]!==32'h12345678)
            $fatal(1,"Concurrent CPU/UET DATO %h %h",memory['h100],memory['h120]);
        set_uet(16'h0002,0,6'h01);repeat(30)@(negedge clk);stop_uet;
        access(0,24'hfff460,0,15,result);
        if(result[31:16]!==16'ha55a)$fatal(1,"UET DATI %h",result);
        set_uet(16'h0001,16'hff00,6'h07);repeat(30)@(negedge clk);stop_uet;
        if(memory['h100]!==32'ha55aff44)$fatal(1,"UET odd DATOB %h",memory['h100]);

        // Offset rotates bytes, including a longword boundary crossing.
        write_reg(24'hf30800,32'h82000002,15);
        set_uet(16'h0002,16'hbbaa,6'h05);repeat(40)@(negedge clk);stop_uet;
        if(memory['h100]!==32'haa5aff44 || memory['h101]!==32'h112233bb)
            $fatal(1,"Offset DATO wrap %h %h",memory['h100],memory['h101]);
        set_uet(16'h0002,0,6'h01);repeat(40)@(negedge clk);stop_uet;
        access(0,24'hfff460,0,15,result);
        if(result[31:16]!==16'hbbaa)$fatal(1,"Offset DATI wrap %h",result);

        // Crossing the MAP boundary must translate the second byte using the
        // next entry, which need not refer to a contiguous physical page.
        write_reg(24'hf30804,32'h82000004,15);
        set_uet(16'h01fe,16'hc0de,6'h05);repeat(50)@(negedge clk);stop_uet;
        if(memory['h17f]!==32'hde223344 || memory['h200]!==32'h112233c0)
            $fatal(1,"MAP boundary DATO %h %h",memory['h17f],memory['h200]);
        set_uet(16'h01fe,0,6'h01);repeat(50)@(negedge clk);stop_uet;
        access(0,24'hfff460,0,15,result);
        if(result[31:16]!==16'hc0de)$fatal(1,"MAP boundary DATI %h",result);

        set_uet(16'h0400,16'hffff,6'h05);repeat(30)@(negedge clk);stop_uet;
        access(0,24'hfff464,0,3,result);
        if(!result[6])$fatal(1,"Invalid MAP did not set UET TO");
        write_reg(24'hfff464,32'h8000,3);
        access(0,24'hfff464,0,3,result);
        if(result[6])$fatal(1,"UET INIT did not clear timeout");
        $display("PASS: UET direct-path NPR reads/writes, byte lanes, offset, page wrap, timeout and shared RAM arbitration");
        $finish;
    end
    initial begin #100000;$fatal(1,"UBI DMA timeout");end
endmodule
