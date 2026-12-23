// Avalon slave only: CPU/CMI/DDR adapter remain the production RTL.
module mister_ddram_model(
    input clk,reset,
    input [28:0] address,
    input [7:0] burst_count,be,
    input rd,we,
    input [63:0] din,
    output busy,
    output reg [63:0] dout=0,
    output reg dout_ready=0
);
    reg [63:0] memory[0:1867775]; // architectural 14 MB plus 256 KiB TU58
    reg [3:0] cycle=0;
    reg pending=0;
    reg [20:0] read_address;
    reg [3:0] latency=0;
    integer lane;
    assign busy=cycle==3 || cycle==4 || cycle==8;
    always @(posedge clk) begin
        cycle<=cycle+1'b1;dout_ready<=0;
        if(reset) pending<=0;
        else begin
            if((rd || we) && !busy) begin
                if(address<29'h6000000 || address>=29'h61c8000 || burst_count!=1 || (rd && we))
                    $fatal(1,"Illegal DDRAM transaction");
                if(we) for(lane=0;lane<8;lane=lane+1)
                    if(be[lane]) memory[address-29'h6000000][lane*8 +:8]<=din[lane*8 +:8];
                if(rd) begin
                    if(pending) $fatal(1,"Read reissued before response");
                    pending<=1;read_address<=address-29'h6000000;latency<=5;
                end
            end
            if(pending) begin
                if(latency==0) begin
                    dout<=memory[read_address];dout_ready<=1;pending<=0;
                end else latency<=latency-1'b1;
            end
        end
    end
endmodule
