`timescale 1ns/1ps
module tb_store_tb;
    reg force_parity=0, clk=0, advance=1, lookup=0, writing=0;
    reg [31:0] va;
    reg [1:0] update;
    reg [23:0] rotated;
    wire ready, dirty, miss;
    wire [3:0] prot, vector;
    wire [1:0] hits, tag_fault;
    wire [2:0] data_fault;
    wire [23:0] pa;
    wire [22:1] requests;
    wire [4:0] winner;
    wire inhibit;
    ka750_tb_store store(clk,advance,lookup,force_parity,2'b0,va,update,rotated,ready,hits,pa,prot,dirty,tag_fault,data_fault);
    ka750_trap_requests decode(ready,writing,1'b1,dirty,hits,
        |tag_fault || |data_fault,1'b0,1'b0,1'b0,3'd0,1'b0,
        2'd0,2'd0,2'd0,2'd0,2'd0,2'd0,miss,requests);
    ka750_trap_priority choose(requests,winner,vector,inhibit);

    task automatic tick;
        begin #2;clk=1;#2;clk=0;#2;end
    endtask
    task automatic fill(input [31:0] address, input [31:0] pte, input [1:0] ways);
        begin
            va=address; update=ways; lookup=0;
            rotated={pte[14:0],pte[31:23]};
            tick();
            if(ready!==0 || hits!==0) $fatal(1,"write exposed stale translation");
        end
    endtask
    task automatic probe(input [31:0] address, input wr, input [1:0] expected,
                         input [4:0] trap);
        begin
            va=address; update=0; lookup=1; writing=wr;
            tick();
            if(!ready || hits!==expected || winner!==trap || inhibit!==(trap!=0))
                $fatal(1,"VA=%h hits=%b winner=%d inhibit=%b",address,hits,winner,inhibit);
        end
    endtask
    integer i;
    initial begin
        // Sweep both halves of the array, including process/system aliases.
        for(i=0;i<256;i=i+1) fill({i[7],15'd0,i[6:0],9'd0},0,3);
        for(i=0;i<256;i=i+1) begin
            probe({i[7],15'd0,i[6:0],9'd0},0,0,10);
            if({tag_fault,data_fault}!==0) $fatal(1,"invalid row parity");
            fill({i[7],15'd0,i[6:0],9'd0},32'hb4000000+i,1);
        end
        for(i=0;i<256;i=i+1) begin
            probe({i[7],15'd0,i[6:0],9'h1ff},1,1,0);
            if(pa!=={7'd0,i[7:0],9'h1ff} || prot!==6 || !dirty) $fatal(1,"row %d",i);
        end
        // ECKAC 04D. Force parity on the read alone, in either bank.
        for(i=1;i<=2;i=i+1) begin
            fill(0,0,3);
            fill(0,32'h80000000,i[1:0]);
            force_parity=1;
            probe(0,0,i[1:0],9);
            if(tag_fault!==0 || data_fault!==7 || pa!==0) $fatal(1,"forced parity");
            force_parity=0;
            probe(0,0,i[1:0],0);
        end
        probe(32'h8000ffff,1,1,0);
        // At 1x the next CPU enable can be seven board clocks away.
        advance=0; lookup=0; va=0;
        repeat(6) begin
            tick();
            if(!ready || hits!==1 || pa!==24'h01ffff)
                $fatal(1,"lost translation while CPU paused");
        end
        advance=1; tick();
        if(ready || hits!==0) $fatal(1,"translation was not retired");
        // VMS 4.6 queue at 80002070 and PFN link at 80142070 share row 90.
        fill('h80002070,'hf0000d25,1);
        fill('h80012070,'hf0000d25,2);
        probe('h80002070,0,1,0);
        if(pa!=='h1a4a70) $fatal(1,"queue PA");
        probe('h80012070,0,2,0);
        probe('h80142070,1,0,11);
        if(pa!=='h1a4a70 || dirty || !miss || vector!==11) $fatal(1,"lost write miss");
        fill('h80142070,'hb0000cd6,2);
        probe('h80142070,1,2,11);
        fill('h80142070,'hb4000cd6,2);
        probe('h80142070,1,2,0);
        if(pa!=='h19ac70) $fatal(1,"wrong write destination");
        probe('h80002070,0,1,0);
        if(pa!=='h1a4a70) $fatal(1,"queue translation corrupted");
        fill('h80142070,'hb4000cd6,3);
        probe('h80142070,1,3,9);
        // Flip stored bits separately in every data parity slice and tag.
        fill('h80142070,'hb4000cd6,1);
        fill('h80012070,'hf0000d25,2);
        for(i=0;i<40;i=i+1) begin
            store.bank[0].ram[144][i]=~store.bank[0].ram[144][i];
            probe('h80142070,0,i>=23 && i<39 ? 0 : 1,9);
            store.bank[0].ram[144][i]=~store.bank[0].ram[144][i];
        end
        $display("PASS 512 translation slots, colliding VMS addresses, write retry and parity faults");
        $finish;
    end
endmodule
