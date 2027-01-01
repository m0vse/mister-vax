// One request per machine step. Split unaligned CPU transfers across
// DDR beats, and retain read results until the machine clock advances.
module ka42_spx_memory (
    input wire clk,reset,commit,request,store,
    input wire [21:0] offset,
    input wire [1:0] size,
    input wire [31:0] data,
    input wire [63:0] copy_data,
    output wire [63:0] copy_result,
    output wire [31:0] result,
    output wire stall,
    input wire busy,valid,
    input wire [63:0] din,
    output wire rd,wr,
    output wire [18:0] addr,
    output wire [63:0] dout,
    output wire [7:0] be
);
    localparam IDLE=0, ISSUE=1, WAIT_DATA=2, DONE=3;
    reg [1:0] state;
    reg high,writing;
    reg [18:0] location;
    reg [15:0] lanes;
    reg [127:0] payload;
    reg [63:0] first,second;
    assign stall=request && state!=DONE;
    assign rd=state==ISSUE && !writing;
    assign wr=state==ISSUE && writing;
    assign addr=location;
    assign be=writing ? lanes[7:0] : 8'hff;
    assign dout=payload[63:0];
    assign copy_result=first;
    assign result=32'({second,first} >> {offset[2:0],3'b0});
    always @(posedge clk) begin
        if(reset) state<=IDLE;
        else case(state)
            IDLE: if(request) begin
                writing<=store;
                high<=0;
                location<=offset[21:3];
                lanes<=size==3 ? 16'hff : (size==2 ? 16'hf : size==1 ? 16'h3 : 16'h1)<<offset[2:0];
                payload<=size==3 ? {64'd0,copy_data} : {96'd0,data}<<{offset[2:0],3'b0};
                state<=ISSUE;
            end
            ISSUE,WAIT_DATA: if(state==WAIT_DATA ? valid : !busy) begin
                if(!writing && !valid) state<=WAIT_DATA;
                else begin
                    if(high) second<=din;
                    else first<=din;
                    if(|lanes[15:8]) begin
                        high<=1;
                        lanes<={8'd0,lanes[15:8]};
                        payload<={64'd0,payload[127:64]};
                        location<=location+1'b1;
                        state<=ISSUE;
                    end else state<=DONE;
                end
            end
            DONE: if(commit) state<=IDLE;
        endcase
    end
endmodule
