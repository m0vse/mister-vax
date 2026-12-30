// Simulation backing store. Eight planes, each 1024 by 2048 bits.
module ka42_gpx_vram(
    input wire clk, write,
    input wire [16:0] address, source,
    input wire [127:0] data,
    output wire [127:0] value, source_value,
    input wire scroll,
    input wire [10:0] origin, left, right,
    input wire [11:0] top, bottom,
    input wire [13:0] distance,
    input wire [47:0] modes,
    input wire [127:0] fill,
    input wire [16:0] sample_address,
    output wire [127:0] sample_pixels
);
    reg [127:0] words[0:131071];
    assign source_value=words[source];
    assign sample_pixels=words[sample_address];
    assign value=words[address];
    // Simulation-only frame operation. Walk in the opposite direction
    // to the move so overlapping source and destination are safe.
    integer p,i,j,x,y,sx,sy,dx,dy,l,r,t,b,base;
    reg [5:0] mode;
    // Blocking writes give the software model an ordered in-place move.
    /* verilator lint_off BLKSEQ */
    always @(posedge clk) begin
        if (write) words[address]=data;
        if (scroll) begin
            l=int'(left); r=right[10] ? 1024 : int'(right); t=int'(top); b=int'(bottom);
            base=int'(origin);
            for (p=0;p<8;p=p+1) begin
                mode=modes[p*6+:6];
                dx=mode[4] ? int'(mode[3:0])+1 : 0-int'(mode[3:0]);
                dy=int'(distance[11:0]);
                if (!distance[12]) dy=-dy;
                if (mode[5] && (dx!=0 || dy!=0 || distance[13]))
                    for (j=t;j<b;j=j+1) begin
                        y=dy>0 ? b-1-j+t : j;
                        sy=y-dy;
                        for (i=l;i<r;i=i+1) begin
                            x=dx>0 ? r-1-i+l : i;
                            sx=x-dx;
                            words[((y+base)&2047)*64+(x>>4)][p*16+(x&15)]=
                                distance[13] || sx<l || sx>=r || sy<t || sy>=b ?
                                fill[p*16+(x&15)] :
                                words[((sy+base)&2047)*64+(sx>>4)][p*16+(sx&15)];
                        end
                    end
            end
        end
    end
    /* verilator lint_on BLKSEQ */
endmodule
