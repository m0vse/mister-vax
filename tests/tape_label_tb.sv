module tape_label_tb;
    reg clk=0,mount=0,ack=0,wr=0,guest_rd=0;
    reg [63:0] size=262144;
    reg [13:0] addr=0;
    reg [7:0] data=0;
    reg [31:0] guest_lba=42;
    wire [31:0] lba;
    wire rd,guest_ack;
    wire [4:0] id;
    tape_label dut(.*);
    task tick;
        begin #1;clk=1;#1;clk=0;end
    endtask
    integer i,fd,want;
    reg [7:0] sector[0:511];
    task transfer(input integer n);
        begin
            if(!rd || lba!=n) $fatal(1,"expected label LBA %d",n);
            if(fd) begin
                if($fseek(fd,512*n,0) || $fread(sector,fd)!=512) $fatal;
            end
            ack=1;
            for(i=0;i<512;i=i+1) begin
                addr=i;data=fd ? sector[i] : 0;wr=1;tick();
                if(guest_ack || rd) $fatal(1,"leaked label transfer");
                wr=0;tick();
            end
            if(!fd && ~dut.crc!==32'hb2aa7578) $fatal(1,"CRC32");
            ack=0;tick();tick();
        end
    endtask
    string path;
    initial begin
        fd=0;want=0;
        if($value$plusargs("image=%s",path)) begin
            fd=$fopen(path,"rb");
            if(!fd || !$value$plusargs("id=%d",want)) $fatal;
        end
        mount=1;tick();mount=0;guest_rd=1;tick();
        transfer(6);
        if(want==16 || want==19) transfer(273);
        if(id!==want || !rd || lba!=42) $fatal(1,"label %d expected %d",id,want);
        ack=1;tick();if(!guest_ack) $fatal;
        mount=1;tick();mount=0;tick();
        if(rd || guest_ack || id!=0) $fatal(1,"swap");
        ack=0;tick();if(!rd || lba!=6) $fatal;
        size=0;mount=1;tick();mount=0;guest_rd=0;tick();
        if(rd || id!=0) $fatal(1,"eject");
        $display("PASS TU58 label %d, arbitration, swap and eject",want);
    end
endmodule
