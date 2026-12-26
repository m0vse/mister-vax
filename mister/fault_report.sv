// MiSTer host diagnostic, outside the VAX console. A single stopped
// microinstruction should not be confused with a normal I/O wait.
// Count continuously asserted faults only, with a full idle TX interval.
module fault_report #(parameter integer BIT_CLOCKS=174, WAIT_BITS=20) (
    input wire clk, reset, guest_tx, present, parity_error, unsupported,
    input wire [31:0] pc,
    input wire [7:0] ir,
    input wire [13:0] address,
    output wire serial_tx
);
    wire fault=!present || parity_error || unsupported;
    reg [WAIT_BITS-1:0] elapsed;
    reg [55:0] digits;
    reg [7:0] cause;
    reg [5:0] pos;
    reg active, reported;
    wire ready, report_tx;
    wire send=active && ready;
    wire [3:0] digit=digits[55:52];
    reg [7:0] ch;
    // CR LF KA750 U PC=12345678 IR=AB uPC=1234 CR LF
    always @* begin
        case(pos)
            0,36: ch=13;
            1,37: ch=10;
            2: ch="K";
            3: ch="A";
            4: ch="7";
            5: ch="5";
            6: ch="0";
            7,9,21,27: ch=" ";
            8: ch=cause;
            10,29: ch="P";
            11,30: ch="C";
            12,24,31: ch="=";
            22: ch="I";
            23: ch="R";
            28: ch="u";
            default: ch=(digit<10 ? 8'h30 : 8'h37)+{4'b0,digit};
        endcase
    end
    always @(posedge clk) begin
        if(reset || !fault || !guest_tx) begin
            elapsed<=0;
            pos<=0;
            active<=0;
            reported<=0;
        end else if(!reported) begin
            if(elapsed==0) begin
                digits<={pc,ir,2'b0,address};
                cause<=!present ? "M" : parity_error ? "P" : "U";
            end
            if(&elapsed) begin
                active<=1;
                reported<=1;
            end else elapsed<=elapsed+1'b1;
        end else if(send) begin
            if((pos>=13 && pos<=20) || pos==25 || pos==26 || (pos>=32 && pos<=35))
                digits<={digits[51:0],4'b0};
            if(pos==37) active<=0;
            else pos<=pos+1'b1;
        end
    end
    // Abort on recovery or a new guest start bit. No guest RX, TX,
    // interrupt or register state is shared with this serializer.
    ka750_console #(.BIT_CLOCKS(BIT_CLOCKS)) reporter(
        .clk(clk),.reset(reset || !fault || !guest_tx),.crar(2'b0),
        .read_enable(1'b0),.write_enable(send),.write_data({8'b0,ch,16'b0}),
        .read_data(),.rx_valid(1'b0),.rx_data(8'b0),.rx_take(),
        .tx(report_tx),.tx_ready(ready),.interrupt_req());
    assign serial_tx=guest_tx && (!reported || report_tx);
endmodule
