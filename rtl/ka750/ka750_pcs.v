// L0008-YA programming port. MP01390 sheets PCS05-07, PCS13-18.
// Positive logic at the CMI boundary. The four 20-bit slices are in
// physical programming order. This is not the packed CCS word layout.
module ka750_pcs(
    input wire clk, reset,
    input wire request, writing,
    input wire [31:0] address, write_data,
    input wire [3:0] lanes,
    output wire selected,
    output reg ready,
    output wire [31:0] read_data,
    input wire [12:0] lookup,
    output reg [79:0] slices,
    output wire patched
);
    reg flag_mode, enabled;
    reg flags [0:8191];
    reg [19:0] slice0 [0:1023], slice1 [0:1023], slice2 [0:1023], slice3 [0:1023];
`ifdef KA750_PCS_INIT
    // DEC PCSLOD may still reprogram all five banks after power-up.
    initial begin
        $readmemb("pcs_flags.hex", flags);
        $readmemh("pcs0.hex", slice0);
        $readmemh("pcs1.hex", slice1);
        $readmemh("pcs2.hex", slice2);
        $readmemh("pcs3.hex", slice3);
    end
    localparam INITIAL_ENABLE = 1'b1;
`else
    localparam INITIAL_ENABLE = 1'b0;
`endif
    wire select_mode = address == 32'h00f0c000;
    wire select_flag = flag_mode && address[31:15] == 17'h001e0;
    // MP01390 parts list A3 item 39, PCS05 E186/E195: YA fits W1.
    // Only A15 qualifies the upper half in data mode. PCS07 uses
    // A13:4 for the row and PCS05 A3:2 for the slice. A14 participates
    // in the E181 mode write decode, not in the RAM read address.
    wire select_data = !flag_mode && address[31:15] == 17'h001e1 &&
                       (!writing || !address[14]);
    // Only the aligned, full-width programming transfers are implemented.
    assign selected = address[1:0]==0 && lanes==4'hf &&
                      (select_data || (writing && (select_mode || select_flag)));
    wire accept = request && selected && !ready && !reset;
    wire store = accept && writing;
    wire [9:0] row_addr = address[13:4];
    // One synchronous CMI port per bank, sharing the write address.
    // Select the slice after the RAM so Quartus can use both M10K ports.
    reg [79:0] cmi_row;
    reg [1:0] cmi_slice;
    wire [19:0] reply = cmi_row[20*cmi_slice +: 20];
    assign read_data = {12'b0,reply};
    reg flag;
    // PCS13 E188 samples PATCH L. An erased (one) bit leaves
    // the following fetch on the normal control store path.
    assign patched = enabled && !flag;
    always @(posedge clk) begin
        if(reset) begin
            flag_mode <= 0;
            enabled <= INITIAL_ENABLE;
            ready <= 0;
        end else begin
            ready <= accept;
            // E181 captures CMI D0. E181 on PCS07 captures D20 on
            // writes to the first slice. Reset leaves the RAM intact.
            if(store && select_mode) flag_mode <= write_data[0];
            if(store && select_data && address[3:2]==0) enabled <= write_data[20];
        end
        if(store && select_flag) flags[address[14:2]] <= write_data[0];
        if(store && select_data) begin
            case(address[3:2])
                0: slice0[row_addr] <= write_data[19:0];
                1: slice1[row_addr] <= write_data[19:0];
                2: slice2[row_addr] <= write_data[19:0];
                3: slice3[row_addr] <= write_data[19:0];
            endcase
        end
        cmi_row <= {slice3[row_addr],slice2[row_addr],slice1[row_addr],slice0[row_addr]};
        cmi_slice <= address[3:2];
        flag <= flags[lookup];
        slices <= {slice3[lookup[9:0]],slice2[lookup[9:0]],slice1[lookup[9:0]],slice0[lookup[9:0]]};
    end
endmodule
