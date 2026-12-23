// Two pixel-clock pipeline, synchronous M10K indexed art ROM.
module vax750_panel_video(
    input clk,
    input [9:0] x,y,
    input [1:0] boot_position, action_position,
    input [2:0] key_position,
    input power_on, parity_error, reset_pressed, remote_enabled,
    // RUN is console program mode, not the CPU clock-running indication.
    input run_known, run_lamp,
    input cartridge_present,cartridge_loading,input [4:0] cartridge_label,
    output reg [23:0] rgb
);
    (* ramstyle = "M10K" *) reg [8:0] art [0:131071];
    initial $readmemb("panel/front-panel.mem",art);
    wire [16:0] row={10'b0,y[6:0]};
    wire [16:0] address=(row<<9)+(row<<7)+{7'b0,x};
    reg [8:0] pixel;
    (* ramstyle="M10K" *) reg [7:0] font[0:1023];
    initial $readmemh("diagnostics/font.hex",font);
    reg [87:0] label_text;
    always_comb begin
        if(cartridge_loading)label_text=" LOADING   ";
        else if(!cartridge_present)label_text="           ";
        else case(cartridge_label)
            `include "rdm/cartridge_labels.vh"
            default:label_text=" USER TAPE ";
        endcase
    end
    wire [6:0] label_x=x-184;
    wire [3:0] label_cell=label_x/6;
    wire [7:0] label_character=label_text[87-label_cell*8 -:8];
    reg [7:0] label_glyph;
    reg [2:0] label_column;
    reg label_visible;
    always @(posedge clk)begin
        label_glyph<=font[{label_character[6:0],y[2:0]-3'd7}];
        label_column<=label_x%6;
        label_visible<=x>=184 && x<250 && y>=175 && y<183;
    end
    always @(posedge clk)
        if(x<640 && y>=128 && y<256) pixel<=art[address];
        else pixel<=0;
    reg [23:0] color;
    reg lit;
    always @* begin
        case(pixel[3:0])
            0: color=24'h080a0b;
            1: color=24'h1b1d1b;
            2: color=24'h30332e;
            3: color=24'h4b4e46;
            4: color=24'h8b8d7e;
            5: color=24'hb9b8a3;
            6: color=24'hd1d0bc;
            7: color=24'h163a29;
            8: color=24'h482624;
            9: color=24'hb7b49a;
            default: color=0;
        endcase
        lit=0;
        case(pixel[8:4])
            1: if(power_on) color=24'h3cdd82;
            2: if(!run_known) color=24'h555951;
               else if(run_lamp && power_on) color=24'h3cdd82;
            3: if(parity_error && power_on) color=24'hf45245;
            4: if(reset_pressed && power_on) color=24'hf8efba;
            6: if(cartridge_loading)color=24'he8b648;else if(cartridge_present)color=24'h287750;
            23: if(cartridge_present || cartridge_loading)color=24'hd1c99e;else color=24'h080a0b;
            5: if(remote_enabled) color=24'hd6d6a2;
            7,8,9,10: lit=(pixel[8:4]-7)=={3'b0,boot_position};
            11,12,13,14: lit=(pixel[8:4]-11)=={3'b0,action_position};
            15,16,17,18,19: lit=(pixel[8:4]-15)=={2'b0,key_position};
            default: begin end // TU58 and remote diagnostic activity unavailable.
        endcase
        if(lit) color=24'he1dfc4;
        if(label_visible && (cartridge_present || cartridge_loading))begin
            if(label_column<5 && label_glyph[4-label_column])color=24'h24251e;
            else color=24'hd1c99e;
        end
    end
    always @(posedge clk) rgb<=color;
endmodule
