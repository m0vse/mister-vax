// DEC EK-0TU58-UG-003 ch.3. One read-only TU58 transport, unit 0.
// Media is a 256 KiB byte window. Hold data until request && ready.
// BREAK or removal cancels the request. Never change CPU reset on media changes.
module ka750_transport(
    input wire clk, reset, start_break,
    input wire [7:0] tx_data,
    input wire tx_valid,
    output wire tx_ready,
    output reg [7:0] rx_data,
    output wire rx_valid,
    input wire rx_ready,
    input wire mounted,
    output wire request,
    output wire [17:0] address,
    input wire ready,
    input wire [7:0] data,
    output wire active
);
    localparam [3:0] FIRST=0, IDLE=1, ACK=2, UNIT=3, COMMAND=4,
        EXECUTE=5, RAW=6, FLAG=7, LENGTH=8, PAYLOAD=9, LOW=10,
        HIGH=11, END_PACKET=12, RESYNC=13;
    reg [3:0] state;
    reg [7:0] opcode, unit_no, status, checksum_low;
    reg [15:0] block_no, remaining, transferred, checksum;
    reg [18:0] cursor;
    reg [7:0] index, length;
    reg buffered;
    reg [7:0] held;
    reg special, modified, paused, ending;
    wire [18:0] start_address = special ? {1'b0,block_no[10:0],7'b0} :
                                         {1'b0,block_no[8:0],9'b0};
    wire bad_block = special ? |block_no[15:11] : |block_no[15:9];
    wire streaming = state==PAYLOAD || state==RAW;
    wire responding = state==FLAG || state==LENGTH || state==PAYLOAD ||
                      state==LOW || state==HIGH || state==END_PACKET;
    wire released = !reset && !start_break;
    assign active = released && (state==RAW || (responding && !ending));
    assign address = cursor[17:0];
    assign request = released && streaming && mounted && !cursor[18] && !buffered;
    assign rx_valid = released && !paused && (state==ACK || state==RESYNC ||
                      (streaming ? (mounted && (buffered || (request && ready))) : responding));
    assign tx_ready = !reset && (start_break || state==FIRST || state==IDLE ||
                      state==UNIT || state==COMMAND || responding || state==RESYNC);
    wire input_byte = tx_valid && tx_ready;
    wire output_byte = rx_valid && rx_ready;
    wire resume_byte = input_byte && (tx_data==8'h10 || tx_data==8'h11);

    // Complete each media request once even if XOFF arrives or
    // the UART is full. Keep at most one prefetched byte.
    always @(posedge clk) begin
        if (!released || !mounted || !streaming || output_byte) buffered <= 0;
        else if (request && ready) begin
            held <= data;
            buffered <= 1;
        end
    end

    // Add each octet at its little-endian weight. The odd final byte
    // contributes only to the low half. Carry wraps around, never saturates.
    function [15:0] add_byte(input [15:0] sum, input [7:0] octet, input upper);
        reg [16:0] result;
        begin
            result = {1'b0,sum} + (upper ? {1'b0,octet,8'b0} : {9'b0,octet});
            add_byte = result[15:0] + {15'b0,result[16]};
        end
    endfunction
    always @* begin
        rx_data = 0;
        case (state)
            ACK: rx_data = 8'h10;
            RESYNC: rx_data = 4;
            RAW, PAYLOAD: rx_data = buffered ? held : data;
            FLAG: rx_data = 1;
            LENGTH: rx_data = length;
            LOW: rx_data = checksum[7:0];
            HIGH: rx_data = checksum[15:8];
            END_PACKET: case (index)
                0: rx_data = 2;
                1: rx_data = 10;
                2: rx_data = 8'h40;
                3: rx_data = status;
                4: rx_data = unit_no;
                8: rx_data = transferred[7:0];
                9: rx_data = transferred[15:8];
                11: rx_data = status==0 ? 0 : 8'h80;
                default: rx_data = 0;
            endcase
            default: rx_data = 0;
        endcase
    end

    task finish_command(input [7:0] code);
        begin
            status <= code;
            state <= END_PACKET;
            index <= 0;
            checksum <= 0;
            ending <= 1;
        end
    endtask
    always @(posedge clk) begin
        if (!released) begin
            state <= FIRST;
            paused <= 0;
            modified <= 0;
            ending <= 0;
            cursor <= 0;
        end else if (active && !mounted) begin
            // A raw or partly emitted packet cannot be completed safely.
            state <= RESYNC;
            paused <= 0;
        end else begin
            if (resume_byte && (responding || state==RESYNC)) paused <= 0;
            if (responding && input_byte && tx_data==8'h13) paused <= 1;
            if (modified && output_byte && (responding || state==RESYNC)) paused <= 1;
            case (state)
                FIRST, IDLE: if (input_byte) begin
                    case (tx_data)
                        0: ;
                        4: state <= state==FIRST ? IDLE : ACK;
                        8: state <= UNIT;
                        2: begin
                            state <= COMMAND;
                            checksum <= 2;
                            index <= 1;
                            transferred <= 0;
                            ending <= 0;
                        end
                        8'h10,8'h11: ;
                        default: state <= RESYNC;
                    endcase
                end
                ACK: if (output_byte) state <= IDLE;
                UNIT: if (input_byte) begin
                    cursor <= 0;
                    state <= mounted && tx_data==0 ? RAW : RESYNC;
                end
                RAW: if (output_byte) begin
                    cursor <= cursor+1'b1;
                    if (cursor==511) state <= IDLE;
                end
                COMMAND: if (input_byte) begin
                    index <= index+1'b1;
                    if (index<12) checksum <= add_byte(checksum,tx_data,index[0]);
                    case (index)
                        1: if (tx_data!=10) state <= RESYNC;
                        2: opcode <= tx_data;
                        3: special <= tx_data[7];
                        4: unit_no <= tx_data;
                        5: modified <= tx_data[3];
                        8: remaining[7:0] <= tx_data;
                        9: remaining[15:8] <= tx_data;
                        10: block_no[7:0] <= tx_data;
                        11: block_no[15:8] <= tx_data;
                        12: checksum_low <= tx_data;
                        13: state <= {tx_data,checksum_low}==checksum ? EXECUTE : RESYNC;
                        default: ;
                    endcase
                end
                EXECUTE: begin
                    cursor <= start_address;
                    if (opcode==0 || opcode==1 || opcode==8 || opcode==9) finish_command(0);
                    else if (unit_no!=0) finish_command(8'hf8);
                    else if (!mounted) finish_command(8'hf7);
                    else if (bad_block) finish_command(8'hc9);
                    else case (opcode)
                        2: if (remaining==0) finish_command(0);
                           else state <= FLAG;
                        3: finish_command(8'hf5);
                        5: finish_command(0);
                        default: finish_command(8'hd0);
                    endcase
                end
                FLAG: if (output_byte) begin
                    length <= remaining>=128 ? 8'd128 : remaining[7:0];
                    state <= LENGTH;
                end
                LENGTH: if (output_byte) begin
                    checksum <= {length,8'h01};
                    index <= 0;
                    state <= PAYLOAD;
                end
                PAYLOAD: if (output_byte) begin
                    checksum <= add_byte(checksum,rx_data,index[0]);
                    index <= index+1'b1;
                    cursor <= cursor+1'b1;
                    remaining <= remaining-1'b1;
                    transferred <= transferred+1'b1;
                    if (index+1'b1==length) state <= LOW;
                end
                END_PACKET: if (output_byte) begin
                    checksum <= add_byte(checksum,rx_data,index[0]);
                    index <= index+1'b1;
                    if (index==11) state <= LOW;
                end
                LOW: if (output_byte) state <= HIGH;
                HIGH: if (output_byte) begin
                    if (ending) begin
                        state <= IDLE;
                        paused <= 0;
                    end else if (remaining==0) finish_command(0);
                    else if (cursor[18]) finish_command(8'hfe);
                    else state <= FLAG;
                end
                default: state <= RESYNC;
            endcase
        end
    end
endmodule
