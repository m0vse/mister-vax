// ECKAB1.MAR lines 1490-1513, plus distinct M and D to check Q.
module alk_tb;
    reg clk=0,reset=1;
    reg [79:0] word=0;
    wire [31:0] wbus,d,q;
    wire driven;
    ka750_flow dut(.clk(clk),.reset(reset),.execute(1'b1),.word(word),
        .fpa_present(1'b0),.pc_after_stream(0),.mbus(32'h11223380),.rbus(32'h12345678),
        .console_data(0),.memscr(0),.status_data(0),.tu58_data(0),
        .but_code(6'b0),.wbus(wbus),.d(d),.q(q),.driven(driven));
    task tick;
        begin #1;clk=1;#1;clk=0;#1;end
    endtask
    integer i,j;
    reg [31:0] patterns[0:5];
    reg [31:0] previous_d;
    initial begin
        tick();reset=0;
        for(i=0;i<6;i=i+1) begin
            word=80'h78002aaaaaaa84701802;tick();
            word=80'h0800004703d404701803;
            word[57:56]=i%3;
            word[52]=i>=3;
            word[41:40]=0;
            #1;
            if(!driven || wbus!==32'haaaaaaaa) $fatal(1,"WX_R %d",i);
            tick();
            if(d!==(i>=3 ? 32'haaaaaaaa : 0)) $fatal(1,"D %d",i);
            if(q!==(i%3==0 ? 32'h11223380 : i%3==1 ? 32'hffffff80 :
                    i==2 ? 0 : 32'haaaaaaaa)) $fatal(1,"Q %d %h",i,q);
        end
        patterns[0]='haaaaaaaa;patterns[1]='h55555555;
        patterns[2]='h33333333;patterns[3]='h0f0f0f0f;
        patterns[4]='h00ff00ff;patterns[5]='h0000ffff;
        for(i=0;i<6;i=i+1) begin
            for(j=0;j<3;j=j+1) begin
                word[77:76]=3;word[62:31]=~patterns[i];tick();
                word=80'h080003c703d404701803;tick();
                if(q!==patterns[i]) $fatal(1,"Q from LONLIT");
                previous_d=d;
                word[57:48]=j==0 ? 10'h2c7 : j==1 ? 10'h2d7 : 10'h0d7;
                #1;
                if(!driven || wbus!==patterns[i]) $fatal(1,"old Q");
                tick();
                if(q!==(j==2 ? 32'h11223380 : previous_d) ||
                   d!==(j==0 ? previous_d : patterns[i])) $fatal(1,"Q/D exchange");
            end
            word[77:76]=3;word[62:31]=~patterns[i];tick();
            word=80'h0800025703d404701803;tick();
            word[57:48]=10'h247;tick();
            word[57:48]=10'h2c7;#1;
            if(wbus!==patterns[i]) $fatal(1,"LONLIT to D to Q");
        end
        $display("PASS ECKAB 009, 00C and 00D ALPCTL R, D and Q paths");
    end
endmodule
