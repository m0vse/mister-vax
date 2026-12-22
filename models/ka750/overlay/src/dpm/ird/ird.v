`include "chipmacros.vh"
// DC622, EK-GA750-RM-001 pp.164-171: register timing and Charts1-3.
// Disabled open-collector/tri-state contributions release to one on board buses.
module dc622_ird(
    input [15:0] xbuf_h,
    output [15:8] xbuf_out_h,
    input psl_cm_h,mclk_l,ld_ir_l,ld_osr_l,
    input [1:0] ctl_h,sel_h,
    output [7:0] ir_h,
    output reg [3:0] cs_addr_l,
    output reg [3:0] rnum_h,
    output [1:0] isize_h,
    output dst_rmode_h,
    output reg reg_mode_h
);
    reg [7:0] instruction,osr;
    wire ir_open=!mclk_l && !ld_ir_l;
    wire [7:0] ir_input=psl_cm_h ? xbuf_h[15:8] : xbuf_h[7:0];
    wire [7:0] operand=(!psl_cm_h && !ld_ir_l) ? xbuf_h[15:8] : xbuf_h[7:0];
    `LATCH_P(ir_open,ir_input,instruction)
    `FF_EN_P(mclk_l,!ld_osr_l,operand,osr)
    assign xbuf_out_h=sel_h[1] ? 8'hff : sel_h[0] ? osr : instruction;
    wire [15:0] opcode=ld_ir_l ? {instruction,osr} : xbuf_h;
    localparam A=0,B1=1,B2=2,C=3,D1=4,D2=5;
    reg [2:0] instruction_class;
    reg [7:0] cm_ir;
    always @* begin
        if(opcode[14:11]==1) instruction_class=A;
        else if(opcode[14:12]!=0 && opcode[14:12]!=7) instruction_class=B1;
        else if(opcode[14:11]>=14) instruction_class=B2;
        else if(opcode[14:11]==0 && {opcode[15],opcode[10:8]}!=0) instruction_class=C;
        else if(opcode[7:6]==0) instruction_class=D1;
        else instruction_class=D2;
        case(instruction_class)
            A: cm_ir={2'b10,opcode[8],opcode[7],opcode[15],opcode[10],opcode[9],opcode[6]};
            B1:cm_ir={3'b010,opcode[7],opcode[15],opcode[14:12]};
            B2:cm_ir={3'b011,opcode[7],opcode[15],opcode[10],opcode[9],opcode[11]};
            C: cm_ir={4'b0001,opcode[15],opcode[10:8]};
            D1:cm_ir={3'b110,opcode[7],opcode[15],opcode[2:0]};
            D2:cm_ir={3'b111,opcode[7],opcode[15],opcode[4],opcode[5],opcode[6]};
            default:cm_ir=8'hxx;
        endcase
    end
    assign ir_h=psl_cm_h ? cm_ir : ld_ir_l ? instruction : xbuf_h[7:0];
    function [3:0] native_branch(input [7:0] specifier);
        case(specifier[7:4])
            0,1,2,3:native_branch=4'hc;
            4:native_branch=specifier[3:0]==15 ? 4'h3 : 4'h2;
            5:native_branch=4'hf;
            6:native_branch=4'h7;
            7:native_branch=4'hb;
            8:native_branch=specifier[3:0]==15 ? 4'hd : 4'he;
            9:native_branch=specifier[3:0]==15 ? 4'h8 : 4'h4;
            10,12,14:native_branch=specifier[3:0]==15 ? 4'ha : 4'h9;
            11,13,15:native_branch=specifier[3:0]==15 ? 4'h6 : 4'h5;
            default:native_branch=4'hx;
        endcase
    endfunction
    function [3:0] compat_branch(input [5:0] specifier);
        case(specifier[5:3])
            0:compat_branch=specifier[2:0]==7 ? 4'he : 4'hf;
            1:compat_branch=specifier[2:0]==7 ? 4'hc : 4'hd;
            2:compat_branch=specifier[2:0]==7 ? 4'h0 : specifier[2:0]==6 ? 4'ha : 4'hb;
            3:compat_branch=specifier[2:0]==7 ? 4'h8 : 4'h9;
            4:compat_branch=specifier[2:0]==7 ? 4'h4 : specifier[2:0]==6 ? 4'h6 : 4'h7;
            5:compat_branch=4'h5;
            6:compat_branch=specifier[2:0]==7 ? 4'h2 : 4'h3;
            7:compat_branch=4'h1;
            default:compat_branch=4'hx;
        endcase
    endfunction
    wire cm_upper=instruction_class==B1 || (instruction_class==B2 &&
        ((!ld_ir_l && (xbuf_h[11:9]==4 || xbuf_h[11:9]==7)) ||
         (ld_ir_l && (instruction[3:1]==4 || instruction[3:1]==7))));
    wire cm_no_operand=instruction_class==C || instruction_class==D1;
    wire [5:0] cm_specifier=cm_upper ? xbuf_h[11:6] : xbuf_h[5:0];
    always @* begin
        cs_addr_l=4'hf;
        case(ctl_h)
            1: if(!psl_cm_h) cs_addr_l=native_branch(operand);
               else if(!ld_ir_l) cs_addr_l=cm_no_operand ? 4'h1 : compat_branch(cm_specifier);
            2: if(!psl_cm_h) cs_addr_l=native_branch(osr);
               else if(instruction_class==B1 || (instruction_class==B2 && instruction[3:1]==4))
                   cs_addr_l=compat_branch(osr[5:0]);
            3: cs_addr_l={1'b1,~instruction[2:0]};
        endcase
        if(!psl_cm_h) rnum_h=operand[3:0];
        else if(cm_no_operand) rnum_h=0;
        else if(!ld_ir_l) rnum_h={1'b0,cm_specifier[2:0]};
        else if(cm_upper) rnum_h={1'b0,osr[2:0]};
        else rnum_h={1'b0,instruction[0],osr[7:6]};
        reg_mode_h=0;
        if(!psl_cm_h) reg_mode_h=xbuf_h[7:4]==5;
        else if(ctl_h==2) begin
            if(ld_ir_l || cm_no_operand) reg_mode_h=osr[5:3]==0;
            else reg_mode_h=(cm_specifier[5:3] & osr[5:3])==0;
        end else if(!ld_ir_l && !cm_no_operand) reg_mode_h=cm_specifier[5:3]==0;
    end
    assign dst_rmode_h=psl_cm_h ? osr[5:3]==0 : osr[7:4]==5;
    assign isize_h=psl_cm_h || osr[7:4]<10 ? 2'b00 :
        osr[7:4]<12 ? 2'b01 : osr[7:4]<14 ? 2'b10 : 2'b11;
endmodule
