// 128-bit groups of 16 planar pixels. Each miss fetches a two-beat
// burst. Keep the destination resident across consecutive pixel accesses.
module gpx_ddr_store(
    input wire clk,reset,commit,
    input wire use_dest,use_src,write,sample,
    input wire [16:0] dest,source,point,
    input wire [127:0] result,
    output reg [127:0] pixels,source_pixels,sample_pixels,
    output wire stall,
    output wire rd,wr,
    output wire [17:0] addr,
    output wire [63:0] dout,
    input wire busy,valid,
    input wire [63:0] din
);
    localparam IDLE=0,READ=1,LOW=2,HIGH=3,WRITE0=4,WRITE1=5;
    reg [2:0] state;
    reg [16:0] tag,stag,ptag,target;
    reg present,spresent,ppresent;
    reg [1:0] port;
    reg [63:0] first;
    wire miss=use_dest && (!present || tag!=dest);
    wire smiss=use_src && (!spresent || stag!=source);
    wire pmiss=sample && (!ppresent || ptag!=point);
    assign stall=state!=IDLE || miss || smiss || pmiss;
    assign rd=state==READ;
    assign wr=state==WRITE0 || state==WRITE1;
    assign addr={target,state==WRITE1};
    assign dout=state==WRITE1 ? pixels[127:64] : pixels[63:0];
    always @(posedge clk) begin
        if (reset) begin state<=IDLE; present<=0; spresent<=0; ppresent<=0; end
        else case (state)
            IDLE: if (miss || smiss || pmiss) begin
                target<=miss ? dest : smiss ? source : point;
                port<=miss ? 0 : smiss ? 1 : 2;
                state<=READ;
            end else if (commit && write) begin
                target<=dest; tag<=dest; present<=1; pixels<=result;
                if (stag==dest) spresent<=0;
                if (ptag==dest) ppresent<=0;
                state<=WRITE0;
            end
            READ: if (!busy) begin
                if (valid) begin first<=din; state<=HIGH; end
                else state<=LOW;
            end
            LOW: if (valid) begin first<=din; state<=HIGH; end
            HIGH: if (valid) begin
                case(port)
                    0: begin pixels<={din,first}; tag<=target; present<=1; end
                    1: begin source_pixels<={din,first}; stag<=target; spresent<=1; end
                    default: begin sample_pixels<={din,first}; ptag<=target; ppresent<=1; end
                endcase
                state<=IDLE;
            end
            WRITE0: if (!busy) state<=WRITE1;
            WRITE1: if (!busy) state<=IDLE;
            default: state<=IDLE;
        endcase
    end
endmodule
