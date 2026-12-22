// MP01024, D-CS-5413795-0-1; DEFIN.MIC notes 10 and 11.
// UI order: boot A/B/C/D, action Halt/Boot/Restart-Boot/Restart-Halt,
// key Local/Secure/Remote/Remote-Secure/Off.
module vax750_panel_controls(
    input [1:0] boot_position, action_position,
    input [2:0] key_position,
    input reset_button, power_good,
    output [1:0] fp_boot_h,
    output reg [1:0] fp_start_h, lrd_h,
    output fp_lock_h, power_on, pb_init_l, remote_enabled
);
    assign fp_boot_h=~boot_position;
    always_comb case(action_position)
        0: fp_start_h=2'b11;
        1: fp_start_h=2'b10;
        2: fp_start_h=2'b00;
        3: fp_start_h=2'b01;
    endcase
    always_comb case(key_position)
        0: lrd_h=2'b10;
        1: lrd_h=2'b11;
        2: lrd_h=2'b01;
        3: lrd_h=2'b00;
        default: lrd_h=2'b11;
    endcase
    // D-CS-5413795-0-1: E1 pins9/10 -> pin8 XOR, then pin8
    // goes to pin12; pin13 is pulled high. J1-5 is pin11, the SECOND
    // XOR output: LOCK is high in Secure/Remote-Secure, low in Local/Remote.
    assign fp_lock_h=~(lrd_h[0]^lrd_h[1]);
    assign power_on=power_good && key_position<4;
    assign pb_init_l=!(reset_button && power_on && !fp_lock_h);
    assign remote_enabled=power_on && (key_position==2 || key_position==3);
endmodule
