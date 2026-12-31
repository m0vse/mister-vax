module deuna_ddr_tb;
    reg clk=0,reset=1,enabled=0;
    reg out_valid=0,out_last=0,in_ready=0;
    reg [7:0] out_data;
    wire link_up,out_ready,in_valid,in_last,net_req,net_wr,net_done;
    wire [7:0] in_data;
    wire [9:0] net_index;
    wire [63:0] net_data;
    reg [63:0] ram[0:1023];
    integer cycles=0,delay_count=0,reads=0;
    wire [63:0] cpu_sample={32'h750834ad,cycles};
    wire [63:0] io_sample={32'hde118004,cycles};
`ifdef KA42_GPX
    wire [2:0] g_page;
    wire [47:0] g_sample={13'h142,g_page,cycles};
`endif
    wire micro_commit=1, dispatching=cycles[0];
    wire busy=cycles%7<3,valid=delay_count==1;
    wire rd,wr,cpu_busy,cpu_valid;
    wire [28:0] addr;
    wire [7:0] be;
    wire [63:0] data;
    reg [63:0] read_data;
    reg [102:0] held;
    reg stalled=0,cpu_wait=0;
    wire cpu_rd=!cpu_wait, cpu_wr=0;
    wire [28:0] cpu_addr=29'h6001000;
    wire [7:0] cpu_be=255;
    wire [63:0] cpu_data=0;
    deuna_ddr arbiter(.*);
    deuna_mailbox #(.GAP(9),.TIMEOUT(12000)) bridge(.*);
    always @(posedge clk) begin
        cycles<=cycles+1;
        if(cycles>50000) $fatal(1,"timeout");
        if(!reset) begin
            if(stalled && held!=={rd,wr,addr,be,data}) $fatal(1,"changed stalled request");
            stalled<=(rd || wr) && busy;
            held<={rd,wr,addr,be,data};
            if(delay_count!=0) delay_count<=delay_count-1;
            if((rd || wr) && !busy) begin
                if(delay_count!=0 || be!==255 || rd==wr) $fatal(1,"bad request");
                if(addr==cpu_addr) begin
                    if(cpu_busy || wr || cpu_wait) $fatal(1,"CPU grant");
                    cpu_wait<=1; read_data<=64'h123456789abcdef0;
                end else begin
                    if(addr[28:10]!==19'h187ff || !cpu_busy) $fatal(1,"network address");
                    if(wr) ram[addr[9:0]]<=data;
                    else read_data<=ram[addr[9:0]];
                end
                if(rd) delay_count<=3;
            end
            if(cpu_valid) begin
                if(!cpu_wait || net_done || read_data!==64'h123456789abcdef0) $fatal(1,"response owner");
                cpu_wait<=0; reads<=reads+1;
            end
        end
    end
    task tick; begin #1 clk=1; #1 clk=0; #1; end endtask
    initial begin
        ram[2]=0; ram[3]=0;
        tick(); reset=0;
        while(ram[3]!=64'h4b413735304e0101) tick();
        if(ram[0]!==0 || ram[1]!==0 || link_up) $fatal(1,"mailbox startup");
        ram[4]=0;
        while(ram[4][31:0]!=1) tick();
        if(ram[6]!=={32'hde118004,ram[5][31:0]}) $fatal(1,"I/O snapshot");
        if(ram[5][63:32]!==32'h750834ad || ram[4][47:32]!==ram[5][15:0]-16'd1 ||
           ram[4][63:48]!==ram[5][16:1]) $fatal(1,"CPU snapshot %h %h",ram[4],ram[5]);
`ifdef KA42_GPX
        if (ram[769]!=={16'd1,13'h142,3'd1,ram[5][31:0]}) $fatal(1,"GPX snapshot");
        while(ram[4][31:0]!=8) tick();
        for(integer j=0;j<8;j++)
            if(ram[768+j][63:32]!=={16'(j==0 ? 8 : j),13'h142,j[2:0]})
                $fatal(1,"GPX page %0d",j);
`endif
        enabled=1; ram[2]=1;
        while(!link_up) tick();
        ram[1]=1519; while(ram[1]!=0) tick();
        ram[512]=64'h0706050403020100;
        for(integer j=1;j<9;j++) ram[512+j]=ram[512]+64'h0808080808080808*j;
        ram[1]=65;
        while(!in_valid) tick();
        // Outbound packet races an RX fetch. RX must survive arbitration.
        for(integer i=0;i<67;i++) begin
            out_valid=1; out_last=i==66; out_data=255-i;
            while(!out_ready) tick();
            tick(); out_valid=0;
            if(ram[0]!==0) $fatal(1,"early publication");
        end
        while(ram[0]==0) tick();
        if(ram[0]!==67 || ram[1]!==65) $fatal(1,"length");
        for(integer i=0;i<67;i++)
            if(ram[8+i/8][(i%8)*8+:8]!==8'(255-i)) $fatal(1,"payload %d",i);
        for(integer i=0;i<65;i++) begin
            while(!in_valid) tick();
            repeat(3) tick();
            if(in_data!==i[7:0] || in_last!==(i==64) || ram[1]!==65) $fatal(1,"input %d",i);
            in_ready=1; tick(); in_ready=0;
        end
        while(ram[1]!=0) tick();
        while(link_up) tick();
        if(reads<500) $fatal(1,"CPU starvation");
        $display("PASS DEUNA DDR mailbox, simultaneous traffic, delayed responses, link expiry");
        $finish;
    end
endmodule
