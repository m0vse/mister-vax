// Use integer arithmetic as an independent reference for the ALP/CLA.
module bcd_tb;
    reg [31:0] a,b;
    reg sub,cin;
    wire [31:0] result;
    wire cout;
    ka750_bcd dut(.a(a),.b(b),.subtract(sub),.carry_in(cin),.result(result),.carry_out(cout));

    function automatic [31:0] encode(input integer value);
        integer i;
        begin
            for(i=0;i<4;i=i+1) begin
                encode[24-8*i+:4]=value%10;
                value=value/10;
                encode[28-8*i+:4]=value%10;
                value=value/10;
            end
        end
    endfunction

    task check(input integer lhs,rhs);
        integer mode,v;
        reg overflow;
        begin
            a=encode(lhs); b=encode(rhs);
            for(mode=0;mode<4;mode=mode+1) begin
                sub=mode[1]; cin=mode[0];
                v=sub ? lhs-rhs-cin : lhs+rhs+cin;
                overflow=v<0 || v>=100000000;
                if(v<0) v=v+100000000;
                #1;
                if({cout,result}!=={overflow,encode(v)})
                    $fatal(1,"BCD %h %h sub %b carry in %b got %b %h",a,b,sub,cin,cout,result);
            end
        end
    endtask

    integer i,j,p;
    initial begin
        if(encode(12345678)!==32'h78563412) $fatal(1,"byte order");
        for(p=1;p<=10000000;p=p*10) begin
            check(p-1,0);
            check(0,p);
            for(i=0;i<10;i=i+1)
                for(j=0;j<10;j=j+1) begin
                    check(i*p+p-1,j*p);
                    check(i*p,j*p+p-1);
                end
        end
        sub=0;cin=0;a=32'h66666666;b=32'he4e4e4e4;#1;
        if(result!==32'h30313131) $fatal(1,"DC608 quasi-BCD correction");
        a=32'hc0000000;b=32'h40000000;#1;
        if(dut.gen_c[1]!==0) $fatal(1,"DC608 table 4 C+4");
        b=32'h60000000;#1;
        if(dut.gen_c[1]!==1) $fatal(1,"DC608 table 4 C+6");
        check(99999999,99999999);
        check(87654321,12345678);
        for(i=0;i<1024;i=i+1) check($urandom_range(99999999,0),$urandom_range(99999999,0));
        $display("PASS eight-digit BCD add/subtract, byte order, carry and borrow");
        $finish;
    end
endmodule
