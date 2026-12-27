// DEC Figure 3-18. Check all data and check-bit positions together.
module ms750_ecc_tb;
    reg [31:0] original;
    reg [38:0] fault;
    wire [6:0] stored, syndrome;
    wire single_error, double_error;
    wire [31:0] corrected;
    ka750_ms750_ecc encoder(.data(original),.checks(7'b0),.generated(stored));
    ka750_ms750_ecc decoder(.data(original ^ fault[31:0]),
        .checks(stored ^ fault[38:32]),.syndrome(syndrome),
        .single_error(single_error),.double_error(double_error),.corrected(corrected));
    initial begin
        original=0; fault=0; #1;
        if(stored!==7'h3c) $fatal(1,"zero check bits");
        original=32'hc391a567; #1;
        if(syndrome!==0 || single_error || double_error || corrected!==original)
            $fatal(1,"clean data");
        for(integer i=0;i<39;i++) begin
            fault=39'b1<<i; #1;
            if(single_error!==1 || double_error!==0 || corrected!==original)
                $fatal(1,"single bit %d syndrome %h",i,syndrome);
            for(integer j=i+1;j<39;j++) begin
                fault=(39'b1<<i)|(39'b1<<j); #1;
                if(single_error!==0 || double_error!==1 || corrected!==(original ^ fault[31:0]))
                    $fatal(1,"double bits %d %d syndrome %h",i,j,syndrome);
            end
        end
        $display("PASS MS750 single-bit correction (39) and double-bit detection (741)");
        $finish;
    end
endmodule
