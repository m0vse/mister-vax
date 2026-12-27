// Check visible pixels after the synchronous artwork and palette reads.
module panel_tb;
    reg clk=0, reset=1, mounted=0, active=0, running=0, fault=0;
    reg [4:0] tape_id=1;
    reg cpu_reset=0;
    reg [2:0] key=0;
    reg [1:0] action=0;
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
        sample(160,25,24'h10110f);
        sample(141,31,24'h481d19);
        sample(330,33,24'h35d884);
        sample(364,33,24'h19392a);
        sample(397,33,24'h481d19);
        mounted=1; active=1; running=1; fault=1;
        sample(160,25,24'hd5cea2);
        sample(173,27,24'h28251b);
        tape_id=0;
        sample(173,27,24'hd5cea2);
        active=0; running=0;
        sample(141,31,24'hff3526);
        sample(364,33,24'h35d884);
        sample(397,33,24'hff3526);
        for(i=0;i<4;i=i+1) begin
            device=i;
            sample(459,22+i*10,24'hfffde1);
            sample(459,22+((i+1)%4)*10,24'haaad99);
        end
        sample(526,37,24'hfffde1);
        sample(599,25,24'hfffde1);
        action=1; key=1;
        sample(534,25,24'hfffde1);
        sample(591,29,24'hfffde1);
        action=2; key=2;
        sample(534,41,24'hfffde1);
        sample(591,37,24'hfffde1);
        sample(330,33,24'h19392a);
        action=3; key=3;
        sample(526,29,24'hfffde1);
        sample(607,37,24'hfffde1);
        key=4;
        sample(607,29,24'hfffde1);
        sample(607,37,24'h30332f);
        mounted=0; cpu_reset=1;
        sample(160,25,24'h10110f);
        sample(141,31,24'h481d19);
        sample(364,33,24'h19392a);
        sample(431,33,24'hfffbd2);
        $display("PASS front panel cartridge, activity, lamps and all selector positions");
        $finish;
    end
endmodule
