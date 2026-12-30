`timescale 1ns/1ps
module ka42_inputs_tb;
    bit clk,reset=1,valid,write,osd;
    bit [31:0] address,wdata;
    bit [24:0] mouse;
    bit serial_valid;
    wire serial_accept;
    always @(posedge clk) if (serial_accept) serial_valid<=0;
    bit [10:0] key;
    wire [31:0] rdata;
    wire ready,rx_accept,key_valid,tx;
    wire [7:0] key_data,tx_data;
    wire [1:0] line;
    ka42_keys keys(clk,reset,osd,key,tx && line==0,tx_data,key_valid,key_data,rx_accept);
    ka42a_io #(.KEYBOARD(1),.SERIAL_CONSOLE(1)) board(.memory_code(3'd3),
        .clk(clk),.reset(reset),.valid(valid),.write(write),.address(address),
        .wdata(wdata),.size(2'd1),.ready(ready),.rdata(rdata),.mouse(mouse),
        .serial_valid(serial_valid),.serial_data(8'h7a),.serial_accept(serial_accept),
        .rx_channel(2'd0),.rx_data(key_data),.rx_valid(key_valid),.rx_accept(rx_accept),
        .tx_valid(tx),.tx_channel(line),.tx_data(tx_data),.irq_ack(1'b0),
        .storage_present(1'b0),.rtc_load(1'b0),.nv_load(1'b0),.raster_active(1'b0),
        .frame_toggle(1'b0),.link_up(1'b0),.in_valid(1'b0),.out_ready(1'b0),.dma_ready(1'b0));
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    task put(input integer offset,value);
        begin
            address='h200a0000+offset; write=1; wdata=value; valid=1;
            #1; if(!ready) $fatal(1,"DZ register %h",address);
            tick(); valid=0; write=0;
        end
    endtask
    task check(input [15:0] expected);
        begin
            address='h200a0004; valid=1;
            #1; if(!ready || rdata[15:0]!==expected)
                $fatal(1,"DZ got %h expected %h",rdata,expected);
            tick(); valid=0;
        end
    endtask
    task event_key(input bit pressed,input [8:0] scan);
        begin key={~key[10],pressed,scan}; tick(); end
    endtask
    initial begin
        tick(); reset=0;
        put(0,'h20); put(4,'h1000); put(4,'h1001); put(8,2); tick();
        put(12,"T"); repeat(18) tick();
        check('h81a0); check('h8112); check('h8100); check('h8100); check(0);
        mouse={1'b1,8'hfc,8'd65,8'h21}; repeat(4) tick(); check(0);
        put(12,"P"); repeat(18) tick();
        check('h8194); check('h813f); check('h8104); check(0);
        put(12,"R"); repeat(18) tick();
        check('h8194); check('h8102); check('h8100);
        mouse={1'b0,8'd2,8'hff,8'h16};
        event_key(1,9'h26); event_key(0,9'h26);
        repeat(14) tick(); check('h80cb); check('h818b); check('h8101); check('h8102);
        mouse[24]=1; mouse[23:0]=0;
        repeat(8) tick(); check('h8180); check('h8100); check('h8100);
        put(12,"D"); repeat(18) tick(); mouse={1'b0,8'd0,8'd10,8'd0};
        repeat(8) tick(); check(0);
        put(8,1); tick(); put(12,'h8e); repeat(18) tick(); check('h80ba);
        event_key(1,'h12); event_key(1,'h1c); event_key(0,'h1c); event_key(0,'h12);
        repeat(8) tick(); check('h80ae); check('h80c2); check('h80c2); check('h80b3);
        osd=1; event_key(1,'h5a); event_key(0,'h5a); repeat(3) tick(); check(0);
        // Queue a UART character until line 3 is enabled. A simultaneous
        // key goes to line 0 without also consuming the UART byte.
        serial_valid=1; repeat(5) tick(); check(0);
        osd=0; event_key(1,'h5a); put(4,'h1003);
        repeat(5) tick(); check('h80bd); check('h837a); check(0);
        put(8,8); tick();
        address='h200a000c; wdata='h75; valid=1; write=1; #1;
        if (!tx || line!=3 || tx_data!='h75) $fatal(1,"UART TX");
        $display("PASS independent DZ line 3 terminal in workstation mode");
        $display("PASS DZ line 0 LK201 chords and line 1 VSXXX test, poll, motion and buttons");
        $finish;
    end
endmodule
