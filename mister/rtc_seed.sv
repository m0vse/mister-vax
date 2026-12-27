// Main's user_io_send_rtc sends local time, packed BCD, seconds first.
// hps_io toggles bit 64 after the last word. No CPU reset in this domain.
// Convert once per configuration. One addition per unit avoids multipliers.
module rtc_seed(input wire clk, input wire [64:0] rtc,
                output reg valid=0, output reg [31:0] base=0);
    function automatic [7:0] decimal_byte(input [7:0] b);
        decimal_byte = {4'b0,b[3:0]} + {1'b0,b[7:4],3'b0} + {3'b0,b[7:4],1'b0};
    endfunction
    function automatic bcd(input [7:0] b);
        bcd = b[7:4]<=9 && b[3:0]<=9;
    endfunction
    function automatic [7:0] days(input [7:0] m, input leap);
        case(m)
            2: days=leap ? 29 : 28;
            4,6,9,11: days=30;
            default: days=31;
        endcase
    endfunction
    localparam [2:0] WAIT_SAMPLE=0, CHECK=1, MONTH=2, DAY=3, HOUR=4,
                     MINUTE=5, SECOND=6, DONE=7;
    reg [2:0] state=WAIT_SAMPLE;
    reg last=0, leap, format_ok;
    reg [7:0] month, day, hour, minute, second;
    always @(posedge clk) begin
        last <= rtc[64];
        valid <= 0;
        case(state)
            WAIT_SAMPLE: if(rtc[64]!=last) begin
                format_ok <= rtc[63:56]==8'h40 && rtc[55:48]<=6 &&
                    bcd(rtc[47:40]) && bcd(rtc[39:32]) && bcd(rtc[31:24]) &&
                    bcd(rtc[23:16]) && bcd(rtc[15:8]) && bcd(rtc[7:0]);
                // Main supplies a two-digit year interpreted as 2000..2099.
                leap <= (rtc[40]==0) && (rtc[41]==rtc[44]);
                month <= decimal_byte(rtc[39:32]);
                day <= decimal_byte(rtc[31:24]);
                hour <= decimal_byte(rtc[23:16]);
                minute <= decimal_byte(rtc[15:8]);
                second <= decimal_byte(rtc[7:0]);
                state <= CHECK;
            end
            CHECK: begin
                if(format_ok && month>=1 && month<=12 && day>=1 &&
                   day<=days(month,leap) && hour<24 && minute<60 && second<60)
                    state <= MONTH;
                else state <= WAIT_SAMPLE;
                base <= 32'h10000000; // VMS January 1, midnight
            end
            MONTH: if(month==1) state <= DAY;
                   else begin
                       month <= month-1'b1;
                       case(days(month-1'b1,leap))
                           28: base <= base + 32'd241920000;
                           29: base <= base + 32'd250560000;
                           30: base <= base + 32'd259200000;
                           default: base <= base + 32'd267840000;
                       endcase
                   end
            DAY: if(day==1) state <= HOUR;
                 else begin day<=day-1'b1; base<=base+32'd8640000; end
            HOUR: if(hour==0) state <= MINUTE;
                  else begin hour<=hour-1'b1; base<=base+32'd360000; end
            MINUTE: if(minute==0) state <= SECOND;
                    else begin minute<=minute-1'b1; base<=base+32'd6000; end
            SECOND: if(second==0) begin valid<=1; state<=DONE; end
                    else begin second<=second-1'b1; base<=base+32'd100; end
            DONE: state<=DONE;
        endcase
    end
endmodule
