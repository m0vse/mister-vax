// MiSTer sends a local calendar in BCD. Convert once before ROM start.
// mode 0: calendar YY, 1: DEC day-of-year based on 1982,
//      2: years since 1970, 3: leave the chip to the guest.
module ka42_rtc(
    input wire clk, startup,
    input wire [64:0] rtc,
    input wire [1:0] mode,
    output wire load,
    output reg epoch_1970,
    output wire [55:0] seed
);
    function automatic [7:0] binary(input [7:0] b);
        binary=8'd10*b[7:4]+{4'b0,b[3:0]};
    endfunction
    function automatic [7:0] days(input [7:0] m, input leap);
        case(m)
            2: days=leap ? 29 : 28;
            4,6,9,11: days=30;
            default: days=31;
        endcase
    endfunction
    wire [7:0] yy=binary(rtc[47:40]), mm=binary(rtc[39:32]), dd=binary(rtc[31:24]);
    wire [7:0] hh=binary(rtc[23:16]), mi=binary(rtc[15:8]), ss=binary(rtc[7:0]);
    wire [7:0] wd=rtc[55:48];
    wire leap=yy[1:0]==0;
    reg valid_bcd;
    integer i;
    always @* begin
        valid_bcd=1;
        for(i=0;i<12;i=i+1) if(rtc[4*i+:4]>9) valid_bcd=0;
    end
    // Main writes the marker last and toggles bit 64 on completion.
    reg last_toggle,received;
    reg [1:0] selected;
    initial begin selected=3; last_toggle=0; received=0; epoch_1970=0; end
    always @(posedge clk) begin
        last_toggle<=rtc[64];
        if (last_toggle!=rtc[64]) received<=1;
        if (load) begin
            selected<=mode;
            epoch_1970<=mode==2;
        end
    end
    assign load=startup && received && mode!=3 && selected!=mode &&
                rtc[63:56]==8'h40 && valid_bcd && ss<60 && mi<60 && hh<24 &&
                wd<7 && mm>=1 && mm<=12 && dd>=1 && dd<=days(mm,leap);
    // Preserve the ordinal day across a leap day in DEC mode.
    wire shift_day=mode==1 && leap && (mm>2 || (mm==2 && dd==29));
    wire roll=shift_day && dd>=days(mm,0);
    wire [7:0] day=roll ? 1 : shift_day ? dd+8'd1 : dd;
    wire [7:0] month=roll ? (mm==12 ? 1 : mm+8'd1) : mm;
    wire [7:0] year=mode==1 ? (roll && mm==12 ? 8'd83 : 8'd82) :
                    mode==2 ? (yy>=70 ? yy-8'd70 : yy+8'd30) : yy;
    assign seed={year,month,day,mode==2 ? wd : wd+8'd1,hh,mi,ss};
endmodule
