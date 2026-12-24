// MiSTer HPS UART, 25 MHz / 217 = 115207 baud. One start, 8 data, one stop.
module mister_remote_uart #(parameter integer DIV=217)(
    input wire clk, reset, rxd,
    output wire txd,
    input wire [7:0] tx_data,
    input wire tx_toggle,
    output wire tx_ready,
    output reg [7:0] rx_data=0,
    output reg rx_valid=0,
    input wire rx_ready,
    output reg error=0
);
    localparam WIDTH=$clog2(DIV);
    reg [WIDTH-1:0] tx_timer=0,rx_timer=0;
    reg [3:0] tx_bits=0,rx_bits=0;
    reg [9:0] frame='1;
    reg [7:0] sample=0;
    reg tx_seen=0;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED" *)
    reg [1:0] sync_rx=2'b11;
    always @(posedge clk) sync_rx<={sync_rx[0],rxd};

    assign txd=frame[0];
    assign tx_ready=tx_bits==0 && tx_seen==tx_toggle;
    always @(posedge clk) begin
        if(reset) begin
            tx_seen<=tx_toggle;
            frame<='1;
            tx_bits<=0;
            tx_timer<=0;
        end else if(tx_bits==0) begin
            if(tx_seen!=tx_toggle) begin
                tx_seen<=tx_toggle;
                frame<={1'b1,tx_data,1'b0};
                tx_bits<=10;
                tx_timer<=DIV-1;
            end
        end else if(tx_timer==0) begin
            frame<={1'b1,frame[9:1]};
            tx_timer<=DIV-1;
            tx_bits<=tx_bits-1'b1;
        end else tx_timer<=tx_timer-1'b1;
    end

    always @(posedge clk) begin
        if(reset) begin
            rx_bits<=0;
            rx_valid<=0;
            error<=0;
        end else begin
            if(rx_ready) rx_valid<=0;
            if(rx_bits==0) begin
                if(!sync_rx[1]) begin
                    rx_bits<=1;
                    rx_timer<=DIV/2-1;
                end
            end else if(rx_timer!=0) rx_timer<=rx_timer-1'b1;
            else begin
                rx_timer<=DIV-1;
                if(rx_bits==1 && sync_rx[1]) rx_bits<=0; // short start pulse
                else if(rx_bits==10) begin
                    rx_bits<=0;
                    if(!sync_rx[1] || (rx_valid && !rx_ready)) error<=1;
                    else begin
                        rx_data<=sample;
                        rx_valid<=1;
                    end
                end else begin
                    rx_bits<=rx_bits+1'b1;
                    if(rx_bits!=1) sample<={sync_rx[1],sample[7:1]};
                end
            end
        end
    end
endmodule
