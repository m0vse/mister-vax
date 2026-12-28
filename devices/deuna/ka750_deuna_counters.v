// EK-DEUNA-UG-001 4.4.8, figure 4-16 and table 4-21.
// No contention, deferrals or internal receive queue in internal loopback.
module ka750_deuna_counters #(parameter integer CLOCKS_PER_US=50)(
    input wire clk, clear, tx_ok, rx_ok, multicast, lost, carrier, collision_test, bad_crc,
    input wire [11:0] bytes,
    input wire [4:0] index,
    input wire [5:0] words,
    output reg [15:0] value
);
    reg [31:0] ticks;
    reg [15:0] seconds, discards, aborted, collisions, crc_errors;
    reg [31:0] tx, rx, tx_group, rx_group, tx_bytes, rx_bytes, tx_group_bytes, rx_group_bytes;
    function [31:0] inc(input [31:0] count, input [11:0] delta);
        reg [32:0] total;
        begin
            total={1'b0,count}+{21'd0,delta};
            inc=total[32] ? 32'hffffffff : total[31:0];
        end
    endfunction
    always @(posedge clk) begin
        if(clear) begin
            ticks<=0; seconds<=0; discards<=0; aborted<=0; collisions<=0; crc_errors<=0;
            tx<=0; rx<=0; tx_group<=0; rx_group<=0;
            tx_bytes<=0; rx_bytes<=0; tx_group_bytes<=0; rx_group_bytes<=0;
        end else begin
            if(ticks==CLOCKS_PER_US*1000000-1) begin
                ticks<=0;
                if(!(&seconds)) seconds<=seconds+1'b1;
            end else ticks<=ticks+1'b1;
            if(tx_ok) begin
                tx<=inc(tx,1); tx_bytes<=inc(tx_bytes,bytes);
                if(multicast) begin tx_group<=inc(tx_group,1); tx_group_bytes<=inc(tx_group_bytes,bytes); end
            end
            if(rx_ok) begin
                rx<=inc(rx,1); rx_bytes<=inc(rx_bytes,bytes);
                if(multicast) begin rx_group<=inc(rx_group,1); rx_group_bytes<=inc(rx_group_bytes,bytes); end
            end
            if(lost && !(&discards)) discards<=discards+1'b1;
            if(carrier && !(&aborted)) aborted<=aborted+1'b1;
            if(collision_test && !(&collisions)) collisions<=collisions+1'b1;
            if(bad_crc && !(&crc_errors)) crc_errors<=crc_errors+1'b1;
        end
    end
    always @* begin
        case(index)
            0: value={10'd0,words};
            1: value=seconds;
            2,3: value=rx[{index[0],4'd0}+:16];
            4,5: value=rx_group[{index[0],4'd0}+:16];
            6: value={15'd0,|crc_errors};
            7: value=crc_errors;
            8,9: value=rx_bytes[{index[0],4'd0}+:16];
            10,11: value=rx_group_bytes[{index[0],4'd0}+:16];
            13: value=discards;
            14,15: value=tx[{index[0],4'd0}+:16];
            16,17: value=tx_group[{index[0],4'd0}+:16];
            24,25: value=tx_bytes[{index[0],4'd0}+:16];
            26,27: value=tx_group_bytes[{index[0],4'd0}+:16];
            28: value={14'd0,|aborted,1'b0};
            29: value=aborted;
            30: value=collisions;
            default: value=0;
        endcase
    end
endmodule
