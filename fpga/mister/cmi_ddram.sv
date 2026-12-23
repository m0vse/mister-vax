// One outstanding CMI operation through MiSTer's 64-bit Avalon DDR3 port.
// Guest RAM occupies 0x30000000..0x30dfffff, within the core-owned region.
module vax750_cmi_ddram(
    input clk,power_reset,abort_request,reconfigure,
    input [23:0] ram_bytes,
    output reg initialized=0,
    input request,write_enable,
    input [21:0] word_address,
    input [31:0] write_data,
    input [3:0] byte_enable,
    output reg ready=0,
    output reg [31:0] read_data=0,
    output [1:0] response_status,
    input busy,
    output [7:0] burst_count,
    output reg [28:0] address=0,
    input [63:0] dout,
    input dout_ready,
    output reg [63:0] din=0,
    output reg [7:0] be=0,
    output reg rd=0,we=0
);
    localparam CLEAR=0,IDLE=1,COMMAND=2,READ=3,RELEASE=4;
    reg [2:0] state=CLEAR;
    reg [20:0] clear_address=0;
    reg upper=0,cancelled=0,reconfigure_pending=0;
    reg [23:0] configured_bytes=0;
    assign burst_count=8'd1;
    assign response_status=2'b11;
    always @(posedge clk) begin
        ready<=0;
        if(power_reset) begin
            // Power reset is issued only with the Avalon port reset or idle.
            initialized<=0;clear_address<=0;state<=CLEAR;rd<=0;we<=0;
            cancelled<=0;reconfigure_pending<=0;configured_bytes<=ram_bytes;
        end else begin
            if(reconfigure) begin reconfigure_pending<=1;initialized<=0;end
            if((abort_request || reconfigure || reconfigure_pending) && state!=IDLE && state!=CLEAR) cancelled<=1;
            case(state)
                CLEAR: if(reconfigure_pending && (!we || !busy)) begin
                    we<=0;rd<=0;clear_address<=0;configured_bytes<=ram_bytes;reconfigure_pending<=0;
                end else begin
                    address<=29'h6000000+clear_address;
                    din<=0;be<=8'hff;we<=1;rd<=0;
                    if(we && !busy) begin
                        if({clear_address,3'b000}+24'd8>=configured_bytes) begin
                            we<=0;initialized<=1;state<=IDLE;
                        end else begin
                            clear_address<=clear_address+1'b1;
                            address<=address+1'b1;
                        end
                    end
                end
                IDLE: if(reconfigure_pending) begin
                    clear_address<=0;configured_bytes<=ram_bytes;reconfigure_pending<=0;state<=CLEAR;
                end else if(request && !abort_request && !reconfigure) begin
                    address<=29'h6000000+{8'b0,word_address[21:1]};
                    upper<=word_address[0];din<={write_data,write_data};
                    be<=word_address[0] ? {byte_enable,4'b0} : {4'b0,byte_enable};
                    rd<=!write_enable;we<=write_enable;cancelled<=0;state<=COMMAND;
                end
                COMMAND: if(!busy) begin
                    rd<=0;we<=0;
                    if(we) begin
                        ready<=!cancelled && !abort_request && !reconfigure && !reconfigure_pending;state<=RELEASE;
                    end else if(dout_ready) begin
                        read_data<=upper ? dout[63:32] : dout[31:0];
                        ready<=!cancelled && !abort_request && !reconfigure && !reconfigure_pending;state<=RELEASE;
                    end else state<=READ;
                end
                READ: if(dout_ready) begin
                    // Drain a cancelled read before accepting another request.
                    read_data<=upper ? dout[63:32] : dout[31:0];
                    ready<=!cancelled && !abort_request && !reconfigure && !reconfigure_pending;state<=RELEASE;
                end
                RELEASE: if(!request) begin
                    if(reconfigure_pending) begin
                        clear_address<=0;configured_bytes<=ram_bytes;reconfigure_pending<=0;state<=CLEAR;
                    end else state<=IDLE;
                end
                default: begin rd<=0;we<=0;state<=IDLE;end
            endcase
            if(reconfigure || reconfigure_pending) initialized<=0;
        end
    end
endmodule
