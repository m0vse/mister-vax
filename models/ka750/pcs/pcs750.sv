// L0008 load interface. The caller supplies aligned physical longword
// writes. The bootstrap loads all patch bits and four slices per word
// before enabling the store (4.3BSD sys/stand/boot.c, loadpcs).
module ka750_pcs750(
    input clk, reset, write,
    input [23:0] address,
    input [31:0] data,
    input [13:0] fetch_address,
    output reg enabled=0,
    output reg bitmap_write=0,
    output patch,
    output [31:0] read_data,
    output [79:0] word
);
    reg bitmap[0:8191];
    reg [19:0] store0[0:1023],store1[0:1023],store2[0:1023],store3[0:1023];
    // The programming port returns the physical slices, including
    // the stored polarity of high NEXT. The sequencer uses port B.
    reg [19:0] slice0,slice1,slice2,slice3;
    wire [19:0] selected_slice=address[3:2]==0 ? slice0 :
        address[3:2]==1 ? slice1 : address[3:2]==2 ? slice2 : slice3;
    assign read_data={12'b0,selected_slice};
    reg bit_q;
    reg [79:0] word_q;
    reg [13:0] fetch_q;
    wire [9:0] index=address[13:4];
    wire [9:0] row=fetch_address[9:0];
    always @(posedge clk) begin
        slice0<=store0[index];slice1<=store1[index];
        slice2<=store2[index];slice3<=store3[index];
        fetch_q<=fetch_address;
        bit_q<=bitmap[fetch_address[12:0]];
        word_q<={store3[row],store2[row],store1[row],store0[row]};
        if(reset) begin
            enabled<=0;
            bitmap_write<=0;
        end else if(write && address[1:0]==0) begin
            if(address==24'hf0c000) bitmap_write<=data[0];
            if(address[23:15]==9'h1e0 && bitmap_write)
                bitmap[address[14:2]]<=data[0];
            if(address[23:14]==10'h3c2) begin
                case(address[3:2])
                    0: store0[index]<=data[19:0];
                    1: store1[index]<=data[19:0];
                    2: store2[index]<=data[19:0];
                    3: store3[index]<=data[19:0];
                endcase
                if(address==24'hf08000) enabled<=data[31];
            end
        end
    end
    // The bitmap marks the branch source. Low NEXT bits come from
    // that word and the sequencer, including conditional branch bits.
    assign patch=enabled && fetch_q<14'h1800 && !bit_q;
    // PCS stores high NEXT in the opposite polarity to the logical
    // CCS words. Row 3F6 rejoins the SID routine at 0FF1, and 025
    // rejoins the base path at 0C95. Keep the physical file unchanged.
    wire [79:0] logical_word={word_q[79:14],~word_q[13:6],word_q[5:0]};
    assign word=enabled && fetch_q[13:10]==4'ha ? logical_word : {80{1'b1}};
endmodule
