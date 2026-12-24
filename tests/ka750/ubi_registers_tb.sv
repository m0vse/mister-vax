`timescale 1ns/1ps
module ubi_registers_tb;
    reg clk=0;always #5 clk=~clk;
    reg b_clk_l=0;always #100 b_clk_l=~b_clk_l;
    reg reset=1,io_init=0,master_busy=1;
    reg [31:0] master_data=32'hffffffff;
    wire [31:0] data_out,write_data,read_data;
    wire [1:0] status,response_status,ub_command;
    wire slave_busy,request,write_enable,ready,npr;
    wire [21:0] word_address;
    wire [3:0] byte_enable,br;
    wire [17:0] ub_address;
    wire [15:0] ub_data;
    integer map_entry;
    ka750_cmi_ram #(.UBI_REGISTERS(1)) slave(.clk(clk),.reset(reset),.b_clk_l(b_clk_l),
        .ram_bytes(24'h200000),.cmi_data_h(master_data & data_out),.master_dbbz_l(master_busy),
        .data_out_h(data_out),.dbbz_out_l(slave_busy),.status_out_l(status),.request(request),
        .write_enable(write_enable),.word_address(word_address),.write_data(write_data),
        .byte_enable(byte_enable),.ready(ready),.read_data(read_data),.response_status(response_status),.transactions());
    ka750_ubi_registers dut(.clk(clk),.reset(reset),.io_init(io_init),.request(request),
        .write_enable(write_enable),.word_address(word_address),.write_data(write_data),
        .byte_enable(byte_enable),.ready(ready),.read_data(read_data),.response_status(response_status),
        .br_request_h(br),.npr_request_h(npr),.unibus_address(ub_address),.unibus_data(ub_data),
        .unibus_command(ub_command));
    task transfer(input bit wr,input [23:0] address,input [3:0] mask,
                  input [31:0] payload,input [31:0] expected,input bit acknowledged);
        begin
            @(negedge b_clk_l);#20;master_busy=0;
            master_data={mask,wr,2'b00,1'b1,address};
            @(posedge b_clk_l);#30;master_busy=1;master_data=wr ? payload : 32'hffffffff;
            if(acknowledged) begin
                wait(status==0);
                if(!wr && data_out!==expected)$fatal(1,"UBI %h returned %h expected %h",address,data_out,expected);
                @(posedge b_clk_l);#30;
            end else begin
                repeat(4)begin @(posedge b_clk_l);#30;
                    if(status!==3)$fatal(1,"UBI acknowledged unmapped/invalid transfer %h",address);
                end
            end
            master_data=32'hffffffff;repeat(2)@(posedge b_clk_l);
        end
    endtask
    initial begin
        #40;reset=0;
        transfer(1,24'hf30800,15,32'hffffffff,0,1);
        transfer(0,24'hf30800,15,0,32'h82607fff,1);
        transfer(1,24'hf30800,1,32'h00000012,0,1);
        transfer(0,24'hf30800,15,0,32'h82607f12,1);
        transfer(1,24'hf30800,4'h2,32'h00003400,0,1);
        transfer(1,24'hf30800,4'h4,32'h00200000,0,1);
        transfer(1,24'hf30800,4'h8,32'h80000000,0,1);
        transfer(0,24'hf30800,15,0,32'h80203412,1);
        for(map_entry=1;map_entry<511;map_entry=map_entry+1)
            transfer(1,24'hf30800+map_entry*4,15,32'h80000000+map_entry*37,0,1);
        for(map_entry=1;map_entry<511;map_entry=map_entry+1)
            transfer(0,24'hf30800+map_entry*4,15,0,32'h80000000+map_entry*37,1);
        transfer(0,24'hf30800,15,0,32'h80203412,1);
        transfer(1,24'hf30ffc,15,32'h800000aa,0,1);
        transfer(0,24'hf30ffc,15,0,32'h800000aa,1);
        transfer(0,24'hf30800,15,0,32'h80203412,1);
        transfer(1,24'hf30004,15,1,0,1);
        transfer(0,24'hf30004,15,0,0,1); // purge of empty BDP
        transfer(0,24'h001000,15,0,0,0);
        transfer(0,24'hf32800,15,0,0,0); // optional second UBI not fitted
        transfer(1,24'hfff460,15,32'h12345678,0,1);
        transfer(0,24'hfff460,15,0,32'h12345678,1);
        transfer(1,24'hfff460,1,32'hff,0,0); // UET AR must be written as a word
        transfer(0,24'hfff460,15,0,32'h12345678,1);
        transfer(1,24'hfff464,3,32'h00000a19,0,1);
        if(br!==4'ha || npr!==1 || ub_address!==18'h35678 || ub_data!==16'h1234 || ub_command!==0)
            $fatal(1,"UET request register and bus signals");
        transfer(0,24'hfff464,3,0,32'h00000a19,1);
        transfer(1,24'hfff464,3,32'h00008000,0,1);
        if(br!==0 || npr!==0 || ub_address[17:16]!==3)$fatal(1,"UET initialize did not preserve address high bits");
        transfer(0,24'hfff464,12,0,0,0); // no optional PROM
        io_init=1;#30;io_init=0;
        transfer(0,24'hf30800,15,0,32'h80203412,1);
        $display("PASS: UBI CMI MAP, BDP CSR and UET register addressing, masking and request signals");$finish;
    end
    initial begin #2000000;$fatal(1,"UBI register timeout");end
endmodule
