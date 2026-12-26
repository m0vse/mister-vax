// KA750 DC628 combinational microtrap logic.
// DEC EK-GA750-RM-001, printed pp.383, 391-398.
// All inputs here are positive logic. Each XB pair is indexed by buffer.
module ka750_trap_requests(
    input bus_enable, writing, check_tb, modified,
    input [1:0] hits,
    input bad_translation, access_fault, bus_error, unaligned_ub,
    input [2:0] exception,
    input select_xb,
    input [1:0] xb_active, xb_bad_translation, xb_bus_error,
                xb_unaligned, xb_missing, xb_denied,
    output tb_miss,
    output [22:1] requests
);
    // A missing tag leaves M unspecified. No value of M can cancel the miss.
    wire absent = ~|hits;
    wire clean_write = writing && check_tb && !modified;
    assign tb_miss = bus_enable && (absent || clean_write);

    // MSRC references and BUT tests share the two buffer status registers.
    // The four conditions retain the same relative priority in either group.
    wire [3:0] buffered = { |(xb_active & xb_denied),
                            |(xb_active & xb_missing),
                            |(xb_active & xb_bus_error),
                            |(xb_active & xb_bad_translation) };
    assign requests[1] = exception == 7;
    assign requests[2] = exception == 6;
    assign requests[4:3] = select_xb ? buffered[1:0] : 0;
    assign requests[5] = bus_error;
    assign requests[6] = (bus_enable && unaligned_ub) || |(xb_active & xb_unaligned);
    assign requests[8:7] = select_xb ? buffered[3:2] : 0;
    assign requests[9] = bus_enable && (bad_translation || &hits);
    assign requests[11:10] = {writing, !writing} & {2{tb_miss}};
    assign requests[13:12] = {writing, !writing} & {2{access_fault}};
    assign requests[14] = bus_enable && exception == 2;
    assign requests[15] = bus_enable && exception == 3;
    assign requests[17:16] = {writing, !writing} & {2{bus_enable && exception == 1}};
    assign requests[18] = bus_enable && writing && exception == 5;
    assign requests[22:19] = select_xb ? 0 : buffered;
endmodule

// UTR Table 2. Request number 1 has highest priority. A code of zero
// means no request and the microvector latch must remain disabled.
module ka750_trap_priority(
    input [22:1] requests,
    output reg [4:0] number,
    output reg [3:0] microvector,
    output inhibit
);
    integer i;
    always @* begin
        number = 0;
        for (i=22; i>0; i=i-1)
            if (requests[i]) number = i[4:0];
        case (number)
            1: microvector = 0;
            2: microvector = 12;
            3,4,5,6,9,19,20: microvector = 8;
            7,8: microvector = {3'b001,number==8};
            10,11: microvector = {3'b101,number[0]};
            12,13: microvector = {3'b111,number[0]};
            14,15: microvector = {3'b011,!number[0]};
            16: microvector = 1;
            17,18: microvector = {3'b010,number[0]};
            21: microvector = 9;
            22: microvector = 13;
            default: microvector = 0;
        endcase
    end
    assign inhibit = |requests[18:1];
endmodule
