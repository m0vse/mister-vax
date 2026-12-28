`timescale 1ns/1ps
module cvax_store_tb;
    reg clk = 0;
    reg [10:0] address;
    wire [40:0] mib;
    reg [40:0] expected [0:2047];
    reg [327:0] rows [0:199];
    reg [1023:0] header;
    reg [40:0] word;
    integer i, j, file, addr, row, col, bitnum;
    cvax_store dut(clk, address, mib);

    initial begin
        for (i = 0; i < 2048; i = i + 1)
            expected[i] = 0;
        file = $fopen("build/cvax/cvax2.u41", "r");
        if (!file || !$fgets(header, file)) $fatal(1, "Missing U41");
        for (i = 0; i < 1590; i = i + 1) begin
            if ($fscanf(file, "[%h]:%h\n", addr, word) != 2)
                $fatal(1, "Bad U41 record %d", i);
            expected[addr] = word;
        end
        $fclose(file);
        $readmemb("build/cvax/cvax2.rows", rows);
        for (i = 0; i < 2048; i = i + 1) begin
            address = i[10:0];
            #5 clk = 1;
            #5 clk = 0;
            if (mib !== expected[i]) $fatal(1, "U41 mismatch at %h", address);
            if (i < 'h620 || i >= 'h7e0) begin
                row = (i >> 4) * 2 + (i & 1);
                if (i >= 'h7e0) row = row - 56;
                col = (i >> 1) & 7;
                for (j = 0; j < 41; j = j + 1) begin
                    // Invert CALLOC4 bit order, leftmost bit line first.
                    if (j < 2 || j >= 19) bitnum = j;
                    else if (j < 13) bitnum = j + 6;
                    else if (j <= 16) bitnum = 19 - j;
                    else if (j == 17) bitnum = 7;
                    else bitnum = 2;
                    if (mib[j] !== rows[row][327 - bitnum*8 - col])
                        $fatal(1, "Bit line mismatch at %h bit %d", address, j);
                end
            end
        end
        $display("PASS CVAX ROM, 2048 addresses and 65600 bit cells");
        $finish;
    end
endmodule
