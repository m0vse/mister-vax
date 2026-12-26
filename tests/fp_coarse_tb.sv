module fp_coarse_tb;
    reg [63:0] csbus;
    reg [7:0] gap;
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
        $finish;
    end
endmodule
