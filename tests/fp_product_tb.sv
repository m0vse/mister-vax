module fp_product_tb;
    reg clk=0,fp_clk_l_rise=1,ldppr=1,ppoen=0;
    reg [63:8] nsbus;
    reg [7:0] mier;
    wire [63:0] ppr;
    wire bbus_oe;
    ka750_fp_product dut(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    task check(input [55:0] fraction, input [7:0] digit);
        reg [63:0] want;
        begin
            nsbus=fraction; mier=digit; want=fraction*digit;
            tick();
            if(ppr!==want || bbus_oe!==ppoen)
                $fatal(1,"fraction %h digit %h got %h expected %h",fraction,digit,ppr,want);
        end
    endtask
    integer i,j;
    reg [63:0] held;
    initial begin
        // Exercise every byte pair in all seven lanes with carries.
        for(i=0;i<256;i=i+1)
            for(j=0;j<256;j=j+1) begin
                ppoen=j[0]; check({7{i[7:0]}},j);
            end
        for(i=0;i<56;i=i+1) check(56'b1<<i,8'hff);
        for(i=0;i<2048;i=i+1) check({$urandom,$urandom},$urandom);
        check(56'hffffffffffffff,255);
        held=ppr;
        ldppr=0; nsbus=0; mier=0; ppoen=0; tick();
        if(ppr!==held || bbus_oe!==0) $fatal(1,"PPR hold");
        ldppr=1; fp_clk_l_rise=0; ppoen=1; tick();
        if(ppr!==held || bbus_oe!==1) $fatal(1,"BBUS gate");
        fp_clk_l_rise=1; check(0,0);
        $display("PASS FPA09-13 seven multiplier lanes, product carries, PPR and BBUS enable");
        $finish;
    end
endmodule
