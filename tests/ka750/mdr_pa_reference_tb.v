`timescale 1ns/1ps
module mdr_pa_reference_tb;
    reg clk=1,id=0,are=1;
    reg [1:0] asel=0,ds=0,ms=0;
    reg [3:0] ma=4'b1010,wb=4'b0110;
    wire [2:0] pa;
    wire [3:0] mb,ca,co;
    wire [1:0] xo;
    integer a,d,r,j;
    reg [2:0] expected,mask;
    reg ena;
    dc607_mdr dut(.b_clk_l(clk),.id_h(id),.are_l(are),.as_h(asel),.ds_h(ds),
        .ms_h(ms),.cs_h(2'b0),.dr_h(2'b0),.xbs_h(1'b0),.pc_h(2'b0),
        .wbus_h(wb),.ma_h(ma),.mbus_ena_h(1'b0),.ena_cmi_l(1'b1),
        .snapshot_cmi_l(1'b0),.ca_h(4'b0011),.cmi_h(4'b1100),.pa_h(3'b010),
        .xb_1_h(1'b0),.mb_l(mb),.ca_out_h(ca),.pa_out_h(pa),.xb_out_h(xo),.cmi_out_h(co));
    initial begin
        #2;
        // DC607 Table4 and section2.4: low PAD always driven (except PA read),
        // disabled high PAD bits release while the low bits select MA.
        for(j=0;j<2;j=j+1) for(a=0;a<4;a=a+1)
        for(d=0;d<4;d=d+1) for(r=0;r<2;r=r+1) begin
            id=j; asel=a; ds=d; are=r; #2;
            ena=!((d==0 || !r) && a==0);
            case(a)
                0: expected=dut.cmi_adr_h;
                1: expected=3'b100;
                2: expected=ma[2:0];
                3: case(d)
                    0: expected=3'b011;
                    1: expected=3'b100;
                    2: expected=wb[2:0];
                    3: expected=0;
                endcase
            endcase
            if(!ena)expected=ma[2:0];
            mask={ena,(ena || id),1'b1};
            if(pa!==(expected | ~mask)) $fatal(1,"PA mux AS=%b DS=%b ARE=%b ID=%b got=%b expected=%b",asel,ds,are,id,pa,expected | ~mask);
        end
        ms=3; #2; if(pa!==3'b111) $fatal(1,"PA read did not release drivers");
        $display("PASS MDR PA mux: 64 control combinations and release"); $finish;
    end
endmodule
