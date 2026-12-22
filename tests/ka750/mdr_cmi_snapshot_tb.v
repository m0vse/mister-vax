`timescale 1ns/1ps
// DC607 p.216: SNAPSHOT CMI L high passes data; low retains it.
module mdr_cmi_snapshot_tb;
    reg snapshot=0;
    reg [3:0] data=0;
    dc607_mdr dut(.snapshot_cmi_l(snapshot),.cmi_h(data));
    initial begin
        #2;snapshot=1;data=4'h5;#2;
        if(dut.cmi_data_h!==5) $fatal(1,"CMI input did not pass when SNAPSHOT L high");
        data=4'ha;#2;
        if(dut.cmi_data_h!==10) $fatal(1,"CMI input latch not transparent");
        snapshot=0;#2;data=3;#2;
        if(dut.cmi_data_h!==10) $fatal(1,"CMI snapshot changed while held");
        snapshot=1;#2;
        if(dut.cmi_data_h!==3) $fatal(1,"CMI snapshot did not reopen");
        $display("PASS: documented MDR CMI latch polarity and hold");$finish;
    end
endmodule
