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
    reg memory_complete=0;
    reg [21:0] memory_address=0;
    reg [31:0] memory_data=0;
    reg [6:0] memory_checks=7'h3c;
    wire [31:0] checked_memory_data;
    wire [1:0] checked_memory_status;
    localparam [31:0] ECC_DATA=32'h89abcdef;
    reg [38:0] ecc_flip=0;
    wire [6:0] ecc_checks,zero_checks;
    wire [31:0] corrected;
    wire single_error,double_error;
    integer first,second;
    ka750_ms750_ecc reference_ecc(.data(ECC_DATA),.stored_checks(7'b0),.generated_checks(ecc_checks));
    ka750_ms750_ecc zero_ecc(.data(32'b0),.stored_checks(7'b0),.generated_checks(zero_checks));
    ka750_ms750_ecc checked_ecc(.data(ECC_DATA ^ ecc_flip[31:0]),
        .stored_checks(ecc_checks ^ ecc_flip[38:32]),.corrected_data(corrected),
        .single_error(single_error),.double_error(double_error));
    always #5 clk=~clk;
    ka750_ms750_control #(.BOOT_ROM_FILE("")) dut(.clk(clk),.reset(reset),.power_reset(power_reset),
        .early_rom(early_rom),.ram_bytes(ram_bytes),.full_memory_write(full_write),
        .request(request),.write_enable(write_enable),.word_address(word_address),
        .write_data(write_data),.byte_enable(byte_enable),.ready(ready),.read_data(read_data),
        .memory_complete(memory_complete),.memory_write(1'b0),.memory_address(memory_address),
        .memory_data(memory_data),.memory_write_data(32'b0),.memory_checks(memory_checks),.memory_status(2'b11),
        .checked_memory_data(checked_memory_data),.checked_memory_status(checked_memory_status),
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
    task memory_read(input [21:0] address,input [31:0] data,input [6:0] checks,
                     input [31:0] expected_data,input [1:0] expected_status);
        begin
            @(negedge clk);memory_address=address;memory_data=data;memory_checks=checks;
            memory_complete=1;
            @(negedge clk);memory_complete=0;
            if(checked_memory_data!==expected_data || checked_memory_status!==expected_status)
                $fatal(1,"MS750 memory address=%h status=%h data=%h",address,checked_memory_status,checked_memory_data);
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
        ram_bytes=24'h400000;transfer(0,24'hf20008,0,15,32'h010000aa,3);
        ram_bytes=24'h800000;transfer(0,24'hf20008,0,15,32'h0100aaaa,3);
        ram_bytes=24'he00000;transfer(0,24'hf20008,0,15,32'h0200aaa5,3);
        transfer(1,24'hf20000,32'hffffffff,15,0,3);
        transfer(0,24'hf20000,0,15,32'h1fffffff,3);
        transfer(1,24'hf20000,0,1,0,3);
        transfer(0,24'hf20000,0,15,32'h1fffff00,3);
        transfer(1,24'hf20004,32'hffffffff,15,0,3);
        transfer(0,24'hf20004,0,15,32'hffffffff,3);
        transfer(1,24'hf20004,0,8,0,3);
        transfer(0,24'hf20004,0,15,32'h00ffffff,3);
        transfer(0,24'hf20400,0,15,32'h12345678,3);
        transfer(0,24'hf20500,0,15,32'h55aaaa55,3);
        transfer(0,24'hf207fc,0,15,32'h89abcdef,3);
        transfer(1,24'hf20400,32'hffffffff,15,0,0);
        transfer(0,24'hf20400,0,15,32'h12345678,3);
        early_rom=1;transfer(0,24'hf20400,0,15,32'h78563412,3);
        transfer(0,24'hf207fc,0,15,32'hfedcba98,3);
        transfer(1,24'hf20000,32'hffffffff,15,0,3);
        transfer(1,24'hf20000,0,15,0,3);
        transfer(1,24'hf20004,32'h10000000,15,0,3);
        memory_read(22'h80,1,7'h3c,0,2);
        transfer(0,24'hf20000,0,15,32'h20000258,3);
        memory_read(22'h100,3,7'h3c,3,1);
        memory_read(22'h180,3,7'h3c,3,1);
        transfer(0,24'hf20000,0,15,32'he0000441,3);
        transfer(1,24'hf20000,32'ha0000000,8,0,3);
        transfer(0,24'hf20000,0,15,32'hc0000441,3);
        transfer(1,24'hf20000,32'hc0000000,8,0,3);
        transfer(0,24'hf20000,0,15,32'h00000441,3);
        transfer(1,24'hf20004,32'h0a000200,15,0,3);
        memory_read(22'h80,1,7'h3c,1,3);
        transfer(0,24'hf20004,0,15,32'h0a00023c,3);
        transfer(1,24'hf20004,32'h18000200 | 32'h04000064,15,0,3);
        memory_read(22'h100,0,7'h3c,0,3);
        memory_read(22'h80,0,7'h3c,1,2);
        if(zero_checks!==7'h3c || single_error!==0 || double_error!==0 || corrected!==ECC_DATA)
            $fatal(1,"MS750 ECC clean word or zero initialization");
        for(first=0;first<39;first=first+1) begin
            ecc_flip=39'b1<<first; #1;
            if(single_error!==1 || double_error!==0 || corrected!==ECC_DATA)
                $fatal(1,"MS750 ECC single bit %0d",first);
            for(second=first+1;second<39;second=second+1) begin
                ecc_flip=(39'b1<<first) | (39'b1<<second); #1;
                if(single_error!==0 || double_error!==1)
                    $fatal(1,"MS750 ECC double bit %0d %0d",first,second);
            end
        end
        $display("PASS: MS750 capacity map, CSR, bootstrap ROMs and all single/double ECC bit positions");$finish;
    end
    initial begin #10000;$fatal(1,"MS750 controller timeout");end
endmodule
