module fp_coarse_tb;
    reg [63:0] csbus;
    reg [7:0] gap;
    reg normalize=0;
    wire [3:0] count;
    wire [63:0] aligned;
    wire sticky;
    ka750_fp_coarse dut(.*);
    task automatic check(input [63:0] bits);
        reg [127:0] reference;
        begin
            csbus=bits;
            reference={bits,64'b0} >> (gap>=64 ? 64 : gap);
            #1;
            if(aligned!==reference[127:64] || sticky!== (|reference[63:0]))
                $fatal(1,"align %h gap %d result %h sticky %b",bits,gap,aligned,sticky);
        end
    endtask
    integer i,j;
    initial begin
        for(i=0;i<256;i=i+1) begin
            gap=i[7:0];
            check(0); check('1); check({$urandom,$urandom});
            for(j=0;j<64;j=j+1) check(64'b1<<j);
        end
        $display("PASS FPA03 right alignment and discarded bits across 256 exponent gaps");
        normalize=1;
        for(i=0;i<256;i=i+1) begin
            for(j=0;j<=56;j=j+1) begin
                gap=$urandom;
                csbus={i[7:0],56'b0} | (j==56 ? 64'd0 : 64'd1<<j);
                #1;
                begin
                    integer expected;
                    expected=0;
                    while(expected<8 && !csbus[63-expected]) expected=expected+1;
                    if(count!==expected[3:0] || sticky!==0 || aligned!==(csbus<<expected))
                        $fatal(1,"normalize %h count %d result %h",csbus,count,aligned);
                end
            end
        end
        $display("PASS FPA14 normalization for all high bytes and 56 lower bit positions");
        $finish;
    end
endmodule
