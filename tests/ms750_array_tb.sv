// Full MS750 to DDR path, including byte merge and controller feedback.
module ms750_array_tb;
    reg clk=0,reset=1,cpu_reset=0,writing=0,request=0;
    reg [31:0] address=0,write_data=0;
    reg [3:0] lanes=15;
    wire [24:0] installed_bytes=25'he00000;
    wire array_read,array_write,array_merge,rds_status,corrected_status;
    wire [23:0] array_address;
    wire [31:0] array_data,checked_data,read_data;
    wire [6:0] array_checks;
    wire fault,ready,DDRAM_RD,DDRAM_WE;
    wire [28:0] DDRAM_ADDR;
    wire [63:0] DDRAM_DIN;
    wire [7:0] DDRAM_BE;
    reg [63:0] DDRAM_DOUT;
    reg DDRAM_DOUT_READY=0;
    reg [63:0] bank[0:1];
    ka750_ms750 controller(.io_init(1'b0),.ram_write_done(array_write),
        .request(1'b0),.read_data(),.selected(),.*);
    ka750_ddram #(.WITH_ECC(1)) dut(.base_page(8'h30),.DDRAM_CLK(),
        .DDRAM_BURSTCNT(),.DDRAM_BUSY(1'b0),.*);
    always @(posedge clk) begin
        DDRAM_DOUT_READY<=DDRAM_RD;
        if(DDRAM_RD || DDRAM_WE) begin
            if(DDRAM_ADDR!=={7'h18,address[2],address[23:3]} || DDRAM_BE!==8'hff)
                $fatal(1,"mapping %h",DDRAM_ADDR);
            if(DDRAM_RD) DDRAM_DOUT<=bank[DDRAM_ADDR[21]];
            else bank[DDRAM_ADDR[21]]<=DDRAM_DIN;
        end
    end
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    task transfer(input [31:0] addr,input [3:0] mask,input [31:0] value,input bad);
        begin
            request=1; writing=|mask; lanes=mask; address=addr; write_data=value; #1;
            for(integer i=0;i<9 && !ready;i++) tick();
            if(!ready || fault || rds_status!==bad || (!writing && read_data!==value))
                $fatal(1,"addr %h data %h RDS %b",addr,read_data,rds_status);
            tick();request=0;tick();
        end
    endtask
    initial begin
        tick(); reset=0;
        transfer(32'hdffff8,15,32'hdeadbeef,0);
        transfer(32'hdffffc,15,32'h55aa55aa,0);
        bank[0][31]=~bank[0][31];
        transfer(32'hdffff8,0,32'hdeadbeef,0);
        transfer(32'hdffff8,2,32'h00001200,0);
        transfer(32'hdffff8,0,32'hdead12ef,0);
        transfer(32'hdffffc,0,32'h55aa55aa,0);
        bank[1][1:0]=~bank[1][1:0];
        transfer(32'hdffffc,0,32'h55aa55a9,1);
        transfer(32'hdffffc,1,0,1);
        transfer(32'hdffffc,0,32'h55aa55a9,1);
        $display("PASS DDR ECC bank isolation, correction, byte merge and double-error write inhibit");
        $finish;
    end
endmodule
