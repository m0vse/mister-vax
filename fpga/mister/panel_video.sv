// Native 1024x208 panel, three pixel-clock pipeline. Four-bit antialiased
// background plus compact live pointer masks keep block-RAM use bounded.
module vax750_panel_video(
    input clk,
    input [10:0] x,input [9:0] y,
    input [1:0] boot_position,action_position,
    input [2:0] key_position,
    input power_on,parity_error,reset_pressed,remote_enabled,
    input run_known,run_lamp,
    input cartridge_present,cartridge_loading,tape_motion,input [4:0] cartridge_label,
    output reg [23:0] rgb
);
    (* ramstyle="M10K" *) reg [3:0] art[0:262143];
    (* ramstyle="M10K" *) reg [1:0] pointers[0:65535];
    (* ramstyle="M10K" *) reg [7:0] font[0:2047];
    initial begin
        $readmemb("panel/front-panel.mem",art);
        $readmemb("panel/pointers.mem",pointers);
        $readmemh("diagnostics/font-hd.hex",font);
    end
    reg [3:0] pixel,pixel1;
    reg [10:0] px,px1;
    reg [9:0] py,py1;
    reg [3:0] marker_index;
    reg [5:0] marker_x,marker_y;
    reg marker_here,marker_visible,marker_visible1;
    reg [1:0] marker_coverage,marker_coverage1;
    always_comb begin
        marker_index=0;marker_x=0;marker_y=0;marker_here=0;
        if(y>=56 && y<120) begin
            marker_y=y-56;
            if(x>=752 && x<816)begin marker_index={2'b0,boot_position};marker_x=x-752;marker_here=1;end
            else if(x>=834 && x<898)begin marker_index=4+action_position;marker_x=x-834;marker_here=1;end
            else if(x>=922 && x<986 && key_position<=4)begin marker_index=8+key_position;marker_x=x-922;marker_here=1;end
        end
    end
    reg [87:0] label_text;
    always_comb begin
        if(cartridge_loading)label_text=" LOADING   ";
        else if(!cartridge_present)label_text="           ";
        else case(cartridge_label)
            `include "rdm/cartridge_labels.vh"
            default:label_text=" USER TAPE ";
        endcase
    end
    wire [7:0] label_x=x-310;
    reg [3:0] label_cell,label_row;
    wire [7:0] label_character=label_text[87-label_cell*8 -:8];
    reg [7:0] label_glyph;
    reg [2:0] label_column,label_column1;
    reg label_visible,label_visible1;
    always @(posedge clk)begin
        px1<=x;py1<=y;px<=px1;py<=py1;
        if(x<1024 && y<208)pixel1<=art[{y[7:0],x[9:0]}];else pixel1<=0;
        pixel<=pixel1;
        marker_coverage1<=pointers[{marker_index,marker_y,marker_x}];
        marker_coverage<=marker_coverage1;
        marker_visible1<=marker_here;marker_visible<=marker_visible1;
        // Register the label geometry before the character mux/font ROM.
        label_cell<=label_x/7;
        label_row<=y[3:0]-4'd12;
        label_column1<=label_x%7;
        label_visible1<=x>=310 && x<387 && y>=76 && y<89;
        label_glyph<=font[{label_character[6:0],label_row}];
        label_column<=label_column1;
        label_visible<=label_visible1;
    end
    reg [23:0] color;
    reg lit;
    always_comb begin
        lit=0;
        `include "panel/label-regions.vh"
        case(pixel)
            0:color=24'h080a0b;
            1:color=24'h1b1d1b;
            2:color=24'h30332e;
            3:color=24'h4b4e46;
            4:color=24'h8b8d7e;
            5:color=24'hb9b8a3;
            6:color=24'hd1d0bc;
            7:if(px<578)color=power_on?24'h3cdd82:24'h163a29;
              else color=!run_known?24'h555951:(run_lamp && power_on)?24'h3cdd82:24'h163a29;
            8:color=(parity_error && power_on)?24'hf45245:24'h482624;
            9:color=(reset_pressed && power_on)?24'hf8efba:24'hb7b49a;
            10:color=lit?24'he1dfc4:24'h8b8d7e;
            11:color=(power_on && cartridge_present && tape_motion)?24'hf45245:24'h482624;
            12:color=remote_enabled?24'hd6d6a2:24'h30332e;
            13:color=(cartridge_present || cartridge_loading)?24'hd1c99e:24'h080a0b;
            14:color=24'h64675e;
            15:color=24'ha2a598;
        endcase
        if(marker_visible)case(marker_coverage)
            1:color=24'h8b8d7e;
            2:color=24'hb9b8a3;
            3:color=24'he1dfc4;
            default:begin end
        endcase
        if(label_visible && (cartridge_present || cartridge_loading))begin
            if(label_column<6 && label_glyph[5-label_column])color=24'h24251e;
            else color=24'hd1c99e;
        end
    end
    always @(posedge clk)rgb<=color;
endmodule
