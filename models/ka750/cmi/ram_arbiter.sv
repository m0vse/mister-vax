// Serialize MIC and UBI accesses to the single physical main-memory port.
// Retain ownership and request fields until the backend acknowledges them.
module ka750_ram_arbiter(
    input clk,reset,
    input cpu_request,cpu_write,
    input [21:0] cpu_address,
    input [31:0] cpu_data,
    input [3:0] cpu_be,
    output cpu_ready,
    input dma_request,dma_write,
    input [21:0] dma_address,
    input [31:0] dma_data,
    input [3:0] dma_be,
    output dma_ready,
    output ram_request,
    output reg ram_write=0,
    output reg [21:0] ram_address=0,
    output reg [31:0] ram_data=0,
    output reg [3:0] ram_be=0,
    input ram_ready
);
    localparam IDLE=0,ACTIVE=1,RELEASE=2;
    reg [1:0] state=IDLE;
    reg owner_dma=0,last_dma=1,cancelled=0;
    wire choose_dma=dma_request && (!cpu_request || !last_dma);
    wire owner_request=owner_dma ? dma_request : cpu_request;

    assign ram_request=state==ACTIVE;
    assign cpu_ready=ram_request && ram_ready && !owner_dma && !cancelled && cpu_request;
    assign dma_ready=ram_request && ram_ready && owner_dma && !cancelled && dma_request;

    always @(posedge clk) begin
        if(reset) begin
            state<=IDLE;owner_dma<=0;last_dma<=1;cancelled<=0;
        end else case(state)
            IDLE: if(cpu_request || dma_request) begin
                owner_dma<=choose_dma;cancelled<=0;
                ram_write<=choose_dma ? dma_write : cpu_write;
                ram_address<=choose_dma ? dma_address : cpu_address;
                ram_data<=choose_dma ? dma_data : cpu_data;
                ram_be<=choose_dma ? dma_be : cpu_be;
                state<=ACTIVE;
            end
            ACTIVE: begin
                if(!owner_request) cancelled<=1;
                if(ram_ready) begin
                    last_dma<=owner_dma;state<=RELEASE;
                end
            end
            RELEASE: state<=IDLE;
            default: state<=IDLE;
        endcase
    end
endmodule
