`timescale 1ns/1ps
module mdr_xb_driver_tb;
    reg clk=0,xbs=1;
    reg [3:0] data=0;
    reg [1:0] ds=2,dr=0,cs=2;
    wire [1:0] xb;
    dc607_mdr dut(.b_clk_l(clk),.wbus_h(data),.ma_h(4'b0),.id_h(1'b0),.xbs_h(xbs),
        .pc_h(2'b0),.ms_h(2'b0),.as_h(2'b0),.ds_h(ds),.dr_h(dr),.cs_h(cs),
        .mbus_ena_h(1'b0),.ena_cmi_l(1'b1),.snapshot_cmi_l(1'b1),.are_l(1'b1),
        .ca_h(4'b0),.pa_h(3'b0),.xb_out_h(xb),.xb_1_h(1'b1),.cmi_h(4'b0));
    integer value,d,r;
    task tick;begin #2;clk=1;#2;clk=0;#2;end endtask
    initial begin
        for(value=0;value<4;value=value+1) begin
            ds=2;dr=0;cs=2;data=value;xbs=1;tick;cs=0;xbs=0;
            for(d=0;d<4;d=d+1) for(r=0;r<4;r=r+1) begin
                ds=d;dr=r;#2;
                if(xb!==(d==3 && r==0 ? {1'b1,value[0]} : value[1:0]))
                    $fatal(1,"MDR upper XB drive/release data=%h DS=%h DR=%h",value,d,r);
            end
        end
        $display("PASS: MDR XB upper-byte drive and decode-bus release for all selectors");$finish;
    end
endmodule
