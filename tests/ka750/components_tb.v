`timescale 1ns/1ps
module components_tb;
    reg [3:0] a85 = 0, d85 = 0;
    reg os = 1, we85 = 1, od = 0, clk = 0;
    wire [3:0] q85;
    ram_85S68 stack(a85,d85,q85,os,we85,od,clk);
    reg [9:0] a = 0;
    reg [3:0] data = 0;
    reg ncs = 1, cs = 1, nwe = 1, noe = 0;
    reg [2:0] selects = 0;
    wire q25,nq21;
    wire [3:0] q22;
    ram_93425 r25(a,data[0],q25,ncs,nwe);
    ram_93422 r22(a[7:0],data,q22,noe,ncs,cs,nwe);
    ram_93421 r21(a[7:0],data[0],nq21,selects,nwe);
    reg [3:0] ng=0,np=0;
    reg cin=0;
    wire [2:0] carry;
    wire ncp,ncg;
    sn74s182 cla(ng,np,cin,carry,ncp,ncg);
    integer i,j,k;
    reg expected, group_generate, propagate;
    reg [3:0] held;
    task tick;
        begin #1 clk=1; #1 clk=0; #1; end
    endtask
    initial begin
        // Register-file power-up remains unknown; do not hide missing writes.
        #1; if (q85 !== 4'bxxxx) $fatal(1,"85S68 invented power-up state");
        for(i=0;i<16;i=i+1) begin
            a85=i; d85=i^4'ha; we85=0; tick;
        end
        we85=1;
        for(i=0;i<16;i=i+1) begin
            a85=i; #1;
            if(q85 !== (a85^4'ha)) $fatal(1,"85S68 read/address mismatch");
        end
        // No clock edge must mean no write.
        a85=3;d85=4'hf;we85=0;#1;we85=1;#1;
        if(q85 !== 4'h9) $fatal(1,"85S68 wrote without clock edge");
        os=0;held=q85;#1;a85=7;#1;
        if(q85 !== held) $fatal(1,"85S68 output store did not hold");
        we85=0;d85=4'h2;tick;we85=1;#1;
        if(q85 !== held) $fatal(1,"85S68 write changed stored output");
        od=1;#1;if(q85 !== 4'hf) $fatal(1,"85S68 disable convention");
        od=0;#1;if(q85 !== held) $fatal(1,"85S68 OD destroyed latch");
        os=1;#1;if(q85 !== 4'h2) $fatal(1,"85S68 latch failed to reopen");
        we85=1;d85=4'ha;tick;
        if(q85 !== 4'h2) $fatal(1,"85S68 write-enable ignored");

        // Exercise every address, data polarity, and the RAM's level write.
        ncs=0;
        for(i=0;i<1024;i=i+1) begin
            a=i;data=i^4'ha;nwe=0;#1;nwe=1;#1;
            if(q25 !== data[0]) $fatal(1,"93425 immediate read");
            if(q22 !== data) $fatal(1,"93422 immediate read");
            if(nq21 !== ~data[0]) $fatal(1,"93421 inversion");
        end
        for(i=0;i<1024;i=i+1) begin
            a=i;#1;
            if(q25 !== ((i^10'ha)&1)) $fatal(1,"93425 address retention");
            if(q22 !== (a[3:0]^4'ha)) $fatal(1,"93422 address retention");
            if(nq21 !== ~(a[0]^1'b0)) $fatal(1,"93421 address retention");
        end
        a=5;data=0;nwe=0;#1;data=4'hd;#1;nwe=1;#1;
        if(q22 !== 4'hd || q25 !== 1 || nq21 !== 0) $fatal(1,"level-sensitive data write");
        noe=1;#1;if(q22 !== 4'hf) $fatal(1,"93422 OE ignored");
        // Output enable does not inhibit writes.
        nwe=0;data=4'h2;#1;nwe=1;noe=0;#1;
        if(q22 !== 4'h2) $fatal(1,"93422 OE incorrectly inhibited write");
        ncs=1;cs=0;selects=3'b001;data=4'hf;nwe=0;#1;
        nwe=1;#1;
        if(q25 !== 1 || q22 !== 4'hf || nq21 !== 1) $fatal(1,"RAM deselect outputs");
        ncs=0;cs=1;selects=0;#1;
        if(q22 !== 4'h2 || q25 !== 0 || nq21 !== 1) $fatal(1,"RAM deselect write protection");
        // Independently ripple carry through all 512 pin combinations.
        for(i=0;i<512;i=i+1) begin
            {ng,np,cin}=i;#1;expected=cin;group_generate=0;propagate=1;
            for(j=0;j<4;j=j+1) begin
                if(!ng[j]) begin expected=1;group_generate=1;end
                else if(np[j]) begin expected=0;group_generate=0;end
                propagate=propagate & ~np[j];
                if(j<3 && carry[j] !== expected) $fatal(1,"S182 carry polarity/equation");
            end
            if(ncg !== ~group_generate || ncp !== ~propagate) $fatal(1,"S182 group outputs");
        end
        $display("PASS: register-file, SRAM and exhaustive carry-generator tests");
        $finish;
    end
    initial begin #100000; $fatal(1,"component test timeout"); end
endmodule
