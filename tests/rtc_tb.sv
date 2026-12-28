// Each vvp invocation models a new FPGA configuration. Exercise the
// original IPR instructions rather than peeking at the TOY scratchpad.
module rtc_tb;
    reg clk=0, reset=1, external_enable=0;
    reg [13:0] external_address=0;
    reg [64:0] rtc=0;
    wire seed, memory_request, unsupported, parity_error;
    wire [13:0] address;
    wire [31:0] base, memory_address;
    reg [31:0] ram[0:7];
    rtc_seed converter(.clk(clk),.rtc(rtc),.base(base),.valid(seed));
    ka750_engine #(.IMAGE("build/init.hex"),.CLOCKS_PER_US(1)) cpu(
        .clk(clk),.reset(reset),.advance(1'b1),.external_enable(external_enable),
        .external_address(external_address),.fp_absent(1'b0),.toy_seed(seed),.toy_base(base),
        .boot_device(2'b11),.panel_action(2'b11),.panel_locked(1'b0),.panel_halt(1'b0),
        .aclo(1'b0),.rx_valid(1'b0),.rx_data(8'b0),.br_level(2'd1), .br5_vector(10'b0),
        .memscr(32'b0),.tu58_data(32'b0),.caer(4'b0),
        .memory_request(memory_request),.memory_ready(memory_request),
        .memory_nxm(1'b0),.memory_fault(1'b0),.memory_address(memory_address),
        .memory_read_data(ram[memory_address[4:2]]),
        .unsupported(unsupported),.parity_error(parity_error),.address(address));
    integer pulses=0;
    always @(posedge clk) if(seed) pulses<=pulses+1;
    task tick;
        begin #1; clk=1; #1; clk=0; #1; end
    endtask
    task sample(input [63:0] value);
        begin
            rtc[63:0]=value; repeat(3) tick();
            rtc[64]=~rtc[64]; repeat(210) tick();
        end
    endtask
    task enter(input [13:0] entry);
        begin external_enable=1; external_address=entry; tick(); external_enable=0; #1; end
    endtask
    task read_time(input bit write_first,input [31:0] expected);
        integer n;
        begin
            reset=1; tick(); reset=0;
            ram[0]='h44440000;
            ram[1]=write_first ? 'hdb1b52da : 'h00531bdb;
            ram[2]=write_first ? 'h0000531b : 0;
            ram[3]=0;
            cpu.scratch[26]=expected; cpu.scratch[27]=~expected;
            enter('h81e); tick(); enter('h817);
            for(n=0;n<1000 && address!=='h310;n=n+1) begin
                if(unsupported || parity_error || !cpu.present) $fatal(1,"uPC %h",address);
                tick();
            end
            if(n==1000 || cpu.scratch[27]!==expected)
                $fatal(1,"MFPR expected %h got %h uPC %h",expected,cpu.scratch[27],address);
            reset=1;
        end
    endtask
    reg [63:0] stamp=0;
    reg [31:0] expected;
    initial begin
        repeat(4) tick();
        sample(0);
        sample(64'h4001_250229_120000); // non-leap February
        sample(64'h4001_240431_120000);
        sample(64'h4001_241200_120000);
        sample(64'h4001_241301_120000);
        sample(64'h4001_241201_240000);
        sample(64'h4001_241201_126000);
        sample(64'h4001_241201_120060);
        sample(64'h4001_241201_12001a);
        if(pulses!=0) $fatal(1,"invalid packet accepted");
        if($test$plusargs("unset")) begin
            read_time(0,0);
            read_time(1,32'h12345678);
            sample(64'h4001_240101_000000);
            read_time(0,32'h12345678);
        end else begin
            if(!$value$plusargs("stamp=%h",stamp) || !$value$plusargs("expect=%h",expected))
                $fatal(1,"missing RTC vector");
            sample(stamp);
            if(pulses!=1 || base!==expected) $fatal(1,"base %h expected %h",base,expected);
            read_time(0,expected);
            repeat(10000) tick(); // oscillator runs while CPU reset held
            sample(64'h4001_270101_000000);
            read_time(0,expected+1);
            read_time(1,32'h2134abcd);
            sample(64'h4001_270102_000000);
            read_time(0,32'h2134abcd);
            if(pulses!=1) $fatal(1,"host resampled");
        end
        $display("PASS RTC %h, reset, guest write and MFPR",stamp);
        $finish;
    end
endmodule
