`timescale 1ns/1ps
module ms750_control_tb;
    reg clk=0,reset=1,power_reset=1,early_rom=0;
    reg request=0,write_enable=0,full_write=0;
    reg [23:0] ram_bytes=24'h200000;
    reg [21:0] word_address=0;
    reg [31:0] write_data=0;
    reg [3:0] byte_enable=0;
    wire ready;
    wire [31:0] read_data;
    wire [1:0] status;
    always #5 clk=~clk;
    ka750_ms750_control #(.BOOT_ROM_FILE("")) dut(.clk(clk),.reset(reset),.power_reset(power_reset),
        .early_rom(early_rom),.ram_bytes(ram_bytes),.full_memory_write(full_write),
        .request(request),.write_enable(write_enable),.word_address(word_address),
        .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
        .response_status(status));

    task transfer(input bit wr,input [23:0] address,input [31:0] data,
                  input [3:0] mask,input [31:0] expected,input [1:0] expected_status);
        begin
            @(negedge clk);request=1;write_enable=wr;word_address=address[23:2];
            write_data=data;byte_enable=mask;
            while(!ready) @(negedge clk);
            if(status!==expected_status || (!wr && status==3 && read_data!==expected))
                $fatal(1,"MS750 %h status=%h data=%h expected=%h",address,status,read_data,expected);
            request=0;@(negedge clk);
        end
    endtask
    initial begin
        // Distinct fixture words exercise both ROM sets and the four-socket address space.
        dut.boot_rom[0]=32'h12345678;dut.boot_rom[64]=32'h55aaaa55;
        dut.boot_rom[255]=32'h89abcdef;dut.boot_rom[256]=32'h78563412;
        dut.boot_rom[511]=32'hfedcba98;
        repeat(4)@(negedge clk);reset=0;power_reset=0;
        transfer(0,24'hf20008,0,15,32'h0001ffff,3);
        full_write=1;@(negedge clk);full_write=0;
        transfer(0,24'hf20008,0,15,32'h0000ffff,3);
        reset=1;@(negedge clk);reset=0;
        transfer(0,24'hf20008,0,15,32'h0000ffff,3);
        ram_bytes=24'h020000;transfer(0,24'hf20008,0,15,32'h00000001,3);
        ram_bytes=24'h040000;transfer(0,24'hf20008,0,15,32'h00000003,3);
        ram_bytes=24'h080000;transfer(0,24'hf20008,0,15,32'h0000000f,3);
        ram_bytes=24'h100000;transfer(0,24'hf20008,0,15,32'h000000ff,3);
        ram_bytes=24'h400000;transfer(0,24'hf20008,0,15,32'h01000055,3);
        ram_bytes=24'h800000;transfer(0,24'hf20008,0,15,32'h01005555,3);
        ram_bytes=24'he00000;transfer(0,24'hf20008,0,15,32'h0200aaa5,3);
        transfer(1,24'hf20004,32'hffffffff,15,0,3);
        transfer(0,24'hf20004,0,15,32'h1efffe7f,3);
        transfer(1,24'hf20004,0,8,0,3);
        transfer(0,24'hf20004,0,15,32'h00fffe7f,3);
        transfer(0,24'hf20400,0,15,32'h12345678,3);
        transfer(0,24'hf20500,0,15,32'h55aaaa55,3);
        transfer(0,24'hf207fc,0,15,32'h89abcdef,3);
        transfer(1,24'hf20400,32'hffffffff,15,0,0);
        transfer(0,24'hf20400,0,15,32'h12345678,3);
        early_rom=1;transfer(0,24'hf20400,0,15,32'h78563412,3);
        transfer(0,24'hf207fc,0,15,32'hfedcba98,3);
        $display("PASS: MS750 capacity map, cold flag, CSR masking and both bootstrap ROM sets");$finish;
    end
    initial begin #10000;$fatal(1,"MS750 controller timeout");end
endmodule
