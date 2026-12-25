// Check visible pixels after the synchronous artwork and palette reads.
module panel_tb;
    reg clk=0, reset=1, mounted=0, active=0, running=0, fault=0;
    reg cpu_reset=0, boot=0, secure=0;
    reg [1:0] device=0;
    reg [9:0] x=0;
    reg [8:0] y=0;
    wire [23:0] color;
    front_panel panel(.*);
    task tick;
        begin #1; clk=1; #1; clk=0; end
    endtask
    task sample(input integer px,py,input [23:0] expected);
        begin
            x=px; y=py; tick(); tick();
            if(color!==expected) $fatal(1,"panel (%0d,%0d) got %h expected %h",px,py,color,expected);
        end
    endtask
    integer i;
    initial begin
        tick(); reset=0;
        sample(180,22,24'h10110f);
        sample(162,23,24'h481d19);
        sample(304,29,24'h35d884);
        sample(343,29,24'h19392a);
        sample(381,29,24'h481d19);
        mounted=1; active=1; running=1; fault=1;
        sample(180,22,24'hd5cea2);
        active=0; running=0;
        sample(162,23,24'hff3526);
        sample(343,29,24'h35d884);
        sample(381,29,24'hff3526);
        for(i=0;i<4;i=i+1) begin
            device=i;
            sample(457,9+i*10,24'hfffde1);
            sample(457,9+((i+1)%4)*10,24'h727566);
        end
        sample(545,36,24'hfffde1);
        sample(603,20,24'hfffde1);
        boot=1; secure=1;
        sample(545,20,24'hfffde1);
        sample(595,27,24'hfffde1);
        mounted=0; cpu_reset=1;
        sample(180,22,24'h10110f);
        sample(162,23,24'h481d19);
        sample(343,29,24'h19392a);
        sample(420,29,24'hfffbd2);
        $display("PASS front panel cartridge, activity, lamps and all selector positions");
        $finish;
    end
endmodule
