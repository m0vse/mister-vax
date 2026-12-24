// UI750 TD §3.3.2: NPR direct-data-path transfers. The UNIBUS page map
// supplies PFN, valid and offset; the CMI supplies longword byte masks.
module ka750_ubi_dma(
    input clk,reset,start,
    input [17:0] ub_address,
    input [15:0] ub_data,
    input [1:0] ub_command,
    output map_request,
    output [8:0] map_index,
    input map_ready,
    input [18:0] map_data,
    output ram_request,ram_write,
    output [21:0] ram_word_address,
    output [31:0] ram_write_data,
    output [3:0] ram_byte_enable,
    input ram_ready,
    input [31:0] ram_read_data,
    input [1:0] ram_response_status,
    output reg done=0,timeout=0,
    output reg [15:0] received_data=0
);
    localparam IDLE=0,LOOKUP=1,TRANSFER=2;
    reg [1:0] state=IDLE;
    reg [17:0] byte_address=0;
    reg [23:0] physical_address=0;
    reg [15:0] payload=0;
    reg write_cycle=0,offset_known=0;
    reg [3:0] first_map_flags=0;
    reg [1:0] bytes_left=0;
    reg second_byte=0;
    wire [17:0] offset_address=byte_address+18'd1;
    wire cross_word=physical_address[1:0]==3;
    wire two_bytes=bytes_left==2 && !cross_word;
    wire [31:0] shifted_read=ram_read_data >> {physical_address[1:0],3'b0};

    assign map_request=state==LOOKUP;
    assign map_index=byte_address[17:9];
    assign ram_request=state==TRANSFER;
    assign ram_write=write_cycle;
    assign ram_word_address=physical_address[23:2];
    assign ram_byte_enable=(two_bytes ? 4'b0011 : 4'b0001)<<physical_address[1:0];
    assign ram_write_data={16'b0,payload}<<{physical_address[1:0],3'b0};

    always @(posedge clk) begin
        done<=0;
        if(reset) begin
            state<=IDLE;timeout<=0;received_data<=0;
        end else case(state)
            IDLE: if(start && !done) begin
                // DATOB selects the addressed byte of the UNIBUS data word.
                // DATO and DATI use even bus addresses.
                byte_address<={ub_address[17:1],ub_command==3 && ub_address[0]};
                payload<=ub_command==3 && ub_address[0] ? {8'b0,ub_data[15:8]} : ub_data;
                write_cycle<=ub_command[1];
                bytes_left<=ub_command==3 ? 2'd1 : 2'd2;
                second_byte<=0;offset_known<=0;timeout<=0;received_data<=0;
                state<=LOOKUP;
            end
            LOOKUP: if(map_ready) begin
                // Other paths use BDP state and buffering; this path handles DP 0.
                if(!map_data[18] || map_data[16:15]!=0 ||
                    (offset_known && map_data[18:15]!=first_map_flags)) begin
                    timeout<=1;done<=1;state<=IDLE;
                end else if(!offset_known && map_data[17]) begin
                    offset_known<=1;first_map_flags<=map_data[18:15];
                    byte_address<=offset_address;
                    if(byte_address[8:0]!=9'h1ff) begin
                        physical_address<={map_data[14:0],offset_address[8:0]};
                        state<=TRANSFER;
                    end
                end else begin
                    offset_known<=1;first_map_flags<=map_data[18:15];
                    physical_address<={map_data[14:0],byte_address[8:0]};
                    state<=TRANSFER;
                end
            end
            TRANSFER: if(ram_ready) begin
                if(ram_response_status!=2'b11) begin
                    timeout<=1;done<=1;state<=IDLE;
                end else begin
                    if(!write_cycle) begin
                        if(two_bytes) received_data<=shifted_read[15:0];
                        else if(second_byte) received_data[15:8]<=shifted_read[7:0];
                        else received_data[7:0]<=shifted_read[7:0];
                    end
                    if(two_bytes || bytes_left==1) begin
                        done<=1;state<=IDLE;
                    end else begin
                        bytes_left<=1;second_byte<=1;payload<={8'b0,payload[15:8]};
                        byte_address<=offset_address;
                        if(byte_address[8:0]==9'h1ff) state<=LOOKUP;
                        else physical_address<=physical_address+24'd1;
                    end
                end
            end
            default: state<=IDLE;
        endcase
    end
endmodule
