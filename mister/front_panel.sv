// Index the fixed artwork once per pixel. The cartridge face and switch
// pointers share the same ROM as the printed legends.
module front_panel(
    input wire clk, reset, mounted, active, running, fault, cpu_reset,
    input wire [1:0] device,
    input wire boot, secure,
    input wire [9:0] x,
    input wire [8:0] y,
    output reg [23:0] color
);
    reg [3:0] face[0:30719];
    initial $readmemh("panel.hex",face);
    wire [14:0] line={y[5:0],9'b0}+{2'b0,y[5:0],7'b0};
    reg [3:0] pixel;
    reg [9:0] col;
    // Stretch short pulses for visibility at a 20 MHz system clock.
    reg [20:0] run_hold, tape_hold, reset_hold;
    always @(posedge clk) begin
        if(reset || cpu_reset) run_hold<=0;
        else if(running) run_hold<='1;
        else if(|run_hold) run_hold<=run_hold-1'b1;
        if(reset || !mounted) tape_hold<=0;
        else if(active) tape_hold<='1;
        else if(|tape_hold) tape_hold<=tape_hold-1'b1;
        if(reset || cpu_reset) reset_hold<='1;
        else if(|reset_hold) reset_hold<=reset_hold-1'b1;
        pixel<=face[y<48 && x<640 ? line+{5'b0,x} : 15'd0];
        col<=x;
        case(pixel)
            1: color<=24'h1c1e1b;
            2: color<=24'h30332f;
            3: color<=24'h484b42;
            4: color<=24'h919482;
            5: color<=24'hdadac6;
            8: color<=mounted ? 24'hd5cea2 : 24'h10110f;
            9: color<=mounted ? 24'h28251b : 24'h10110f;
            10: color<=|tape_hold ? 24'hff3526 : 24'h481d19;
            11: color<=col<324 ? 24'h35d884 :
                       col<362 ? (|run_hold ? 24'h35d884 : 24'h19392a) :
                       col<401 ? (fault ? 24'hff3526 : 24'h481d19) :
                       (|reset_hold ? 24'hfffbd2 : 24'hbab99f);
            12,13,14,15: color<=(col<510 ? pixel[1:0]==device :
                                col<562 ? pixel[0]!=boot : pixel[0]==secure) ?
                                24'hfffde1 : 24'h727566;
            default: color<=24'h090b0a;
        endcase
    end
endmodule
