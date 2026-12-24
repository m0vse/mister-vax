// One outstanding CMI operation through MiSTer's 64-bit Avalon DDR3 port.
// Guest RAM occupies 0x30000000..0x31bfffff. A DDR word stores one
// VAX longword and its seven MS750 check bits.
module vax750_cmi_ddram(
    input clk,power_reset,abort_request,reconfigure,
    input [23:0] ram_bytes,
    output reg initialized=0,
    input request,write_enable,disable_ecc,
    input [21:0] word_address,
    input [31:0] write_data,
    input [3:0] byte_enable,
    output reg ready=0,
    output reg [31:0] read_data=0,
    output reg [6:0] read_checks=7'h3c,
    output reg [1:0] response_status=2'b11,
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
    reg [21:0] clear_address=0;
    reg merge_pending=0,cancelled=0,reconfigure_pending=0;
    reg [23:0] configured_bytes=0;
    reg [31:0] partial_data=0,partial_mask=0;
    wire [31:0] corrected_old;
    wire [31:0] old_data=disable_ecc ? dout[31:0] : corrected_old;
    wire [31:0] merged_word=(old_data & ~partial_mask) | (partial_data & partial_mask);
    wire merge_uncorrectable;
    wire [31:0] next_data=state==IDLE ? write_data : merged_word;
    wire [6:0] next_checks;
    wire request_live=!cancelled && !abort_request && !reconfigure && !reconfigure_pending;
    ka750_ms750_ecc old_word(.data(dout[31:0]),.stored_checks(dout[38:32]),
        .corrected_data(corrected_old),.double_error(merge_uncorrectable));
    ka750_ms750_ecc new_word(.data(next_data),.stored_checks(7'b0),.generated_checks(next_checks));
    assign burst_count=8'd1;
    task complete_read;
        begin
            read_data<=dout[31:0];read_checks<=dout[38:32];
            if(merge_pending && request_live && (!merge_uncorrectable || disable_ecc)) begin
                din<={25'b0,next_checks,merged_word};
                be<=8'h1f;we<=1;state<=COMMAND;merge_pending<=0;
            end else begin
                if(merge_pending && merge_uncorrectable) response_status<=2'b01;
                ready<=request_live;state<=RELEASE;
            end
        end
    endtask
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
                    din<=64'h0000003c00000000;be<=8'hff;we<=1;rd<=0;
                    if(we && !busy) begin
                        if({clear_address,2'b00}+24'd4>=configured_bytes) begin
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
                    address<=29'h6000000+{7'b0,word_address};
                    din<={25'b0,next_checks,write_data};be<=8'h1f;
                    partial_data<=write_data;
                    partial_mask<={{8{byte_enable[3]}},{8{byte_enable[2]}},
                                   {8{byte_enable[1]}},{8{byte_enable[0]}}};
                    merge_pending<=write_enable && !(&byte_enable);
                    rd<=!write_enable || !(&byte_enable);
                    we<=write_enable && (&byte_enable);
                    cancelled<=0;response_status<=2'b11;state<=COMMAND;
                end
                COMMAND: if(!busy) begin
                    rd<=0;we<=0;
                    if(we) begin
                        ready<=request_live;state<=RELEASE;
                    end else if(dout_ready) complete_read();
                    else state<=READ;
                end
                READ: if(dout_ready) begin
                    // Drain a cancelled read before accepting another request.
                    complete_read();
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
