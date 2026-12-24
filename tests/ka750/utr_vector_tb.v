`timescale 1ns/1ps
// DC628 pp.396-397: each physical output pin has its own documented enable.
module utr_vector_tb;
    reg high_enable=0,low_enable=0,service_l=0;
    reg [1:0] high_data=0;
    reg [3:0] vector=0;
    wire [3:0] out;
    reg [3:0] expected;
    reg msrc_xb=0,xb0_trap=0,xb1_trap=0;
    reg [1:0] xb0_status=3,xb1_status=3;
    reg bus_error;
    integer i;
    dc628_utr dut(.micro_vector_out_h(out),.do_srvc_l(service_l),.msrc_xb_h(msrc_xb));
    reg [22:1] requests;
    initial begin
        // Isolate the output drivers from the independently tested latch and
        // priority encoder. No force is applied to the output being checked.
        force dut.ena_uvctr_hi_h=high_enable;
        force dut.ena_uvctr_h=low_enable;
        force dut.mvec_d_h=high_data;
        force dut.uvector_h=vector;
        for(i=0;i<512;i=i+1) begin
            {high_enable,low_enable,service_l,high_data,vector}=i;
            #2;
            expected[3]=high_enable ? high_data[1] : 1'b1;
            expected[2]=(high_enable && service_l) ? high_data[0] : 1'b1;
            expected[1:0]=low_enable ? vector[1:0] : 2'b11;
            if(out!==expected) $fatal(1,"UTR vector driver case=%0d got=%b expected=%b",i,out,expected);
        end
        $display("PASS: UTR four vector pins, all 512 data/enable combinations");
        force dut.xb0_utrap_h=xb0_trap;
        force dut.xb1_utrap_h=xb1_trap;
        force dut.xb0_status_h=xb0_status;
        force dut.xb1_status_h=xb1_status;
        for(i=0;i<128;i=i+1) begin
            {msrc_xb,xb0_trap,xb1_trap,xb0_status,xb1_status}=i[6:0];
            #2;
            bus_error=(xb0_trap && xb0_status<2) || (xb1_trap && xb1_status<2);
            if({dut.utrap_pri_enc_h[4],dut.utrap_pri_enc_h[20]}!==
               {bus_error && msrc_xb,bus_error && !msrc_xb})
                $fatal(1,"UTR XB bus-error priority input case=%0d",i);
        end
        $display("PASS: UTR MSRC and BUT XB bus-error inputs, every XB status and trap combination");
        // DC628 Table 1. A miss must outrank ACV, even when both
        // arrive on the first fetch after MTPR MAPEN.
        force dut.utrap_pri_enc_h=requests;
        for(i=1;i<16;i=i+1) begin
            requests={i[3:0],18'b0}; #2;
            if(dut.utr_trap_pri_h!==(i[0]?19:i[1]?20:i[2]?21:22))
                $fatal(1,"BUT XB request priority %b",i[3:0]);
            if(i==12 && dut.uvector_d_h!==4'h9)
                $fatal(1,"Concurrent BUT XB TB miss and ACV must vector to 9");
        end
        release dut.utrap_pri_enc_h;
        $display("PASS: DC628 simultaneous BUT XB microtraps");
        $finish;
    end
    initial begin #2000; $fatal(1,"UTR vector timeout"); end
endmodule
