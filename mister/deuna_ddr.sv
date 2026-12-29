// The KA750 and mailbox issue one 64-bit transfer at a time. Lock a
// stalled request and steer its response even if the client has reset.
module deuna_ddr #(parameter [18:0] MAILBOX=19'h187ff)(
    input wire clk,reset,
    input wire cpu_rd,cpu_wr,
    input wire [28:0] cpu_addr,
    input wire [63:0] cpu_data,
    input wire [7:0] cpu_be,
    output wire cpu_busy,cpu_valid,
    input wire net_req,net_wr,
    input wire [9:0] net_index,
    input wire [63:0] net_data,
    output wire net_done,
    input wire busy,valid,
    output wire rd,wr,
    output wire [28:0] addr,
    output wire [63:0] data,
    output wire [7:0] be
);
    reg waiting,locked,owner,prefer_net;
    wire net=(waiting || locked) ? owner : net_req && (prefer_net || !(cpu_rd || cpu_wr));
    wire issue=!reset && !waiting;
    assign cpu_busy=busy || waiting || net;
    assign rd=issue && (net ? net_req && !net_wr : cpu_rd);
    assign wr=issue && (net ? net_req && net_wr : cpu_wr);
    assign addr=net ? {MAILBOX,net_index} : cpu_addr;
    assign data=net ? net_data : cpu_data;
    assign be=net ? 8'hff : cpu_be;
    wire response=valid && (waiting || (rd && !busy));
    assign cpu_valid=!net && response;
    assign net_done=net && (response || (wr && !busy));
    always @(posedge clk) begin
        if(reset) begin waiting<=0; locked<=0; owner<=0; prefer_net<=0; end
        else if(waiting) begin
            if(valid) waiting<=0;
        end else begin
            locked<=busy && (rd || wr);
            owner<=net;
            if((rd || wr) && !busy) begin
                prefer_net<=!net;
                waiting<=rd && !valid;
            end
        end
    end
endmodule
