`timescale 1ns/1ps
module front_panel_tb;
    reg [1:0] boot,action;
    reg [2:0] key;
    reg pressed=0,good=1;
    wire [1:0] fb,fs,lrd;
    wire lock,power,init_l,remote;
    vax750_panel_controls controls(.boot_position(boot),.action_position(action),
        .key_position(key),.reset_button(pressed),.power_good(good),
        .fp_boot_h(fb),.fp_start_h(fs),.lrd_h(lrd),.fp_lock_h(lock),
        .power_on(power),.pb_init_l(init_l),.remote_enabled(remote));
    reg [5:0] selector=6'h34;
    // Actual DPM15-17 RTL and its 74S151 muxes; no modeled branch outputs.
    but branch(.but_h(selector),.but_1_l(~selector[1]),.long_lit_l(1'b1),
        .dis_cs_addr_h(1'b0),.fp_boot_h(fb),.fp_start_h(fs),
        .frnt_pnl_lock_h(lock),.con_halt_l(1'b1),.sync_aclo_h(1'b0),
        .sac_reset_h(1'b1),.buf_m_clk_l(1'b0),.d_clk_enable_h(1'b0));
    integer k,b,a,p,g,checks=0;
    reg [1:0] expected_start;
    reg expected_lock,expected_power;
    initial begin
        for(k=0;k<8;k=k+1) for(b=0;b<4;b=b+1) for(a=0;a<4;a=a+1)
        for(p=0;p<2;p=p+1) for(g=0;g<2;g=g+1) begin
            key=k;boot=b;action=a;pressed=p;good=g;
            case(a) 0:expected_start=3;1:expected_start=2;2:expected_start=0;3:expected_start=1;endcase
            // Contact table + E1 pin11, not intermediate XOR pin8.
            expected_lock=!(k==0 || k==2);
            expected_power=g && k<4;
            #10;
            if(fb !== (2'b11-boot) || fs !== expected_start || lock !== expected_lock ||
               power !== expected_power || init_l !== !(p && expected_power && !expected_lock) ||
               remote !== (expected_power && (k==2 || k==3)))
                $fatal(1,"Panel encoder mismatch k=%d b=%d a=%d p=%d g=%d",k,b,a,p,g);
            selector=6'h34;#10;
            if(branch.csa_but_6xxx_h !== {1'b1,expected_start}) $fatal(1,"FPS1 actual DPM mux mismatch");
            selector=6'h33;#10;
            if(branch.csa_but_6xxx_h !== {1'b0,(2'b11-boot)}) $fatal(1,"FPS2 actual DPM mux mismatch");
            selector=6'h32;#10;
            if(branch.csa_but_6xxx_h !== {2'b00,expected_lock}) $fatal(1,"FPS3 actual DPM mux mismatch");
            checks=checks+1;
        end
        $display("PASS: front panel 512 switch/power/reset combinations through actual DPM FPS1/2/3 muxes");
        $finish;
    end
endmodule
