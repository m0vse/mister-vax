// Two single-beat DDR3 masters. Once a read is accepted, retain ownership
// through its response, even if the requesting device is reset or ejected.
module mister_ddram_mux(
    input clk,reset,
    input [28:0] a_address,b_address,
    input [63:0] a_din,b_din,
    input [7:0] a_be,b_be,
    input a_rd,a_we,b_rd,b_we,
    output a_busy,b_busy,a_ready,b_ready,
    input busy,dout_ready,
    output [28:0] address,output [63:0] din,output [7:0] be,
    output rd,we
);
    reg pending=0,held=0,owner_b=0;
    wire select_b=held ? owner_b : b_rd || b_we;
    wire selected_read=select_b ? b_rd : a_rd;
    wire selected_write=select_b ? b_we : a_we;
    assign address=select_b ? b_address : a_address;
    assign din=select_b ? b_din : a_din;
    assign be=select_b ? b_be : a_be;
    assign rd=!pending && selected_read;
    assign we=!pending && selected_write;
    assign a_busy=busy || pending || select_b;
    assign b_busy=busy || pending || !select_b;
    assign a_ready=dout_ready && (pending ? !owner_b : !select_b && rd && !busy);
    assign b_ready=dout_ready && (pending ? owner_b : select_b && rd && !busy);
    always @(posedge clk) begin
        if(reset) begin pending<=0;held<=0;owner_b<=0;end
        else if(pending) begin
            if(dout_ready) pending<=0;
        end else if(rd || we) begin
            if(busy) begin held<=1;owner_b<=select_b;end
            else begin
                held<=0;
                if(rd && !dout_ready) begin pending<=1;owner_b<=select_b;end
            end
        end
    end
endmodule
