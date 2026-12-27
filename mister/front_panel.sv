// Index the fixed artwork once per pixel. The cartridge face and switch
// pointers share the same ROM as the printed legends.
module front_panel(
    input wire clk, reset, mounted, active, running, fault, cpu_reset,
    input wire [1:0] device,action,
    input wire [2:0] key,
    input wire [4:0] tape_id,
    input wire [9:0] x,
    input wire [8:0] y,
    output reg [23:0] color
);
    reg [3:0] face[0:40959];
    initial $readmemh("panel.hex",face);
    wire [15:0] line={1'b0,y[5:0],9'b0}+{3'b0,y[5:0],7'b0};
    reg [65:0] labels[0:167];
    initial $readmemh("labels.hex",labels);
    reg [65:0] ink;
    reg label_row;
    wire [2:0] row_index=y[2:0]-3'd3;
    reg [9:0] col;
    wire [6:0] bit_index=7'd110-col[6:0]; // (238-x) modulo 128
    reg [3:0] pixel;
    // Hide unused pointer strokes inside each knob, keeping legends legible.
    reg knob_row;
    wire pointer=knob_row && ((col>=468 && col<=476) || (col>=525 && col<=535) ||
                 (col>=590 && col<=609));
    // Stretch short pulses for visibility at a 60 MHz pixel clock.
    reg [22:0] run_hold, tape_hold, reset_hold;
    always @(posedge clk) begin
        if(reset || cpu_reset) run_hold<=0;
        else if(running) run_hold<='1;
        else if(|run_hold) run_hold<=run_hold-1'b1;
        if(reset || !mounted) tape_hold<=0;
        else if(active) tape_hold<='1;
        else if(|tape_hold) tape_hold<=tape_hold-1'b1;
        if(reset || cpu_reset) reset_hold<='1;
        else if(|reset_hold) reset_hold<=reset_hold-1'b1;
        pixel<=face[y<64 && x<640 ? line+{6'b0,x} : 16'd0];
        col<=x;
        ink<=labels[{tape_id,row_index}];
        label_row<=y>=27 && y<34;
        knob_row<=y>=23 && y<=44;
        case(pixel)
            1: color<=24'h1c1e1b;
            2: color<=24'h30332f;
            3: color<=24'h646858;
            4: color<=24'h919482;
            5: color<=24'hdadac6;
            8: color<=!mounted ? 24'h10110f :
                      label_row && col>=173 && col<239 && ink[bit_index] ?
                      24'h28251b : 24'hd5cea2;
            9: color<=mounted ? 24'h28251b : 24'h10110f;
            6: color<=key==4 ? 24'hfffde1 : pointer ? 24'h30332f : 24'haaad99;
            10: color<=key!=2 && |tape_hold ? 24'hff3526 : 24'h481d19;
            11: color<=col<347 ? (key==2 ? 24'h19392a : 24'h35d884) :
                       col<380 ? (|run_hold ? 24'h35d884 : 24'h19392a) :
                       col<414 ? (key!=2 && fault ? 24'hff3526 : 24'h481d19) :
                       (key!=2 && |reset_hold ? 24'hfffbd2 : 24'hbab99f);
            12,13,14,15: color<=(col<501 ? pixel[1:0]==device :
                                col<566 ? pixel[1:0]==action : {1'b0,pixel[1:0]}==key) ?
                                24'hfffde1 : pointer ? 24'h30332f : 24'haaad99;
            default: color<=24'h090b0a;
        endcase
    end
endmodule
