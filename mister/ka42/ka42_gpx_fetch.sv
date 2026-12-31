// Standalone GPX scanline reader. The caller supplies a 1 KiB aligned
// row address in DDR word units, and grants one complete burst at a time.
// Only start filling a bank once the pixel clock has stopped using it.
// The caller must synchronise start/done across the clock domains.
module ka42_gpx_fetch (
    input wire clk,reset,start,bank,
    input wire [28:7] line_base,
    output wire request,
    input wire grant,busy,valid,
    output wire rd,
    output wire [28:0] addr,
    output wire [7:0] burstcount,
    input wire [63:0] data,
    output reg done,burst_done,
    input wire pixel,display_bank,
    input wire [9:0] column,
    output wire [7:0] colour
);
    reg active,pending,target;
    initial begin burst_done=0; active=0; pending=0; done=0; end
    reg [28:7] base;
    reg [6:0] beat;
    reg [63:0] low;
    // Two lines, each containing 64 groups of 16 pixels in plane order.
    reg [127:0] lines[0:127];
    assign request=active;
    assign rd=active && grant && !pending;
    assign addr={base,beat[6:4],4'b0};
    assign burstcount=16;
    wire accepted=rd && !busy;
    always @(posedge clk) begin
        done<=0; burst_done<=0;
        if (reset) begin
            active<=0; pending<=0; beat<=0;
        end else if (!active) begin
            if (start) begin
                active<=1; target<=bank; base<=line_base; beat<=0;
            end
        end else begin
            if (accepted) pending<=1;
            if (valid && (pending || accepted)) begin
                if (!beat[0]) low<=data;
                else lines[{target,beat[6:1]}]<={data,low};
                beat<=beat+1'b1;
                if (&beat[3:0]) begin pending<=0; burst_done<=1; end
                if (&beat) begin done<=1; active<=0; end
            end
        end
    end
    reg [127:0] group_pixels;
    reg [3:0] offset;
    always @(posedge pixel) begin
        group_pixels<=lines[{display_bank,column[9:4]}];
        offset<=column[3:0];
    end
    genvar p;
    generate for (p=0;p<8;p=p+1) begin : planes
        assign colour[p]=group_pixels[16*p+int'(offset)];
    end endgenerate
endmodule
