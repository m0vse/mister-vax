module fault_report_tb;
    reg clk=0, reset=1, guest_tx=1, present=1, parity_error=0, unsupported=0;
    reg [31:0] pc;
    reg [7:0] ir;
    reg [13:0] address;
    wire serial_tx,valid,framing,overrun;
    wire [7:0] data;
    fault_report #(.BIT_CLOCKS(8),.WAIT_BITS(8)) dut(.*);
    ka750_receiver #(.BIT_CLOCKS(8)) receiver(.clk(clk),.reset(reset),
        .rx(serial_tx),.valid(valid),.take(valid),.data(data),.framing(framing),.overrun(overrun));
    always #1 clk=~clk;
    integer count=0;
    reg [303:0] expected;
    always @(posedge clk) if(!reset) begin
        if(framing || overrun) $fatal(1,"UART error");
        if(valid) begin
            if(count>=38 || data!==expected[8*(37-count)+:8])
                $fatal(1,"report byte %d got %h",count,data);
            count<=count+1;
        end
    end
    task automatic check(input [2:0] reason, input [7:0] letter);
        begin
            @(negedge clk);
            expected={8'd13,8'd10,"KA750 ",letter," PC=89ABCDEF IR=F0 uPC=0299",8'd13,8'd10};
            count=0;
            pc='h89abcdef; ir='hf0; address='h299;
            {present,parity_error,unsupported}=reason;
            repeat(2) @(negedge clk);
            pc=0;ir=0;address=0;
            repeat(7500) @(negedge clk);
            if(count!=38) $fatal(1,"expected one fault report");
            present=1; parity_error=0; unsupported=0;
            repeat(4) @(negedge clk);
        end
    endtask
    initial begin
        repeat(4) @(negedge clk);
        reset=0;
        unsupported=1;
        repeat(250) @(negedge clk);
        unsupported=0;
        repeat(400) @(negedge clk);
        if(count!=0 || serial_tx!==1) $fatal(1,"transient reported");
        check(3'b111,"P");
        check(3'b011,"M");
        check(3'b101,"U");
        reset=1;
        repeat(5) @(negedge clk);
        repeat(10) begin
            guest_tx=~guest_tx;
            @(negedge clk);
            if(serial_tx!==guest_tx) $fatal(1,"guest blocked");
        end
        $display("PASS persistent MiSTer serial faults, first snapshot, priority and rearming");
        $finish;
    end
endmodule
