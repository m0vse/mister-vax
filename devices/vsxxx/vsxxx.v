// DEC VSXXX relative mouse on DZ line 1. MiSTer supplies PS/2 packets,
// with positive Y upwards and bit 24 toggling once per host event.
module vsxxx(
    input wire clk,reset,
    input wire [24:0] mouse,
    input wire command_valid,
    input wire [7:0] command,
    output wire valid,
    output wire [7:0] data,
    input wire take
);
    wire _unused = &{1'b0,mouse[7:6],mouse[3]};
    reg toggle,stream,poll;
    reg [2:0] buttons,last_buttons,left;
    reg signed [15:0] dx,dy;
    reg [31:0] packet;
    wire [15:0] ax=dx<0 ? -dx : dx;
    wire [15:0] ay=dy<0 ? -dy : dy;
    wire [7:0] mx=ax>63 ? 8'd63 : ax[7:0];
    wire [7:0] my=ay>63 ? 8'd63 : ay[7:0];
    wire changed=dx!=0 || dy!=0 || buttons!=last_buttons;
    assign valid=left!=0;
    assign data=packet[7:0];
    always @(posedge clk) begin
        if (reset || (command_valid && command=="T")) begin
            toggle<=mouse[24]; stream<=0; poll<=0;
            buttons<=0; last_buttons<=0; dx<=0; dy<=0;
            packet<=32'h000012a0;
            left<=reset ? 0 : 4;
        end else begin
            if (command_valid) case(command)
                "R": begin stream<=1; poll<=0; end
                "D": begin stream<=0; poll<=0; end
                "P": begin stream<=0; poll<=1; end
                default: ;
            endcase
            if (valid && take) begin
                left<=left-1'b1;
                packet<={8'd0,packet[31:8]};
            end
            if (toggle!=mouse[24]) begin
                toggle<=mouse[24];
                buttons<={mouse[0],mouse[2],mouse[1]};
                dx<=dx+$signed({{8{mouse[4]}},mouse[15:8]});
                dy<=dy+$signed({{8{mouse[5]}},mouse[23:16]});
            end else if (!valid && !command_valid && (poll || (stream && changed))) begin
                packet<={8'd0,my,mx,3'b100,dx>0,dy>0,buttons};
                left<=3; poll<=0;
                last_buttons<=buttons;
                dx<=dx<0 ? dx+$signed({8'd0,mx}) : dx-$signed({8'd0,mx});
                dy<=dy<0 ? dy+$signed({8'd0,my}) : dy-$signed({8'd0,my});
            end
        end
    end
endmodule
