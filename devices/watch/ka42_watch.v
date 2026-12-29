// KA42 watch/NVR aperture. Clock and battery RAM survive a CPU reset.
// SIMH vax4xx_stddev.c maps consecutive bytes to bits 9:2 of each longword.
// An optional readmemh image uses absolute slot numbers 0e..ff.
module ka42_watch #(
    parameter IMAGE = "",
    parameter INITIAL_VALID = 0
) (
    input wire clk, tick_us, valid, write,
    input wire [31:0] address,
    input wire [9:0] wdata,
    input wire [1:0] size,
    output wire ready,
    output wire [31:0] rdata,
    input wire rtc_load,
    input wire [55:0] rtc_time,
    input wire epoch_1970,
    input wire nv_load,
    input wire [7:0] nv_index, nv_byte,
    output wire nv_write,
    output wire [7:0] nv_slot, nv_value
);
    wire [7:0] slot = address[9:2];
    wire high_byte = address[1:0] == 1;
    assign ready = address[31:10] == 22'h802c0 &&
                   ((address[1:0] == 0 && size != 3) || (high_byte && size == 0));
    // Quartus MIF addresses start at zero. RTC registers shadow 0..13.
    reg [7:0] ram [0:255];
    integer i;
    initial begin
        for (i=0; i<256; i=i+1) ram[i] = 0;
        if (IMAGE != "") $readmemh(IMAGE,ram,14,255);
    end

    reg [7:0] seconds, minutes, hours, weekday, day, month, year;
    reg [7:0] alarm_s, alarm_m, alarm_h;
    reg [6:0] csr_a;
    reg [7:0] csr_b;
    reg vrt, updated;
    reg [19:0] micros;
    initial begin
        seconds=0; minutes=0; hours=0; weekday=6; day=1; month=1; year=82;
        alarm_s=0; alarm_m=0; alarm_h=0;
        csr_a=0; csr_b=0; vrt=INITIAL_VALID; updated=0; micros=0;
    end
    wire binary_mode = csr_b[2];
    wire freeze = csr_b[7] || csr_a[6:5] == 3;
    wire update = !freeze && tick_us && micros == 999999;
    wire busy = !freeze && micros >= 999756;
    function [7:0] encode(input [7:0] v);
        encode = binary_mode ? v : (v / 8'd10)*8'd16 + v % 8'd10;
    endfunction
    function [7:0] decode(input [7:0] v);
        decode = binary_mode ? v : (v >> 4)*8'd10 + {4'b0,v[3:0]};
    endfunction
    // A year offset from 1970 puts leap years at 2 mod 4.
    wire leap = year[1:0] == (epoch_1970 ? 2 : 0);
    reg [7:0] last_day;
    always @* begin
        case (month)
            2: last_day = leap ? 29 : 28;
            4,6,9,11: last_day = 30;
            default: last_day = 31;
        endcase
    end
    wire [7:0] hour12 = hours % 12 == 0 ? 12 : hours % 12;
    reg [7:0] value;
    always @* begin
        case (slot)
            0: value = encode(seconds);
            1: value = alarm_s;
            2: value = encode(minutes);
            3: value = alarm_m;
            4: value = csr_b[1] ? encode(hours) : encode(hour12) | (hours >= 12 ? 8'h80 : 0);
            5: value = alarm_h;
            6: value = encode(weekday);
            7: value = encode(day);
            8: value = encode(month);
            9: value = encode(year);
            10: value = {busy,csr_a};
            11: value = csr_b;
            12: value = {3'b0,updated,4'b0};
            13: value = {vrt,7'b0};
            default: value = ram[slot];
        endcase
    end
    assign rdata = high_byte ? {30'b0,value[7:6]} :
                   size == 0 ? {24'b0,value[5:0],2'b0} : {22'b0,value,2'b0};
    wire [7:0] incoming = high_byte ? {wdata[1:0],value[5:0]} :
                          size == 0 ? {value[7:6],wdata[7:2]} : wdata[9:2];
    // Mirror the merged value, including writes to either byte lane.
    assign nv_write = valid && ready && write && slot>=14;
    assign nv_slot = slot;
    assign nv_value = incoming;
    always @(posedge clk) begin
        if (freeze || update) micros <= 0;
        else if (tick_us) micros <= micros + 1'b1;
        if (update) begin
            updated <= 1;
            seconds <= seconds == 59 ? 0 : seconds + 1'b1;
            if (seconds == 59) begin
                minutes <= minutes == 59 ? 0 : minutes + 1'b1;
                if (minutes == 59) begin
                    hours <= hours == 23 ? 0 : hours + 1'b1;
                    if (hours == 23) begin
                        weekday <= epoch_1970 && weekday == 6 ? 0 :
                                   weekday == 7 ? 1 : weekday + 1'b1;
                        day <= day == last_day ? 1 : day + 1'b1;
                        if (day == last_day) begin
                            month <= month == 12 ? 1 : month + 1'b1;
                            if (month == 12) year <= year == 99 ? 0 : year + 1'b1;
                        end
                    end
                end
            end
        end
        if (valid && ready && !write) begin
            if (slot == 12 && !update) updated <= 0;
            if (slot == 13) vrt <= 1;
        end
        if (valid && ready && write) begin
            case (slot)
                0: seconds <= decode(incoming);
                1: alarm_s <= incoming;
                2: minutes <= decode(incoming);
                3: alarm_m <= incoming;
                4: hours <= csr_b[1] ? decode(incoming) :
                            decode(incoming & 8'h7f) % 12 + (incoming[7] ? 12 : 0);
                5: alarm_h <= incoming;
                6: weekday <= decode(incoming);
                7: day <= decode(incoming);
                8: month <= decode(incoming);
                9: year <= decode(incoming);
                10: csr_a <= incoming[6:0];
                11: csr_b <= incoming & 8'h87;
                12: ;
                13: vrt <= incoming[7];
                default: ;
            endcase
        end
        if (nv_load && nv_index>=14) ram[nv_index] <= nv_byte;
        else if (nv_write) ram[slot] <= incoming;
        // One cold-start seed. Guest writes own the clock from then on.
        if (rtc_load) begin
            {year,month,day,weekday,hours,minutes,seconds} <= rtc_time;
            micros <= 0;
            updated <= 0;
            csr_a <= 7'h20;
            csr_b <= 8'h06;
            vrt <= 1;
        end
    end
endmodule
