`timescale 1ns/1ps
module traps_tb;
    reg enable_bus, wr, checking, dirty, parity, denied, bus_fault, odd_ub, source;
    reg [2:0] code;
    reg [1:0] hit, active, xb_parity, xb_bus, xb_odd, xb_miss, xb_acv;
    wire miss;
    wire [22:1] decoded;
    reg [22:1] injected;
    reg inject;
    wire [4:0] number;
    wire [3:0] vector;
    wire inhibit;
    ka750_trap_requests detect(enable_bus,wr,checking,dirty,hit,parity,denied,
        bus_fault,odd_ub,code,source,active,xb_parity,xb_bus,xb_odd,xb_miss,xb_acv,
        miss,decoded);
    ka750_trap_priority encode(inject ? injected : decoded,number,vector,inhibit);

    // Table 2, traps 22 to 1. Check every winner independently of the decoder.
    localparam [87:0] VECTORS = 88'hd98845167feba8328888c0;
    task automatic check_winner(input integer first);
        begin
            #1;
            if(number!==first[4:0] || inhibit!==(first>0 && first<=18))
                $fatal(1,"priority expected %d got %d inhibit=%b",first,number,inhibit);
            if(first>0 && vector!==VECTORS[4*(first-1)+:4])
                $fatal(1,"wrong vector %h for request %d",vector,first);
        end
    endtask
    integer a,b,k;
    reg [22:1] expected;
    initial begin
        inject=1;
        injected=0;
        check_winner(0);
        for(a=1;a<=22;a=a+1) begin
            for(b=a;b<=22;b=b+1) begin
                injected=0;
                injected[a]=1;
                injected[b]=1;
                check_winner(a);
            end
        end
        inject=0;
        active=0; xb_parity=0; xb_bus=0; xb_odd=0; xb_miss=0; xb_acv=0;
        source=0;
        for(k=0;k<8192;k=k+1) begin
            {code,enable_bus,wr,checking,dirty,hit,parity,denied,bus_fault,odd_ub}=k[12:0];
            expected=0;
            expected[1]=code==7;
            expected[2]=code==6;
            expected[5]=bus_fault;
            if(enable_bus) begin
                expected[6]=odd_ub;
                expected[9]=parity || hit==3;
                if(hit==0) expected[wr ? 11 : 10]=1;
                if(wr && checking && !dirty) expected[11]=1;
                case(code)
                    1: expected[wr ? 17 : 16]=1;
                    2: expected[14]=1;
                    3: expected[15]=1;
                    5: expected[18]=wr;
                    default: ;
                endcase
            end
            expected[wr ? 13 : 12]=denied;
            #1;
            if(decoded!==expected || miss!==(expected[10]||expected[11]))
                $fatal(1,"bus inputs %h decoded=%h expected=%h miss=%b",k,decoded,expected,miss);
        end
        enable_bus=0; denied=0; bus_fault=0;code=0;
        for(k=0;k<8192;k=k+1) begin
            {source,active,xb_parity,xb_bus,xb_odd,xb_miss,xb_acv}=k[12:0];
            expected=0;
            for(a=0;a<2;a=a+1) if(active[a]) begin
                if(xb_parity[a]) expected[source ? 3 : 19]=1;
                if(xb_bus[a]) expected[source ? 4 : 20]=1;
                if(xb_odd[a]) expected[6]=1;
                if(xb_miss[a]) expected[source ? 7 : 21]=1;
                if(xb_acv[a]) expected[source ? 8 : 22]=1;
            end
            #1;
            if(decoded!==expected) $fatal(1,"XB inputs %h got %h expected %h",k,decoded,expected);
        end
        $display("PASS 22 trap priorities, all pairs, 8192 bus cases, 8192 instruction buffer cases");
        $finish;
    end
endmodule
