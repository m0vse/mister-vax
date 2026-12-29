`timescale 1ns/1ps
module ka42_nar_tb;
    reg [2:0] index;
    wire [7:0] data, carry_data;
    ka42_nar station(index,data);
    ka42_nar #(.MAC(48'hfe00_ffff_1234)) carry_station(index,carry_data);
    integer i;
    reg [63:0] value, carry_value;
    initial begin
        for (i=0; i<8; i=i+1) begin
            index=i[2:0];
            #1;
            value={value[55:0],data};
            carry_value={carry_value[55:0],carry_data};
        end
        if (value !== 64'h0200000042014a01 || carry_value !== 64'hfe00ffff12340a38)
            $fatal(1,"station addresses %h %h",value,carry_value);
        $display("PASS KA42 station addresses and end-around checksum carry");
        $finish;
    end
endmodule
